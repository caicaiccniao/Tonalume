# -*- coding: utf-8 -*-
"""
Tonalume v3 后端 —— 基于 FFmpeg 解码 + PortAudio(WASAPI) 输出 + numpy/scipy DSP。

相比 v2（just_playback / miniaudio）的升级：
  - 格式：mp3 / flac / wav / ogg / opus / aac / m4a / alac / ape / dsf / dff（FFmpeg 能解的都能放）
  - 高音质：WASAPI 独占模式（bit-perfect）、按源采样率输出
  - DSP：10 段均衡器、ReplayGain（响度均衡）、预增益、限幅
  - 可视化：实时 FFT 频谱 + RMS 电平
  - 封面：内嵌标签 + 目录图片
  - 歌词：.lrc + 内嵌歌词（USLT）
  - 播放列表：增删、移动、保存/加载 m3u
  - 精确 seek + 设备级播放位置
  - 播放模式：顺序 / 列表循环 / 单曲循环 / 随机
  - 自动下一首
  - 配置持久化（音量/EQ/模式/设备等）

对外只暴露 Player 类；另提供 list_devices() 供选择输出设备。
"""

import base64
import collections
import hashlib
import io
import json
import os
import re
import subprocess
import threading
import time

import numpy as np
from PIL import Image as PILImage
from scipy.signal import sosfilt

import sounddevice as sd
try:
    from sounddevice import WasapiSettings
except Exception:  # pragma: no cover
    WasapiSettings = None

import imageio_ffmpeg
from mutagen import File as MutagenFile

FFMPEG = imageio_ffmpeg.get_ffmpeg_exe()


def _hidden_process_kwargs():
    """Windows 下隐藏 ffmpeg 的控制台窗口（否则每次播放/跳转都会闪黑窗）。"""
    if os.name == "nt":
        si = subprocess.STARTUPINFO()
        si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        si.wShowWindow = 0  # SW_HIDE
        return {
            "creationflags": getattr(subprocess, "CREATE_NO_WINDOW", 0),
            "startupinfo": si,
        }
    return {}

SUPPORTED_EXTENSIONS = {
    ".mp3", ".flac", ".wav", ".ogg", ".opus", ".oga",
    ".aac", ".m4a", ".mp4", ".alac", ".ape", ".dsf", ".dff",
    ".wma", ".aiff", ".aif", ".caf",
}
PLAY_MODES = ("sequence", "repeat_all", "repeat_one", "shuffle")

# 音质（输出采样率）。auto = 直通源采样率（bit-perfect）
QUALITY_OPTIONS = ("auto", "44100", "48000", "96000", "192000", "384000")

# 10 段 EQ 中心频率
EQ_FREQS = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

CONFIG_VERSION = 1


class PlaybackError(Exception):
    """播放相关错误。"""


class Track:
    __slots__ = ("path", "title", "artist", "album", "duration",
                 "sample_rate", "channels", "format", "gain_db",
                 "year", "added_at", "initial")

    def __init__(self, path):
        self.path = path
        self.title = os.path.splitext(os.path.basename(path))[0]
        self.artist = ""
        self.album = ""
        self.duration = 0.0
        self.sample_rate = 0
        self.channels = 0
        self.format = ""
        self.gain_db = 0.0  # ReplayGain，正数=需衰减
        self.year = ""      # 年份（用于排序/展示）
        self.added_at = 0.0  # 添加时间戳（用于排序）
        self.initial = ""   # 标题首字母（用于分组）


# ---------------- 工具函数 ----------------

def _read_tags(path):
    title = os.path.splitext(os.path.basename(path))[0]
    artist = ""
    album = ""
    duration = 0.0
    gain = 0.0
    year = ""
    sample_rate = 0
    try:
        tags = MutagenFile(path, easy=True)
        if tags is not None:
            def first(key):
                v = tags.get(key)
                return str(v[0]) if v else ""

            title = first("title") or title
            artist = first("artist")
            album = first("album")
            year = first("date") or first("year") or ""
            rg = first("replaygain_track_gain")
            if rg:
                try:
                    gain = float(rg.rstrip("dB").strip())
                except Exception:
                    gain = 0.0
            if tags.info is not None:
                if hasattr(tags.info, "length"):
                    duration = float(tags.info.length)
                if hasattr(tags.info, "sample_rate"):
                    try:
                        sample_rate = int(tags.info.sample_rate)
                    except Exception:
                        sample_rate = 0
    except Exception:
        pass
    return title, artist, album, duration, gain, year, sample_rate


def _initial_of(text):
    """标题首字母（拼音首字母，用于分组）；数字/符号/空返回 '#'。"""
    try:
        s = (text or "").strip()
        if not s:
            return "#"
        ch = s[0]
        if ch.isascii():
            return ch.upper() if ch.isalpha() else "#"
        try:
            from pypinyin import lazy_pinyin, Style
            py = lazy_pinyin(ch, style=Style.FIRST_LETTER)
            if py and py[0]:
                return str(py[0])[0].upper()
        except Exception:
            pass
        return "#"
    except Exception:
        return "#"


def _probe(path):
    """用 ffmpeg -i 解析时长/采样率/声道/编码。返回 dict。"""
    p = subprocess.run(
        [FFMPEG, "-hide_banner", "-nostdin", "-i", path],
        stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
        **_hidden_process_kwargs(),
    )
    err = p.stderr.decode("utf-8", "replace")

    info = {"duration": 0.0, "rate": 44100, "channels": 2, "codec": ""}

    m = re.search(r"Duration:\s*(\d+):(\d+):(\d+(?:\.\d+)?)", err)
    if m:
        h, mi, s = int(m.group(1)), int(m.group(2)), float(m.group(3))
        info["duration"] = h * 3600 + mi * 60 + s

    m = re.search(r"Audio:\s*([a-zA-Z0-9_]+).*?(\d+)\s*Hz[,\s]*([a-zA-Z0-9().]*)", err)
    if m:
        info["codec"] = m.group(1)
        info["rate"] = int(m.group(2))
        ch_str = m.group(3).strip()
        ch = 2
        if ch_str.startswith("mono"):
            ch = 1
        elif ch_str.startswith("stereo"):
            ch = 2
        else:
            mm = re.match(r"(\d+(?:\.\d+)?)", ch_str)
            if mm:
                ch = int(round(float(mm.group(1))))
        info["channels"] = ch

    return info


def _extract_cover(path):
    """从内嵌标签取封面，失败返回 None。"""
    try:
        f = MutagenFile(path)
        if f is None:
            return None
        # FLAC
        pics = getattr(f, "pictures", None)
        if pics:
            return pics[0].data
        tags = getattr(f, "tags", None)
        if not tags:
            return None
        # MP4 / M4A
        if "covr" in tags:
            return bytes(tags["covr"][0])
        # MP3 ID3 APIC
        if hasattr(tags, "getall"):
            apics = tags.getall("APIC")
            if apics:
                return apics[0].data
        # OGG / Opus 的 METADATA_BLOCK_PICTURE
        if "metadata_block_picture" in tags:
            try:
                from mutagen.flac import Picture
                pic = Picture(base64.b64decode(str(tags["metadata_block_picture"][0])))
                return pic.data
            except Exception:
                pass
    except Exception:
        pass
    return None


_FOLDER_COVER_NAMES = ("cover.jpg", "cover.png", "folder.jpg", "front.jpg",
                       "front.png", "AlbumArt.jpg", "folder.png")


def _folder_cover(path):
    d = os.path.dirname(path)
    for n in _FOLDER_COVER_NAMES:
        full = os.path.join(d, n)
        if os.path.isfile(full):
            try:
                with open(full, "rb") as fh:
                    return fh.read()
            except Exception:
                pass
    return None


def _rounded_png(data, size, radius):
    """把封面缩放成 size×size 并裁圆角（超采样抗锯齿），返回 PNG bytes。"""
    from PIL import ImageDraw
    im = PILImage.open(io.BytesIO(data)).convert("RGBA")
    im.thumbnail((size, size), PILImage.LANCZOS)
    w, h = im.size
    r = min(int(radius), w // 2, h // 2)
    if r > 0 and w > 0 and h > 0:
        S = 4  # 超采样抗锯齿
        mask = PILImage.new("L", (w * S, h * S), 0)
        ImageDraw.Draw(mask).rounded_rectangle(
            [0, 0, w * S - 1, h * S - 1], radius=r * S, fill=255)
        mask = mask.resize((w, h), PILImage.LANCZOS)
        im.putalpha(mask)
    buf = io.BytesIO()
    im.save(buf, "PNG")
    return buf.getvalue()


def _read_lyrics(path):
    """返回 (lrc文本, 来源)，找不到返回 (None, None)。来源：embedded / file。"""
    # 内嵌歌词
    try:
        f = MutagenFile(path)
        if f is not None and f.tags is not None:
            if hasattr(f.tags, "getall"):
                uslt = f.tags.getall("USLT")
                if uslt and uslt[0].text:
                    return str(uslt[0].text), "embedded"
            if "\xa9lyr" in f.tags:
                return str(f.tags["\xa9lyr"][0]), "embedded"
            if "LYRICS" in f.tags:
                return str(f.tags["LYRICS"][0]), "embedded"
    except Exception:
        pass
    # 同名 .lrc
    lrc = os.path.splitext(path)[0] + ".lrc"
    if os.path.isfile(lrc):
        for enc in ("utf-8", "gbk", "utf-16"):
            try:
                with open(lrc, "r", encoding=enc) as fh:
                    return fh.read(), "file"
            except Exception:
                continue
    return None, None


def parse_lrc(text):
    """把 LRC 文本解析成 [(秒, 歌词), ...]，按时间排序。"""
    lines = []
    if not text:
        return lines
    for raw in text.splitlines():
        ts = re.findall(r"\[(\d+):(\d+(?:\.\d+)?)\]", raw)
        if not ts:
            continue
        content = re.sub(r"\[[^\]]*\]", "", raw).strip()
        if not content:
            continue
        for mm, ss in ts:
            lines.append((int(mm) * 60 + float(ss), content))
    lines.sort(key=lambda x: x[0])
    return lines


def _compute_gain_ebur128(path):
    """用 ffmpeg ebur128 计算整轨响度，返回增益 dB（相对 -18 LUFS，含防削峰）。"""
    p = subprocess.run(
        [FFMPEG, "-hide_banner", "-nostdin", "-i", path,
         "-af", "ebur128=framelog=quiet", "-f", "null", "-"],
        stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
        **_hidden_process_kwargs(),
    )
    err = p.stderr.decode("utf-8", "replace")
    loud = re.search(r"I:\s*(-?[\d.]+)\s*LUFS", err)
    peak = re.search(r"Peak:\s*(-?[\d.]+)\s*dBFS", err)
    if not loud:
        return 0.0
    target = -18.0
    gain = target - float(loud.group(1))
    if peak:
        p = float(peak.group(1))
        # 防削峰：增益后峰值不超过 -1 dBFS
        if p + gain > -1.0:
            gain = -1.0 - p
    return round(gain, 2)


# ---------------- 均衡器 ----------------

def _peaking_coeff(fs, f0, gain_db, q=1.4):
    """RBJ peaking EQ biquad，返回 [b0,b1,b2,a0,a1,a2]（a0 已归一）。"""
    a = 10 ** (gain_db / 40.0)
    w0 = 2 * np.pi * f0 / fs
    alpha = np.sin(w0) / (2.0 * q)
    b0 = 1 + alpha * a
    b1 = -2 * np.cos(w0)
    b2 = 1 - alpha * a
    a0 = 1 + alpha / a
    a1 = -2 * np.cos(w0)
    a2 = 1 - alpha / a
    return [b0 / a0, b1 / a0, b2 / a0, 1.0, a1 / a0, a2 / a0]


def _build_sos(gains, fs):
    """由 10 段增益(dB)构建 sos 数组；全为 0 返回 None。"""
    if all(abs(g) < 1e-6 for g in gains):
        return None
    secs = []
    for f0, g in zip(EQ_FREQS, gains):
        secs.append(_peaking_coeff(fs, f0, g))
    return np.array(secs, dtype=np.float64)


# ---------------- 播放器 ----------------

class Player:
    def __init__(self, config_dir=None):
        self.playlist = []
        self._pathset = set()
        self.index = -1
        self.mode = "sequence"

        # 设置
        self._volume = 0.8
        self._muted = False
        self._eq = [0.0] * len(EQ_FREQS)
        self._eq_enabled = True
        self._eq_makeup = 1.0
        self._replaygain_enabled = False
        self._preamp_db = 0.0
        self._exclusive = False
        self._device = None  # 设备 id；None = 系统默认
        self._quality = "auto"

        # 运行状态
        self._state = "stopped"  # stopped / playing / paused
        self._stream = None
        self._proc = None
        self._reader = None
        self._buf = collections.deque()
        self._stop = threading.Event()
        self._token = 0
        self._rate = 44100
        self._ch = 2
        self._sos = None
        self._gain_factor = 1.0
        self._pos_frames = 0
        self._lock = threading.RLock()

        # 可视化
        self._viz_hist = None
        self._level = 0.0
        self._spectrum = [0.0] * 64

        # 缓存
        self._probe_cache = {}
        self._thumb_cache = {}
        self._gain_cache = {}
        self._gain_pending = set()
        self._config_dir = config_dir or os.path.join(
            os.path.dirname(os.path.abspath(__file__)), "data")
        os.makedirs(self._config_dir, exist_ok=True)
        self._gain_cache_file = os.path.join(self._config_dir, "gains.json")
        self._config_file = os.path.join(self._config_dir, "config.json")
        self._library_file = os.path.join(self._config_dir, "library.json")
        self._load_gain_cache()
        self._load_config()

        # 回调
        self.on_track_start = None  # func(track)
        self.on_track_end = None    # func(track_or_None)
        self.on_state = None        # func(state)

    # ============ 设备 ============
    @staticmethod
    def list_devices():
        """返回 WASAPI 输出设备列表 [{id, name, rate}]，首项为系统默认。"""
        out = [{"id": -1, "name": "系统默认输出", "rate": 0}]
        try:
            for i, d in enumerate(sd.query_devices()):
                if d["max_output_channels"] > 0 and d["hostapi"] == 2:  # 2 = WASAPI
                    out.append({
                        "id": i,
                        "name": d["name"],
                        "rate": int(d["default_samplerate"]),
                    })
        except Exception:
            pass
        return out

    def set_device(self, device_id):
        with self._lock:
            if device_id is None or int(device_id) < 0:
                self._device = None
            else:
                self._device = int(device_id)
        self._save_config()

    def set_exclusive(self, enabled):
        with self._lock:
            self._exclusive = bool(enabled)
        self._save_config()

    def set_quality(self, quality):
        q = str(quality)
        if q not in QUALITY_OPTIONS:
            raise PlaybackError("未知音质: {}（可选: {}）".format(q, ", ".join(QUALITY_OPTIONS)))
        self._quality = q
        self._save_config()

    def get_quality(self):
        return self._quality

    # ============ 配置持久化 ============
    def _save_config(self, force=True):
        # 拖动滑块时会被高频调用，限制写入频率避免卡顿；松手时调用 flush_config 落盘
        now = time.time()
        if not force and now - getattr(self, "_last_cfg_save", 0.0) < 0.5:
            return
        self._last_cfg_save = now
        try:
            cfg = {
                "version": CONFIG_VERSION,
                "volume": self._volume,
                "muted": self._muted,
                "eq": self._eq,
                "eq_enabled": self._eq_enabled,
                "replaygain_enabled": self._replaygain_enabled,
                "preamp_db": self._preamp_db,
                "exclusive": self._exclusive,
                "device": self._device,
                "quality": self._quality,
                "mode": self.mode,
            }
            with open(self._config_file, "w", encoding="utf-8") as fh:
                json.dump(cfg, fh, ensure_ascii=False, indent=2)
        except Exception:
            pass

    def flush_config(self):
        """立即把配置写入磁盘（拖动结束时调用）。"""
        self._save_config(force=True)

    def _load_config(self):
        try:
            if not os.path.isfile(self._config_file):
                return
            with open(self._config_file, "r", encoding="utf-8") as fh:
                cfg = json.load(fh)
            self._volume = float(cfg.get("volume", 0.8))
            self._muted = bool(cfg.get("muted", False))
            self._eq = list(cfg.get("eq", [0.0] * len(EQ_FREQS)))[:len(EQ_FREQS)]
            self._eq_enabled = bool(cfg.get("eq_enabled", True))
            self._recompute_eq_makeup()
            self._replaygain_enabled = bool(cfg.get("replaygain_enabled", False))
            self._preamp_db = float(cfg.get("preamp_db", 0.0))
            self._exclusive = bool(cfg.get("exclusive", False))
            self._device = cfg.get("device", None)
            self._quality = cfg.get("quality", "auto")
            self.mode = cfg.get("mode", "sequence")
        except Exception:
            pass

    def _load_gain_cache(self):
        try:
            if os.path.isfile(self._gain_cache_file):
                with open(self._gain_cache_file, "r", encoding="utf-8") as fh:
                    self._gain_cache = json.load(fh)
        except Exception:
            self._gain_cache = {}

    def _save_gain_cache(self):
        try:
            with open(self._gain_cache_file, "w", encoding="utf-8") as fh:
                json.dump(self._gain_cache, fh, ensure_ascii=False, indent=2)
        except Exception:
            pass

    def _probe_cached(self, path):
        key = os.path.normcase(os.path.realpath(path))
        if key not in self._probe_cache:
            self._probe_cache[key] = _probe(path)
        return self._probe_cache[key]

    # ============ 播放列表 ============
    @staticmethod
    def collect_files(paths, recursive=False):
        """收集受支持格式的音频文件路径（不读标签，很快）。"""
        return Player._collect(paths, recursive)

    def add_track(self, path):
        """添加单首歌（只读标签，不做 ffmpeg 探测）。返回是否新增。"""
        key = os.path.normcase(os.path.realpath(path))
        if key in self._pathset:
            return False
        tr = Track(path)
        tr.title, tr.artist, tr.album, tr.duration, tr.gain_db, tr.year, tr.sample_rate = _read_tags(path)
        tr.added_at = time.time()
        tr.initial = _initial_of(tr.title)
        self.playlist.append(tr)
        self._pathset.add(key)
        return True

    def add(self, paths, recursive=False):
        files = self._collect(paths, recursive)
        added = 0
        for f in files:
            if self.add_track(f):
                added += 1
        if added:
            self.save_library()
        return added

    @staticmethod
    def _collect(paths, recursive):
        import glob
        out = []
        for p in paths:
            p = os.path.expanduser(p)
            if os.path.isdir(p):
                if recursive:
                    for root, _dirs, names in os.walk(p):
                        for n in names:
                            if os.path.splitext(n)[1].lower() in SUPPORTED_EXTENSIONS:
                                out.append(os.path.join(root, n))
                else:
                    for n in os.listdir(p):
                        full = os.path.join(p, n)
                        if os.path.isfile(full) and os.path.splitext(n)[1].lower() in SUPPORTED_EXTENSIONS:
                            out.append(full)
            elif os.path.isfile(p):
                if os.path.splitext(p)[1].lower() in SUPPORTED_EXTENSIONS:
                    out.append(p)
            else:
                for m in glob.glob(p):
                    if os.path.isfile(m) and os.path.splitext(m)[1].lower() in SUPPORTED_EXTENSIONS:
                        out.append(m)
        return out

    def remove(self, index):
        stopped = False
        with self._lock:
            if not (0 <= index < len(self.playlist)):
                return False
            was_current = (index == self.index)
            if was_current:
                # 只有删除“正在播放”的那首才停播，并把状态复位为 stopped
                self._stop_playback_locked()
                self._state = "stopped"
                stopped = True
            self._pathset.discard(os.path.normcase(os.path.realpath(self.playlist[index].path)))
            del self.playlist[index]
            if was_current:
                self.index = -1
            elif index < self.index:
                self.index -= 1
        self.save_library()
        if stopped:
            self._emit_state("stopped")
        return True

    def move(self, src, dst):
        with self._lock:
            n = len(self.playlist)
            if not (0 <= src < n and 0 <= dst < n):
                return False
            item = self.playlist.pop(src)
            self.playlist.insert(dst, item)
            if self.index == src:
                self.index = dst
            elif src < self.index <= dst:
                self.index -= 1
            elif dst <= self.index < src:
                self.index += 1
        self.save_library()
        return True

    def clear(self):
        with self._lock:
            self._stop_playback_locked()
            self._state = "stopped"
            self.playlist = []
            self._pathset = set()
            self.index = -1
        self.save_library()
        self._emit_state("stopped")

    # ============ 曲库持久化 ============
    def save_library(self):
        """把当前曲库（含元数据）写入 library.json，避免重启后丢失。"""
        try:
            data = []
            for t in self.playlist:
                data.append({
                    "path": t.path,
                    "title": t.title,
                    "artist": t.artist,
                    "album": t.album,
                    "duration": t.duration,
                    "format": t.format,
                    "sample_rate": t.sample_rate,
                    "channels": t.channels,
                    "gain_db": t.gain_db,
                    "year": t.year,
                    "added_at": t.added_at,
                    "initial": t.initial,
                })
            tmp = self._library_file + ".tmp"
            with open(tmp, "w", encoding="utf-8") as fh:
                json.dump(data, fh, ensure_ascii=False)
            os.replace(tmp, self._library_file)
        except Exception:
            pass

    def load_library(self):
        """启动时恢复曲库（不重新读标签，缺失文件自动跳过）。返回恢复数量。"""
        try:
            if not os.path.isfile(self._library_file):
                return 0
            with open(self._library_file, "r", encoding="utf-8") as fh:
                data = json.load(fh)
        except Exception:
            return 0
        if not isinstance(data, list):
            return 0
        n = 0
        for d in data:
            try:
                p = d.get("path")
                if not p or not os.path.isfile(p):
                    continue
                key = os.path.normcase(os.path.realpath(p))
                if key in self._pathset:
                    continue
                tr = Track(p)
                if d.get("title"):
                    tr.title = d["title"]
                tr.artist = d.get("artist") or ""
                tr.album = d.get("album") or ""
                tr.duration = float(d.get("duration") or 0)
                tr.format = d.get("format") or ""
                tr.sample_rate = int(d.get("sample_rate") or 0)
                tr.channels = int(d.get("channels") or 0)
                tr.gain_db = float(d.get("gain_db") or 0)
                tr.year = d.get("year") or ""
                tr.added_at = float(d.get("added_at") or 0)
                tr.initial = d.get("initial") or ""
                self.playlist.append(tr)
                self._pathset.add(key)
                n += 1
            except Exception:
                continue
        return n

    def save_playlist(self, m3u_path):
        with open(m3u_path, "w", encoding="utf-8") as fh:
            fh.write("#EXTM3U\n")
            for t in self.playlist:
                fh.write("#EXTINF:{},{} - {}\n".format(int(t.duration), t.artist, t.title))
                fh.write(t.path + "\n")
        return True

    def load_playlist(self, m3u_path):
        added = 0
        paths = []
        with open(m3u_path, "r", encoding="utf-8", errors="replace") as fh:
            for line in fh:
                line = line.rstrip("\r\n")
                if not line or line.startswith("#"):
                    continue
                paths.append(line)
        return self.add(paths)

    # ============ 元数据 ============
    def get_cover(self, index=None):
        idx = self.index if index is None else index
        if not (0 <= idx < len(self.playlist)):
            return None
        path = self.playlist[idx].path
        data = _extract_cover(path) or _folder_cover(path)
        return data

    def cover_thumbnail(self, path, size=72, radius=0):
        """生成封面缩略图（圆角抗锯齿）并缓存到 data/thumbs，返回磁盘路径（失败返回 None）。"""
        try:
            key = os.path.normcase(os.path.realpath(path))
        except Exception:
            key = path
        radius = radius if radius > 0 else max(2, size // 6)
        ck = (key, size, radius)
        if ck in self._thumb_cache:
            return self._thumb_cache[ck]
        thumb_dir = os.path.join(self._config_dir, "thumbs")
        try:
            os.makedirs(thumb_dir, exist_ok=True)
            h = hashlib.sha1((key + "|%d|%d" % (size, radius)).encode("utf-8", "replace")).hexdigest()
            out = os.path.join(thumb_dir, h + ".png")
            if not os.path.isfile(out):
                data = _extract_cover(path) or _folder_cover(path)
                if not data:
                    self._thumb_cache[ck] = None
                    return None
                png = _rounded_png(data, size, radius)
                with open(out, "wb") as fh:
                    fh.write(png)
            self._thumb_cache[ck] = out
            return out
        except Exception:
            self._thumb_cache[ck] = None
            return None

    def cover_rounded(self, path, size=208, radius=28):
        """返回圆角封面 PNG bytes（缓存到磁盘，供大封面/Cover Flow 使用）。"""
        try:
            key = os.path.normcase(os.path.realpath(path))
        except Exception:
            key = path
        ck = ("R", key, size, radius)
        if ck in self._thumb_cache:
            p = self._thumb_cache[ck]
            if p:
                try:
                    with open(p, "rb") as fh:
                        return fh.read()
                except Exception:
                    return None
            return None
        thumb_dir = os.path.join(self._config_dir, "thumbs")
        try:
            os.makedirs(thumb_dir, exist_ok=True)
            h = hashlib.sha1((key + "|R|%d|%d" % (size, radius)).encode("utf-8", "replace")).hexdigest()
            out = os.path.join(thumb_dir, h + ".png")
            if not os.path.isfile(out):
                data = _extract_cover(path) or _folder_cover(path)
                if not data:
                    self._thumb_cache[ck] = None
                    return None
                with open(out, "wb") as fh:
                    fh.write(_rounded_png(data, size, radius))
            self._thumb_cache[ck] = out
            with open(out, "rb") as fh:
                return fh.read()
        except Exception:
            self._thumb_cache[ck] = None
            return None

    def cover_circle(self, path, size=160):
        """返回圆形头像 PNG bytes（中心裁方 + 圆形裁剪，超采样抗锯齿）。"""
        try:
            key = os.path.normcase(os.path.realpath(path))
        except Exception:
            key = path
        ck = ("C", key, size)
        if ck in self._thumb_cache:
            p = self._thumb_cache[ck]
            if p:
                try:
                    with open(p, "rb") as fh:
                        return fh.read()
                except Exception:
                    return None
            return None
        from PIL import ImageDraw
        data = _extract_cover(path) or _folder_cover(path)
        if not data:
            self._thumb_cache[ck] = None
            return None
        try:
            im = PILImage.open(io.BytesIO(data)).convert("RGBA")
            w, h = im.size
            s = min(w, h)
            left = (w - s) // 2; top = (h - s) // 2
            im = im.crop((left, top, left + s, top + s)).resize((size, size), PILImage.LANCZOS)
            S = 4
            mask = PILImage.new("L", (size * S, size * S), 0)
            ImageDraw.Draw(mask).ellipse([0, 0, size * S - 1, size * S - 1], fill=255)
            mask = mask.resize((size, size), PILImage.LANCZOS)
            im.putalpha(mask)
            buf = io.BytesIO(); im.save(buf, "PNG")
            thumb_dir = os.path.join(self._config_dir, "thumbs")
            os.makedirs(thumb_dir, exist_ok=True)
            h = hashlib.sha1((key + "|C|%d" % size).encode("utf-8", "replace")).hexdigest()
            out = os.path.join(thumb_dir, h + ".png")
            if not os.path.isfile(out):
                with open(out, "wb") as fh:
                    fh.write(buf.getvalue())
            self._thumb_cache[ck] = out
            return buf.getvalue()
        except Exception:
            self._thumb_cache[ck] = None
            return None

    def get_lyrics(self, index=None):
        idx = self.index if index is None else index
        if not (0 <= idx < len(self.playlist)):
            return None
        text, source = _read_lyrics(self.playlist[idx].path)
        if not text:
            return None
        return {"text": text, "source": source, "lines": parse_lrc(text)}

    # ============ 播放控制 ============
    def play(self, index=None):
        with self._lock:
            if not self.playlist:
                raise PlaybackError("播放列表为空，请先 add")
            if index is not None:
                idx = index
            elif self.index >= 0:
                idx = self.index
            else:
                idx = 0
            if not (0 <= idx < len(self.playlist)):
                raise PlaybackError("索引超出范围")
        self._start_track(idx)

    def _start_track(self, idx):
        with self._lock:
            if not (0 <= idx < len(self.playlist)):
                return None
            track = self.playlist[idx]
            self._stop_playback_locked()
            self.index = idx
            try:
                self._begin_playback_locked(track, 0.0)
            except Exception:
                self._state = "stopped"
                self._emit_state("stopped")
                raise
        if self.on_track_start:
            try:
                self.on_track_start(track)
            except Exception:
                pass
        return track

    def _begin_playback_locked(self, track, offset):
        info = self._probe_cached(track.path)
        native_rate = info["rate"]
        codec = info["codec"]
        # 导入时为了速度不再探测，这里播放时回填元数据（格式/采样率/声道/时长）
        if not track.format:
            track.format = codec
        if not track.sample_rate:
            track.sample_rate = int(native_rate)
        if not track.channels:
            track.channels = int(info.get("channels") or 0)
        if not track.duration:
            track.duration = float(info.get("duration") or 0)
        # 计算输出采样率（音质切换）
        if self._quality == "auto":
            out_rate = native_rate
            if codec.startswith("dsd"):
                out_rate = 96000  # DSD 解码为 PCM 需固定重采样
        else:
            out_rate = int(self._quality)
        # 指定了输出设备时，auto 音质跟随该设备的默认采样率
        # （很多 WASAPI 设备只接受 48000，直接给 44100 会报 Invalid sample rate）
        if self._device is not None and self._quality == "auto":
            try:
                dev_rate = int(sd.query_devices(self._device).get("default_samplerate") or 0)
                if dev_rate > 0:
                    out_rate = dev_rate
            except Exception:
                pass
        self._rate = max(1, out_rate)
        self._ch = 2
        self._pos_frames = int(offset * self._rate)

        # 计算增益因子（replaygain + preamp）
        gain_db = self._replaygain_enabled and self._track_gain(track) or 0.0
        self._gain_factor = 10 ** ((gain_db + self._preamp_db) / 20.0)

        # 重建 EQ 系数（采样率可能变化）
        self._sos = _build_sos(self._eq, self._rate) if self._eq_enabled else None

        # 构建 ffmpeg 命令
        cmd = [FFMPEG, "-hide_banner", "-loglevel", "error", "-nostdin"]
        if offset > 0:
            cmd += ["-ss", "{:.3f}".format(offset)]
        cmd += ["-i", track.path, "-vn", "-c:a", "pcm_f32le", "-ac", "2"]
        # 需要重采样时，用 ffmpeg 内置高质量重采样器
        if out_rate != native_rate or codec.startswith("dsd"):
            cmd += ["-ar", str(self._rate)]
        cmd += ["-f", "f32le", "-"]

        self._buf.clear()
        self._viz_hist = None
        self._stop.clear()
        self._token += 1
        token = self._token

        try:
            self._proc = subprocess.Popen(
                cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                **_hidden_process_kwargs())
        except Exception as e:
            raise PlaybackError("无法启动解码器: {}".format(e))

        try:
            self._open_stream()
        except Exception as e:
            self._proc.kill()
            self._proc = None
            raise PlaybackError("无法打开音频输出: {}".format(e))

        self._reader = threading.Thread(
            target=self._reader_loop, args=(track, token), daemon=True)
        self._reader.start()
        self._state = "playing"
        self._emit_state("playing")

    def _open_stream(self):
        base = dict(
            samplerate=self._rate, channels=self._ch, dtype="float32",
            blocksize=int(self._rate * 0.1),
            callback=self._audio_callback,
            device=self._device,
        )
        # 尝试顺序：独占(共享失败退共享) → 指定设备；设备打不开则退回系统默认设备
        attempts = []
        if self._exclusive and WasapiSettings is not None:
            attempts.append(dict(base, extra_settings=WasapiSettings(exclusive=True, auto_convert=False)))
        attempts.append(dict(base))
        if self._device is not None:
            attempts.append(dict(base, device=None))
        last_err = None
        for kwargs in attempts:
            try:
                self._stream = sd.OutputStream(**kwargs)
                self._stream.start()
                return
            except Exception as e:
                last_err = e
                s = self._stream
                self._stream = None
                if s is not None:
                    try:
                        s.close()
                    except Exception:
                        pass
        raise last_err if last_err is not None else PlaybackError("无法打开音频输出")

    def _audio_callback(self, outdata, frames, time_info, status):
        outdata.fill(0.0)
        n = 0
        while n < frames and self._buf:
            b = self._buf[0]
            take = min(len(b), frames - n)
            outdata[n:n + take] = b[:take]
            if take < len(b):
                self._buf[0] = b[take:]
            else:
                self._buf.popleft()
            n += take
        # 音量/静音/ReplayGain 增益在回调里实时应用（不受解码缓冲影响，拖音量立即生效）
        g = 0.0 if self._muted else (self._volume * self._gain_factor)
        if n and g != 1.0:
            outdata[:n] *= np.float32(g)
            np.clip(outdata[:n], -1.0, 1.0, out=outdata[:n])
        self._pos_frames += frames

    def _reader_loop(self, track, token):
        chunk_bytes = self._rate * self._ch * 4 // 10  # 0.1 秒
        frame_bytes = self._ch * 4
        try:
            while not self._stop.is_set():
                raw = self._proc.stdout.read(chunk_bytes)
                if not raw:
                    break
                if len(raw) % frame_bytes:
                    raw = raw[: len(raw) - (len(raw) % frame_bytes)]
                if not raw:
                    break
                frames = np.frombuffer(raw, dtype=np.float32).reshape(-1, self._ch).copy()
                frames = self._process(frames)
                # 背压（缓冲压到约 0.8 秒，EQ 等改动更快生效）
                while len(self._buf) > 8 and not self._stop.is_set():
                    time.sleep(0.01)
                if self._stop.is_set():
                    break
                self._buf.append(frames)
                self._update_viz(frames)
        except Exception:
            pass
        # 解码结束 ≠ 播放结束：等缓冲区被输出线程消费完再触发切歌
        while not self._stop.is_set() and self._buf:
            time.sleep(0.02)
        if not self._stop.is_set():
            self._on_eof(track, token)

    def _process(self, frames):
        # 这里只做 EQ（音量和增益放在音频回调里做，保证实时性）
        if self._sos is not None:
            # 按最大正增益做前置衰减，避免 EQ 提升导致削顶
            if self._eq_makeup != 1.0:
                frames = frames * self._eq_makeup
            frames = sosfilt(self._sos, frames, axis=0).astype(np.float32)
        if not frames.flags.writeable:
            frames = frames.copy()
        np.clip(frames, -1.0, 1.0, out=frames)
        return frames

    def _recompute_eq_makeup(self):
        mx = max([0.0] + [g for g in self._eq if g > 0])
        self._eq_makeup = 10 ** (-mx / 20.0)

    def _on_eof(self, track, token):
        with self._lock:
            if token != self._token:
                return
            self._stop_playback_locked()
            nxt = self._auto_next()
            if nxt is None:
                self.index = -1
                self._state = "stopped"
                ended = None
            else:
                ended = nxt
        if ended is None:
            self._emit_state("stopped")
            if self.on_track_end:
                try:
                    self.on_track_end(None)
                except Exception:
                    pass
        else:
            self._start_track(ended)

    def _stop_playback_locked(self):
        self._stop.set()
        p = self._proc
        if p is not None and p.poll() is None:
            try:
                p.kill()
            except Exception:
                pass
        self._proc = None
        s = self._stream
        if s is not None:
            try:
                s.stop()
            except Exception:
                pass
            try:
                s.close()
            except Exception:
                pass
        self._stream = None
        self._buf.clear()

    def pause(self):
        with self._lock:
            if self._state == "playing" and self._stream is not None:
                try:
                    self._stream.stop()
                except Exception:
                    pass
                self._state = "paused"
                self._emit_state("paused")

    def resume(self):
        with self._lock:
            if self._state == "paused" and self._stream is not None:
                try:
                    self._stream.start()
                except Exception:
                    pass
                self._state = "playing"
                self._emit_state("playing")

    def toggle_pause(self):
        if self._state == "playing":
            self.pause()
        elif self._state == "paused":
            self.resume()
        else:
            # stopped：恢复当前曲目或从第一首开始（与主界面播放键一致）
            self.play()

    def stop(self):
        with self._lock:
            self._stop_playback_locked()
            self._state = "stopped"
        self._emit_state("stopped")

    def next(self):
        with self._lock:
            if not self.playlist:
                return
            n = len(self.playlist)
            idx = (self.index + 1) % n if self.index >= 0 else 0
        self._start_track(idx)

    def previous(self):
        with self._lock:
            if not self.playlist:
                return
            n = len(self.playlist)
            idx = (self.index - 1) % n if self.index >= 0 else (n - 1)
        self._start_track(idx)

    def seek(self, seconds):
        with self._lock:
            if self.index < 0:
                return
            track = self.playlist[self.index]
            dur = track.duration or self._probe_cached(track.path)["duration"]
            target = min(max(float(seconds), 0.0), dur)
            was_paused = self._state == "paused"
            self._stop_playback_locked()
            self._begin_playback_locked(track, target)
            if was_paused:
                if self._stream is not None:
                    self._stream.stop()
                self._state = "paused"
                self._emit_state("paused")

    # ============ 音量 ============
    def set_volume(self, v):
        self._volume = min(max(float(v), 0.0), 1.0)
        self._save_config(force=False)

    def get_volume(self):
        return self._volume

    def mute(self):
        self._muted = True
        self._save_config()

    def unmute(self):
        self._muted = False
        self._save_config()

    def toggle_mute(self):
        if self._muted:
            self.unmute()
        else:
            self.mute()

    # ============ EQ / ReplayGain ============
    def set_eq(self, band, gain_db):
        if 0 <= band < len(EQ_FREQS):
            self._eq[band] = min(max(float(gain_db), -12.0), 12.0)
            self._recompute_eq_makeup()
            with self._lock:
                self._sos = _build_sos(self._eq, self._rate) if self._eq_enabled else None
            self._save_config(force=False)

    def set_eq_all(self, gains):
        for i, g in enumerate(gains[:len(EQ_FREQS)]):
            self._eq[i] = min(max(float(g), -12.0), 12.0)
        self._recompute_eq_makeup()
        with self._lock:
            self._sos = _build_sos(self._eq, self._rate) if self._eq_enabled else None
        self._save_config(force=False)

    def set_eq_enabled(self, enabled):
        self._eq_enabled = bool(enabled)
        with self._lock:
            self._sos = _build_sos(self._eq, self._rate) if self._eq_enabled else None
        self._save_config()

    def get_eq(self):
        return list(self._eq)

    def set_replaygain(self, enabled):
        self._replaygain_enabled = bool(enabled)
        self._refresh_gain_factor()
        self._save_config()

    def set_preamp(self, db):
        self._preamp_db = float(db)
        self._refresh_gain_factor()
        self._save_config()

    def _refresh_gain_factor(self):
        """对当前正在播放的曲目即时重算增益因子（ReplayGain/preamp 切换立即生效）。"""
        with self._lock:
            if self._state not in ("playing", "paused") or not (0 <= self.index < len(self.playlist)):
                return
            track = self.playlist[self.index]
            gain_db = self._replaygain_enabled and self._track_gain(track) or 0.0
            self._gain_factor = 10 ** ((gain_db + self._preamp_db) / 20.0)

    def _track_gain(self, track):
        key = os.path.normcase(os.path.realpath(track.path))
        if key in self._gain_cache:
            return self._gain_cache[key]
        if track.gain_db:
            return track.gain_db
        # 未缓存：后台异步计算，先返回 0（不阻塞主线程），算完再更新
        if key not in self._gain_pending:
            self._gain_pending.add(key)
            t = threading.Thread(target=self._scan_gain_bg, args=(key, track.path), daemon=True)
            t.start()
        return 0.0

    def _scan_gain_bg(self, key, path):
        try:
            gain = _compute_gain_ebur128(path)
            self._gain_cache[key] = gain
            self._save_gain_cache()
            with self._lock:
                if 0 <= self.index < len(self.playlist):
                    tr = self.playlist[self.index]
                    if os.path.normcase(os.path.realpath(tr.path)) == key:
                        tr.gain_db = gain
                        if self._replaygain_enabled:
                            self._gain_factor = 10 ** ((gain + self._preamp_db) / 20.0)
        except Exception:
            pass
        finally:
            self._gain_pending.discard(key)

    # ============ 模式 ============
    def set_mode(self, mode):
        if mode not in PLAY_MODES:
            raise PlaybackError("未知模式: {}（可选: {}）".format(mode, ", ".join(PLAY_MODES)))
        self.mode = mode
        self._save_config()

    def get_mode(self):
        return self.mode

    def _auto_next(self):
        n = len(self.playlist)
        if n == 0 or self.index < 0:
            return None
        if self.mode == "repeat_one":
            return self.index
        if self.mode == "shuffle":
            if n == 1:
                return 0
            import random
            i = self.index
            while i == self.index:
                i = random.randrange(n)
            return i
        nxt = self.index + 1
        if nxt >= n:
            return 0 if self.mode == "repeat_all" else None
        return nxt

    # ============ 可视化 ============
    def _update_viz(self, frames):
        mono = frames.mean(axis=1)
        self._level = float(np.sqrt(np.mean(mono ** 2)))
        if self._viz_hist is None:
            self._viz_hist = mono
        else:
            self._viz_hist = np.concatenate([self._viz_hist, mono])[-8192:]

    def get_level(self):
        return self._level

    def get_spectrum(self, bands=64):
        """计算 FFT 频谱，返回 log 尺度的 bands 个值（0..1）。"""
        hist = self._viz_hist
        if hist is None or len(hist) < 256:
            return [0.0] * bands
        L = min(len(hist), 4096)
        seg = hist[-L:]
        cache = getattr(self, "_spec_cache", None)
        if cache is None:
            cache = {}
            self._spec_cache = cache
        rate = self._rate or 44100
        key = (L, rate, bands)
        ent = cache.get(key)
        if ent is None:
            hann = np.hanning(L)
            freqs = np.fft.rfftfreq(L, 1.0 / rate)
            lo, hi = 20.0, max(40.0, rate / 2.0)
            edges = np.logspace(np.log10(lo), np.log10(hi), bands + 1)
            idx = np.searchsorted(freqs, edges)
            idx = np.clip(idx, 0, len(freqs) - 1)
            bounds = []
            for i in range(bands):
                a = int(idx[i]); b = int(idx[i + 1])
                if b <= a:
                    b = a + 2
                a = min(a, len(freqs) - 1)
                b = min(b, len(freqs))
                bounds.append((a, b))
            ent = (hann, bounds)
            cache[key] = ent
        hann, bounds = ent
        sp = np.abs(np.fft.rfft(seg * hann))
        out = [float(sp[a:b].mean()) if b > a else 0.0 for a, b in bounds]
        mx = max(out) or 1.0
        return [round(v / mx, 4) for v in out]

    # ============ 状态 ============
    def is_playing(self):
        return self._state == "playing"

    def is_paused(self):
        return self._state == "paused"

    def get_position(self):
        return self._pos_frames / self._rate if self._rate else 0.0

    def get_duration(self):
        if 0 <= self.index < len(self.playlist):
            d = self.playlist[self.index].duration
            if d > 0:
                return d
        return 0.0

    def current_track(self):
        if 0 <= self.index < len(self.playlist):
            return self.playlist[self.index]
        return None

    def status(self):
        cur = self.current_track()
        return {
            "state": self._state,
            "index": self.index,
            "total": len(self.playlist),
            "mode": self.mode,
            "volume": self._volume,
            "muted": self._muted,
            "position": self.get_position(),
            "duration": self.get_duration(),
            "track": cur.title if cur else None,
            "artist": cur.artist if cur else None,
            "album": cur.album if cur else None,
            "sample_rate": self._rate if cur else (cur.sample_rate if cur else 0),
            "format": cur.format if cur else None,
            "exclusive": self._exclusive,
            "device": self._device,
            "quality": self._quality,
            "replaygain": self._replaygain_enabled,
            "eq_enabled": self._eq_enabled,
            "eq": list(self._eq),
            "level": round(self._level, 4),
        }

    def _emit_state(self, state):
        if self.on_state:
            try:
                self.on_state(state)
            except Exception:
                pass

    def shutdown(self):
        with self._lock:
            self._stop_playback_locked()
        self._save_config()
        self._save_gain_cache()
