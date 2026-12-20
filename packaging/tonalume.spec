# -*- mode: python ; coding: utf-8 -*-
"""Tonalume PyInstaller 打包配置（onedir，供安装器 / MSIX 使用）。"""

import os
from PyInstaller.utils.hooks import collect_all, collect_submodules

spec_dir = SPECPATH
root = os.path.dirname(spec_dir)

datas = [
    (os.path.join(root, "qml"), "qml"),
    (os.path.join(root, "ui"), "ui"),
]

hiddenimports = []

# 这三个包带二进制/数据文件，需要整包收集
for pkg in ("imageio_ffmpeg", "_sounddevice_data", "pypinyin"):
    try:
        d, b, h = collect_all(pkg)
        datas += d
        hiddenimports += h
    except Exception as exc:  # noqa: BLE001
        print(f"[tonalume.spec] collect_all({pkg}) failed: {exc}")

hiddenimports += [
    "PySide6.QtQuick",
    "PySide6.QtQuickControls2",
    "PySide6.QtQuickTemplates2",
    "PySide6.QtQml",
    "PySide6.QtSvg",
    "PySide6.QtNetwork",
    "PySide6.QtOpenGL",
    "scipy._external",
] + collect_submodules("scipy._external") + collect_submodules("scipy._lib")

a = Analysis(
    [os.path.join(root, "app.py")],
    pathex=[root],
    binaries=[],
    datas=datas,
    hiddenimports=hiddenimports,
    hookspath=[],
    hooksconfig={},
    runtime_hooks=[],
    excludes=[
        "tkinter",
        "matplotlib",
        "IPython",
        "PyQt5",
        "PyQt6",
        "PySide6.QtWebEngineCore",
        "PySide6.QtWebEngineWidgets",
        "PySide6.QtWebEngineQuick",
        "PySide6.Qt3DCore",
        "PySide6.Qt3DRender",
        "PySide6.QtMultimedia",
        "PySide6.QtMultimediaWidgets",
        "PySide6.QtCharts",
        "PySide6.QtDataVisualization",
        "PySide6.QtPdf",
        "PySide6.QtPdfWidgets",
        "PySide6.QtQuick3D",
        "PySide6.QtDesigner",
        "PySide6.QtTest",
    ],
    noarchive=False,
    optimize=0,
)

pyz = PYZ(a.pure)

# 裁剪用不到的 Qt 模块（WebEngine / Quick3D / 其他样式等），显著减小体积
_DROP = (
    "webengine", "webchannel", "webview",
    "quick3d", "qt63d", "quick3druntime", "quick3dphysics",
    "charts", "graphs", "datavisualization",
    "multimedia", "positioning", "sensors", "scxml", "remoteobjects",
    "texttospeech", "virtualkeyboard",
    "pdf", "designer", "uitools", "quicktest", "qt6test",
    "quickcontrols2material", "quickcontrols2universal", "quickcontrols2fusion",
    "quickcontrols2imagine", "quickcontrols2fluentwinui3", "quickcontrols2windows",
    "opengl32sw",
)


def _keep(path):
    base = str(path).lower().replace("\\", "/").rsplit("/", 1)[-1]
    return not any(tok in base for tok in _DROP)


a.binaries = [b for b in a.binaries if _keep(b[0])]
# 删除用不到的 QML 插件目录（WebEngine / Quick3D / 其他样式等）
_QML_DROP = (
    "qtwebengine", "qtwebchannel", "qtwebview", "qtquick3d", "qtcharts", "qtgraphs",
    "qtdatavisualization", "qtmultimedia", "qtpositioning", "qtsensors", "qtscxml",
    "qttexttospeech", "qtvirtualkeyboard", "qt3d", "qtlocation", "qttest",
    "qtremoteobjects", "qtquick/controls/material", "qtquick/controls/universal",
    "qtquick/controls/fusion", "qtquick/controls/imagine", "qtquick/controls/fluentwinui3",
    "qtquick/controls/windows",
)


def _keep_data(entry):
    low = str(entry[0]).lower().replace("\\", "/")
    return not any(tok in low for tok in _QML_DROP)


a.datas = [d for d in a.datas if _keep_data(d)]
a.binaries = [b for b in a.binaries if _keep_data(b)]

exe = EXE(
    pyz,
    a.scripts,
    [],
    exclude_binaries=True,
    name="Tonalume",
    debug=False,
    bootloader_ignore_signals=False,
    strip=False,
    upx=False,
    console=False,
    disable_windowed_traceback=False,
    argv_emulation=False,
    target_arch=None,
    codesign_identity=None,
    entitlements_file=None,
    icon=os.path.join(root, "ui", "icon.ico"),
    version=os.path.join(spec_dir, "version_info.txt"),
)

coll = COLLECT(
    exe,
    a.binaries,
    a.datas,
    strip=False,
    upx=False,
    upx_exclude=[],
    name="Tonalume",
)
