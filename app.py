# -*- coding: utf-8 -*-
"""
Tonalume v3 前端（PySide6 + QML）。
直接复用 player_core.Player，用原生 Qt 渲染 + Windows 11 Mica 毛玻璃。
"""
import base64
import io
import json
import os
import re
import subprocess
import sys
import threading
import time

from PySide6.QtCore import QObject, Slot, Signal, QTimer, QUrl
from PySide6.QtGui import QSurfaceFormat
from PySide6.QtWidgets import QApplication
from PySide6.QtQml import QQmlApplicationEngine

import traceback as _traceback

from player_core import Player, EQ_FREQS, _initial_of

_BOOT_LOG = None


def _boot_log(msg):
    """启动诊断日志：写到 %LOCALAPPDATA%\\Tonalume\\boot.log（失败则 temp）。"""
    global _BOOT_LOG
    try:
        if _BOOT_LOG is None:
            for _base in (os.environ.get("LOCALAPPDATA"), os.environ.get("TEMP"),
                          os.path.dirname(sys.executable)):
                if not _base:
                    continue
                try:
                    _c = os.path.join(_base, "Tonalume")
                    os.makedirs(_c, exist_ok=True)
                    _BOOT_LOG = os.path.join(_c, "boot.log")
                    break
                except Exception:
                    continue
        if _BOOT_LOG:
            with open(_BOOT_LOG, "a", encoding="utf-8") as _fh:
                _fh.write("[%s] %s\n" % (time.strftime("%Y-%m-%d %H:%M:%S"), msg))
    except Exception:
        pass

BASE = os.path.dirname(os.path.abspath(__file__))
if getattr(sys, "frozen", False):
    # PyInstaller 打包后：资源在 _MEIPASS 临时/内部目录
    BASE = getattr(sys, "_MEIPASS", BASE)


def _data_dir():
    """用户数据目录：源码运行走 ./data；打包版按 %APPDATA% → %LOCALAPPDATA% → 程序目录 → 临时目录 依次尝试可写位置。"""
    env = os.environ.get("TONALUME_DATA_DIR")
    if env:
        return env
    if not getattr(sys, "frozen", False):
        return os.path.join(BASE, "data")
    candidates = []
    for _base in (os.environ.get("APPDATA"), os.environ.get("LOCALAPPDATA")):
        if _base:
            candidates.append(os.path.join(_base, "Tonalume"))
    candidates.append(os.path.join(os.path.dirname(sys.executable), "data"))
    try:
        import tempfile
        candidates.append(os.path.join(tempfile.gettempdir(), "Tonalume"))
    except Exception:
        pass
    for _c in candidates:
        try:
            os.makedirs(_c, exist_ok=True)
            _probe = os.path.join(_c, ".write_test")
            with open(_probe, "w", encoding="utf-8") as _fh:
                _fh.write("ok")
            os.remove(_probe)
            return _c
        except Exception:
            continue
    return candidates[0]


DATA_DIR = _data_dir()
try:
    os.makedirs(DATA_DIR, exist_ok=True)
except Exception:
    pass


def _primary_artist(s):
    """把「The Weeknd, Kendrick Lamar / feat. / & / x / with」等合作曲拆出主艺人。

    解决 The Weeknd、Kanye 等歌手「自己的歌归在一起、合作曲被当成独立作者」的问题。
    """
    if not s:
        return ""
    s = s.strip()
    parts = re.split(
        r"\s*(?:feat\.?|featuring|ft\.?|vs\.?|x)\s+|\s*[&,;/]\s*|\s+with\s+",
        s, flags=re.IGNORECASE,
    )
    return (parts[0] if parts else s).strip()


class Backend(QObject):
    statusChanged = Signal("QVariantMap")
    trackChanged = Signal(str, str, str, float, str, int)
    stateChanged = Signal(str)
    spectrumChanged = Signal("QVariantList")
    playlistChanged = Signal()
    scanProgress = Signal(int, int)   # current, total
    scanDone = Signal(int)            # added count
    errorOccurred = Signal(str)       # 播放失败提示（设备打不开等）
    minimizedToTray = Signal()        # 关闭窗口 → 最小化到任务栏/托盘提示
    miniRequested = Signal()          # 托盘右键“悬浮窗” → 切换迷你悬浮窗

    def __init__(self):
        super().__init__()
        self.player = Player(config_dir=DATA_DIR)
        # 恢复上次导入的曲库（不重新读标签，启动即用）
        try:
            self.player.load_library()
        except Exception:
            pass
        self._scanning = False
        self._active = True
        self.player.on_track_start = self._on_track_start
        self.player.on_track_end = lambda t: None
        self.player.on_state = lambda s: self.stateChanged.emit(s)
        self._t1 = QTimer(self); self._t1.timeout.connect(self._poll_status); self._t1.start(250)
        self._t2 = QTimer(self); self._t2.timeout.connect(self._poll_spec); self._t2.start(90)

    # ---------- 内部 ----------
    def _on_track_start(self, track):
        # 注意：不要在切歌时发 playlistChanged / 重设列表模型，
        # 否会令歌曲列表跳回第一行（点歌时还会点错行）
        self.trackChanged.emit(
            track.title, track.artist or "", track.album or "",
            float(track.duration), track.format or "", int(track.sample_rate))

    @Slot()
    def notifyMinimized(self):
        self.minimizedToTray.emit()

    def _poll_status(self):
        self.statusChanged.emit(self.player.status())

    def _poll_spec(self):
        if self._active and self.player.is_playing():
            self.spectrumChanged.emit(self.player.get_spectrum(48))

    @Slot(bool)
    def setActive(self, active):
        """窗口是否在前台可见（最小化时暂停频谱计算/刷新，省 CPU）。"""
        self._active = bool(active)

    # ---------- 播放控制 ----------
    def _guard(self, fn):
        try:
            fn()
        except Exception as e:
            self.errorOccurred.emit(str(e))

    @Slot(int)
    def play(self, index=-1):
        self._guard(lambda: self.player.play(index if index >= 0 else None))

    @Slot()
    def toggle(self):
        self._guard(self.player.toggle_pause)

    @Slot()
    def pause(self):
        self.player.pause()

    @Slot()
    def resume(self):
        self._guard(self.player.resume)

    @Slot()
    def stop(self):
        self.player.stop()

    @Slot()
    def next(self):
        self._guard(self.player.next)

    @Slot()
    def prev(self):
        self._guard(self.player.previous)

    @Slot(float)
    def seek(self, sec):
        self._guard(lambda: self.player.seek(float(sec)))

    @Slot(float)
    def setVolume(self, v):
        self.player.set_volume(float(v))

    @Slot()
    def toggleMute(self):
        self.player.toggle_mute()

    @Slot(str)
    def setMode(self, m):
        self.player.set_mode(m)

    @Slot()
    def cycleMode(self):
        order = ["sequence", "repeat_all", "repeat_one", "shuffle"]
        self.player.set_mode(order[(order.index(self.player.get_mode()) + 1) % 4])

    # ---------- 音质 / 设备 ----------
    @Slot(str)
    def setQuality(self, q):
        self.player.set_quality(q)

    @Slot(bool)
    def setExclusive(self, b):
        self.player.set_exclusive(bool(b))

    @Slot(int)
    def setDevice(self, i):
        self.player.set_device(int(i))

    @Slot(bool)
    def setReplayGain(self, b):
        self.player.set_replaygain(bool(b))

    @Slot(float)
    def setPreamp(self, db):
        self.player.set_preamp(float(db))

    # ---------- EQ ----------
    @Slot(int, float)
    def setEq(self, band, gain):
        self.player.set_eq(int(band), float(gain))

    @Slot("QVariantList")
    def setEqAll(self, gains):
        self.player.set_eq_all([float(g) for g in gains])

    @Slot(bool)
    def setEqEnabled(self, b):
        self.player.set_eq_enabled(bool(b))

    # ---------- 曲库（后台扫描，避免卡 UI）----------
    @Slot("QVariantList")
    def addPaths(self, paths):
        self._start_scan([str(p) for p in paths], recursive=False)

    @Slot(str)
    def addFolder(self, path):
        self._start_scan([path], recursive=True)

    def _start_scan(self, paths, recursive):
        if self._scanning:
            return
        self._scanning = True
        def worker():
            try:
                files = self.player.collect_files(paths, recursive)
                total = len(files)
                added = 0
                for i, f in enumerate(files):
                    if self.player.add_track(f):
                        added += 1
                    self.scanProgress.emit(i + 1, total)
                if added:
                    self.player.save_library()
                self.scanDone.emit(added)
                self.playlistChanged.emit()
            finally:
                self._scanning = False
        threading.Thread(target=worker, daemon=True).start()

    @Slot(result="QVariantList")
    def playlist(self):
        out = []
        for i, t in enumerate(self.player.playlist):
            if not t.initial:
                t.initial = _initial_of(t.title)
            out.append({
                "index": i, "title": t.title, "artist": t.artist or "",
                "album": t.album or "", "duration": float(t.duration),
                "format": (t.format or "").upper(),
                "sample_rate": int(t.sample_rate or 0),
                "year": t.year or "",
                "added_at": float(t.added_at or 0),
                "filename": os.path.basename(t.path),
                "initial": t.initial,
            })
        return out

    @Slot(int, result=str)
    def cover(self, index=-1):
        data = self.player.get_cover(index if index >= 0 else self.player.index)
        if not data:
            return ""
        mime = "image/jpeg"
        if data[:8] == b"\x89PNG\r\n\x1a\n":
            mime = "image/png"
        elif data[:4] == b"RIFF":
            mime = "image/webp"
        return "data:{};base64,{}".format(mime, base64.b64encode(data).decode())

    @Slot(int, result=str)
    def coverThumb(self, index):
        t = self._track_at(index)
        if not t:
            return ""
        try:
            p = self.player.cover_thumbnail(t.path)
            if not p:
                return ""
            return "file:///" + p.replace(os.sep, "/")
        except Exception:
            return ""

    @Slot(int, int, result=str)
    def coverRoundedData(self, index, size=208):
        if index >= 0:
            t = self._track_at(index)
        else:
            p = self.player
            t = p.playlist[p.index] if 0 <= p.index < len(p.playlist) else None
        if not t:
            return ""
        try:
            size = int(size)
            data = self.player.cover_rounded(t.path, size, max(8, size // 8))
            if not data:
                return ""
            return "data:image/png;base64," + base64.b64encode(data).decode()
        except Exception:
            return ""

    @Slot(result="QVariantList")
    def albums(self):
        from collections import OrderedDict
        d = OrderedDict()
        for i, t in enumerate(self.player.playlist):
            artist = (t.artist or "").strip()
            name = (t.album or "").strip() or "(未知专辑)"
            key = (artist.lower(), name.lower())
            if key not in d:
                d[key] = {"name": name, "artist": artist,
                          "primaryArtist": _primary_artist(artist),
                          "count": 0, "year": t.year or "", "index": i}
            d[key]["count"] += 1
            if not d[key]["year"] and t.year:
                d[key]["year"] = t.year
        arr = list(d.values())
        arr.sort(key=lambda x: (x["name"].lower(), x["artist"].lower()))
        return arr

    @Slot(str, str, result="QVariantList")
    def albumTracks(self, artist, name):
        out = []
        for i, t in enumerate(self.player.playlist):
            a = (t.artist or "").strip()
            n = (t.album or "").strip() or "(未知专辑)"
            if a.lower() == artist.lower() and n.lower() == name.lower():
                out.append({
                    "index": i, "title": t.title, "artist": t.artist or "",
                    "album": t.album or "", "duration": float(t.duration),
                    "format": (t.format or "").upper(),
                })
        return out

    @Slot(int, int, result=str)
    def coverCircle(self, index, size=160):
        if index >= 0:
            t = self._track_at(index)
        else:
            p = self.player
            t = p.playlist[p.index] if 0 <= p.index < len(p.playlist) else None
        if not t:
            return ""
        try:
            data = self.player.cover_circle(t.path, int(size))
            if not data:
                return ""
            return "data:image/png;base64," + base64.b64encode(data).decode()
        except Exception:
            return ""

    @Slot(result="QVariantList")
    def artists(self):
        from collections import OrderedDict
        d = OrderedDict()
        for i, t in enumerate(self.player.playlist):
            name = _primary_artist(t.artist) or "(未知艺术家)"
            key = name.lower()
            if key not in d:
                d[key] = {"name": name, "count": 0, "index": i}
            d[key]["count"] += 1
        arr = list(d.values())
        arr.sort(key=lambda x: x["name"].lower())
        return arr

    @Slot(int, result=str)
    def coverColor(self, index=-1):
        data = self.player.get_cover(index if index >= 0 else self.player.index)
        if not data:
            return "#7d5cf0"
        try:
            from PIL import Image
            img = Image.open(io.BytesIO(data)).convert("RGB").resize((8, 8))
            px = list(img.getdata())
            n = len(px)
            r = sum(p[0] for p in px) // n
            g = sum(p[1] for p in px) // n
            b = sum(p[2] for p in px) // n
            return "#{:02x}{:02x}{:02x}".format(r, g, b)
        except Exception:
            return "#7d5cf0"

    @Slot(int, result="QVariantList")
    def lyrics(self, index=-1):
        lr = self.player.get_lyrics(index if index >= 0 else self.player.index)
        if not lr:
            return []
        return [{"t": float(t), "text": x} for t, x in lr["lines"]]

    @Slot(result="QVariantList")
    def devices(self):
        return self.player.list_devices()

    @Slot(result="QVariantMap")
    def status(self):
        return self.player.status()

    @Slot(result=str)
    def quality(self):
        return self.player.get_quality()

    @Slot(result="QVariantList")
    def eqFreqs(self):
        return EQ_FREQS

    @Slot()
    def shutdown(self):
        self.player.shutdown()

    # ---------- UI 设置（玻璃强度 / 壁纸）----------
    def _ui_path(self):
        return os.path.join(DATA_DIR, "ui.json")

    @Slot(result="QVariantMap")
    def uiSettings(self):
        try:
            with open(self._ui_path(), "r", encoding="utf-8") as fh:
                return json.load(fh)
        except Exception:
            return {"glass": 70, "wallpaper": ""}

    def _save_ui(self, s):
        try:
            os.makedirs(os.path.dirname(self._ui_path()), exist_ok=True)
            with open(self._ui_path(), "w", encoding="utf-8") as fh:
                json.dump(s, fh, ensure_ascii=False)
        except Exception:
            pass

    @Slot(int)
    def setGlass(self, v):
        s = self.uiSettings()
        s["glass"] = int(v)
        self._save_ui(s)

    @Slot(str)
    def setWallpaper(self, path):
        s = self.uiSettings()
        s["wallpaper"] = str(path)
        self._save_ui(s)

    @Slot()
    def flushConfig(self):
        """把当前音频配置立即写入磁盘（拖动滑块结束时由 QML 调用）。"""
        try:
            self.player.flush_config()
        except Exception:
            pass

    # ---------- 歌曲右键菜单 ----------
    def _track_at(self, index):
        try:
            return self.player.playlist[int(index)]
        except Exception:
            return None

    @Slot(int)
    def revealInExplorer(self, index):
        t = self._track_at(index)
        if not t:
            return
        try:
            subprocess.Popen(["explorer", "/select,", os.path.normpath(t.path)])
        except Exception as e:
            self.errorOccurred.emit(str(e))

    @Slot(int)
    def copyPath(self, index):
        t = self._track_at(index)
        if not t:
            return
        try:
            QApplication.clipboard().setText(t.path)
        except Exception as e:
            self.errorOccurred.emit(str(e))

    @Slot(int, result="QVariantMap")
    def trackInfo(self, index):
        t = self._track_at(index)
        if not t:
            return {}
        return {
            "path": t.path,
            "title": t.title,
            "artist": t.artist or "",
            "album": t.album or "",
            "duration": float(t.duration),
            "format": (t.format or "").upper(),
            "sample_rate": int(t.sample_rate or 0),
            "channels": int(t.channels or 0),
            "year": t.year or "",
        }

    @Slot(int)
    def removeTrack(self, index):
        try:
            self.player.remove(int(index))
            self.playlistChanged.emit()
        except Exception as e:
            self.errorOccurred.emit(str(e))


def main():
    try:
        _run_gui()
    except SystemExit:
        raise
    except BaseException:
        _boot_log("FATAL:\n" + _traceback.format_exc())
        raise


def _run_gui():
    _boot_log("start frozen=%s base=%s data=%s exe=%s cwd=%s" % (
        getattr(sys, "frozen", False), BASE, DATA_DIR, sys.executable, os.getcwd()))
    # MSIX / WindowsApps 下 qt.conf 无法生成，显式把 PySide6 目录加入 DLL 搜索路径，否则 QML 插件依赖加载失败
    if getattr(sys, "frozen", False):
        _qt_dir = os.path.join(BASE, "PySide6")
        if os.path.isdir(_qt_dir):
            try:
                os.add_dll_directory(_qt_dir)
            except Exception:
                pass
            os.environ["PATH"] = _qt_dir + os.pathsep + os.environ.get("PATH", "")
    from PySide6.QtQuickControls2 import QQuickStyle
    QQuickStyle.setStyle("Basic")

    fmt = QSurfaceFormat()
    fmt.setAlphaBufferSize(8)
    QSurfaceFormat.setDefaultFormat(fmt)

    from PySide6.QtWidgets import QApplication, QSystemTrayIcon, QMenu, QStyle
    from PySide6.QtGui import QIcon, QAction
    app = QApplication(sys.argv)
    app.setApplicationName("Tonalume")
    try:
        # 独立 AppUserModelID，让任务栏把本程序当成独立应用（图标/固定更正常）
        import ctypes
        ctypes.windll.shell32.SetCurrentProcessExplicitAppUserModelID("Tonalume.Desktop.App")
    except Exception:
        pass
    # 关闭窗口/隐藏到托盘时不退出；退出走托盘菜单
    app.setQuitOnLastWindowClosed(False)

    icon_path = os.path.join(BASE, "ui", "icon.png")
    if os.path.isfile(icon_path):
        app_icon = QIcon(icon_path)
    else:
        app_icon = app.style().standardIcon(QStyle.SP_MediaVolume)
    app.setWindowIcon(app_icon)

    try:
        backend = Backend()
    except Exception as _boot_err:
        try:
            import ctypes
            ctypes.windll.user32.MessageBoxW(
                0,
                "Tonalume 无法初始化数据目录：\n%s\n\n请检查 %%APPDATA%% 或程序目录的写入权限，"
                "也可以设置环境变量 TONALUME_DATA_DIR 指向一个可写目录。" % _boot_err,
                "Tonalume · 玻璃音匣",
                0x10,
            )
        except Exception:
            pass
        raise

    view = QQmlApplicationEngine()
    try:
        view.warnings.connect(lambda _w: _boot_log("QML warnings: " + " || ".join(str(x) for x in _w)))
    except Exception:
        pass
    try:
        view.objectCreationFailed.connect(lambda _u: _boot_log("QML objectCreationFailed: " + _u.toString()))
    except Exception:
        pass
    view.rootContext().setContextProperty("backend", backend)
    view.load(QUrl.fromLocalFile(os.path.join(BASE, "qml", "main.qml")))
    _boot_log("qml loaded, rootObjects=%d" % len(view.rootObjects()))
    if not view.rootObjects():
        _boot_log("QML load failed, exiting")
        sys.exit(1)

    win = view.rootObjects()[0]  # QQuickWindow
    try:
        win.setIcon(app_icon)   # 任务栏/Alt-Tab 使用应用图标
    except Exception:
        pass

    # ---------- 系统托盘（后台常驻 + 随时重新打开） ----------
    def _show_window():
        try:
            win.showNormal()
            win.show()
            win.raise_()
            win.requestActivate()
        except Exception:
            pass

    tray = QSystemTrayIcon(app_icon, app)
    tray.setToolTip("Tonalume · 玻璃音匣")
    tray_menu = QMenu()
    act_show = QAction("显示主窗口", tray_menu)
    act_show.triggered.connect(_show_window)
    act_toggle = QAction("播放 / 暂停", tray_menu)
    act_toggle.triggered.connect(backend.toggle)
    act_prev = QAction("上一首", tray_menu)
    act_prev.triggered.connect(backend.prev)
    act_next = QAction("下一首", tray_menu)
    act_next.triggered.connect(backend.next)
    act_mini = QAction("悬浮窗", tray_menu)
    act_mini.triggered.connect(backend.miniRequested.emit)
    act_quit = QAction("退出", tray_menu)

    def _quit_from_tray():
        try:
            tray.hide()
        except Exception:
            pass
        app.quit()

    act_quit.triggered.connect(_quit_from_tray)
    for _a in (act_show, act_toggle, act_prev, act_next):
        tray_menu.addAction(_a)
    tray_menu.addSeparator()
    tray_menu.addAction(act_mini)
    tray_menu.addSeparator()
    tray_menu.addAction(act_quit)
    tray.setContextMenu(tray_menu)

    def _on_tray_activated(reason):
        # 只有左键单击/双击才显示主窗口；右键（Context）只弹托盘菜单
        if reason in (QSystemTrayIcon.Trigger, QSystemTrayIcon.DoubleClick):
            _show_window()

    tray.activated.connect(_on_tray_activated)
    tray.show()

    def _notify_minimized():
        try:
            tray.showMessage("Tonalume", "已最小化到任务栏（托盘图标也可唤回；右键托盘图标可退出）", QSystemTrayIcon.Information, 2500)
        except Exception:
            pass

    backend.minimizedToTray.connect(_notify_minimized)

    def _on_visibility_changed():
        try:
            if not win.isVisible():
                tray.showMessage("Tonalume", "已隐藏到托盘，点击托盘图标可重新打开", QSystemTrayIcon.Information, 2500)
        except Exception:
            pass

    win.visibleChanged.connect(_on_visibility_changed)

    def _apply_glass():
        # 经典 Acrylic 磨砂模糊（对透明窗口有效）+ Win11 DWM 系统 backdrop
        try:
            import ctypes
            hwnd = int(win.winId())

            class ACCENTPOLICY(ctypes.Structure):
                _fields_ = [("AccentState", ctypes.c_int), ("AccentFlags", ctypes.c_int),
                            ("GradientColor", ctypes.c_uint), ("AnimationId", ctypes.c_int)]

            class WCA(ctypes.Structure):
                _fields_ = [("Attribute", ctypes.c_int), ("Data", ctypes.c_void_p),
                            ("SizeOfData", ctypes.c_size_t)]

            policy = ACCENTPOLICY()
            policy.AccentState = 4  # ACCENT_ENABLE_ACRYLICBLURBEHIND
            policy.AccentFlags = 2
            policy.GradientColor = 0x550D0F16  # ABGR：暗色微染
            data = WCA(19, ctypes.cast(ctypes.pointer(policy), ctypes.c_void_p), ctypes.sizeof(policy))
            r1 = ctypes.windll.user32.SetWindowCompositionAttribute(hwnd, ctypes.byref(data))

            dwm = ctypes.windll.dwmapi
            val = ctypes.c_int(3)  # DWMSBT_TRANSIENTWINDOW = Acrylic
            r2 = dwm.DwmSetWindowAttribute(hwnd, 38, ctypes.byref(val), ctypes.sizeof(val))
            dark = ctypes.c_int(1)
            r3 = dwm.DwmSetWindowAttribute(hwnd, 20, ctypes.byref(dark), ctypes.sizeof(dark))
            print("glass: hwnd={} accent_ret={} backdrop_hr={} dark_hr={}".format(hwnd, r1, r2, r3), flush=True)

            # 无边框窗口（WS_POPUP）默认不进任务栏；加 WS_EX_APPWINDOW 让任务栏一直有它
            GWL_EXSTYLE = -20
            WS_EX_APPWINDOW = 0x00040000
            WS_EX_TOOLWINDOW = 0x00000080
            ex = ctypes.windll.user32.GetWindowLongW(hwnd, GWL_EXSTYLE)
            ex = (ex | WS_EX_APPWINDOW) & ~WS_EX_TOOLWINDOW
            ctypes.windll.user32.SetWindowLongW(hwnd, GWL_EXSTYLE, ex)
            ctypes.windll.user32.SetWindowPos(hwnd, 0, 0, 0, 0, 0, 0x37)  # SWP_FRAMECHANGED 等
            print("taskbar style: ex=0x{:08x}".format(ctypes.windll.user32.GetWindowLongW(hwnd, GWL_EXSTYLE)), flush=True)

            # 加上最小化/最大化/系统菜单样式位：否则点任务栏图标不会切换“最小化”（只激活）
            GWL_STYLE = -16
            WS_MINIMIZEBOX = 0x00020000
            WS_MAXIMIZEBOX = 0x00010000
            WS_SYSMENU = 0x00080000
            st = ctypes.windll.user32.GetWindowLongW(hwnd, GWL_STYLE)
            st = st | WS_MINIMIZEBOX | WS_MAXIMIZEBOX | WS_SYSMENU
            ctypes.windll.user32.SetWindowLongW(hwnd, GWL_STYLE, st)
            ctypes.windll.user32.SetWindowPos(hwnd, 0, 0, 0, 0, 0, 0x37)

            # Win11 窗口圆角（DWMWA_WINDOW_CORNER_PREFERENCE = ROUND）
            try:
                DWMWA_WINDOW_CORNER_PREFERENCE = 33
                DWMWCP_ROUND = 2
                pref = ctypes.c_int(DWMWCP_ROUND)
                ctypes.windll.dwmapi.DwmSetWindowAttribute(
                    hwnd, DWMWA_WINDOW_CORNER_PREFERENCE,
                    ctypes.byref(pref), ctypes.sizeof(pref))
            except Exception:
                pass

            # 图标：用 icon.ico 设置 WM_SETICON（大/小图标）
            ico = os.path.join(BASE, "ui", "icon.ico")
            if os.path.isfile(ico):
                u32 = ctypes.windll.user32
                LR_LOADFROMFILE = 0x10
                IMAGE_ICON = 1
                hb = u32.LoadImageW(None, ico, IMAGE_ICON, 0, 0, LR_LOADFROMFILE | 0x40)
                hs = u32.LoadImageW(None, ico, IMAGE_ICON, 16, 16, LR_LOADFROMFILE)
                if hb:
                    u32.SendMessageW(hwnd, 0x0080, 1, hb)
                if hs:
                    u32.SendMessageW(hwnd, 0x0080, 0, hs)

            # 切换一次可见性，让 Explorer 立刻创建任务栏按钮
            ctypes.windll.user32.ShowWindow(hwnd, 0)   # SW_HIDE
            time.sleep(0.25)
            ctypes.windll.user32.ShowWindow(hwnd, 4)   # SW_SHOWNOACTIVATE
        except Exception as e:
            print("glass failed:", e, flush=True)

    QTimer.singleShot(200, _apply_glass)

    code = app.exec()
    backend.shutdown()
    sys.exit(code)


if __name__ == "__main__":
    main()
