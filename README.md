<div align="center">

<img src="assets/icon.png" width="104" alt="Tonalume" />

# Tonalume · 玻璃音匣

**看得见声音、摸得着质感的本地 HiFi 音乐播放器**

[![License: AGPL v3](https://img.shields.io/badge/License-AGPL%20v3-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-Windows%2010%2F11-0078D6.svg)](#)
[![Python](https://img.shields.io/badge/Python-3.9%2B-3776AB.svg)](#)
[![Qt](https://img.shields.io/badge/Qt-6%20%2F%20PySide6-41CD52.svg)](#)

[特性](#-特性) · [截图](#-截图) · [下载安装](#-下载安装) · [从源码运行](#-从源码运行) · [打包](#-打包) · [许可证](#-许可证)

</div>

---

## ✨ 特性

### 界面 · 设计
- **亚克力毛玻璃**无边框窗口，Windows 11 圆角 / DWM 半透明背景
- **3D Cover Flow 专辑转盘**：真实 3D 透视的封面流淌、封面倒影（平滑渐隐）
- **全屏沉浸式正在播放**：专辑取色 + 封面模糊环境光、大封面 + 倒影、歌词预览；进入 5 秒无操作自动隐藏控件，鼠标一动即恢复
- **响应式沉浸布局**：宽屏「封面左 / 信息右」，方屏「封面上 / 信息下」
- **悬浮胶囊控制栏**：磨砂玻璃，播放 / 进度 / 音量 / 音质
- **迷你悬浮窗**：托盘右键 → 悬浮窗，置顶无边框，封面 + 歌名 + 播放控制，背景为封面平均色
- 所有可交互元素都有过渡动画（悬停、按压、弹入、淡入淡出）

### 播放 · 音质
- **多格式**：mp3 / flac / wav / ogg / opus / aac / m4a / alac / ape / dsf / dff（FFmpeg 能解码的都支持）
- **WASAPI 独占模式**、按源采样率输出、可选输出采样率（44.1k ~ 384k）
- **10 段均衡器**、ReplayGain 响度均衡（后台扫描）、预增益、限幅、EQ 余量补偿
- **实时 FFT 频谱** + 电平可视化
- **精确 seek**、四种播放模式、自动下一首
- **无边框窗口缩放**：四边 + 四角斜向缩放；空格 / 方向键 / Tab 快捷键

### 曲库 · 组织
- 曲库 / 专辑 / 艺人 三视图
- **拼音首字母分组**、搜索（Ctrl+F）、按歌名 / 歌手 / 专辑 / 时长 / 年份 / 采样率 / 添加时间排序
- **艺人归并**：`The Weeknd, Kendrick Lamar`、`feat. / ft. / & / with` 等合作曲自动归到主艺人
- 专辑详情、艺人详情（专辑合集）、艺人圆形头像
- 歌曲右键菜单：查看信息 / 在资源管理器显示 / 复制路径 / 移除
- 专辑转盘键盘切换：← → ↑ ↓ Tab

### 其他
- 歌词：内嵌 / `.lrc`，逐行滚动高亮
- 迷你悬浮窗、托盘常驻（左键唤起、右键菜单、悬浮窗）、最小化/关闭动画
- 托盘菜单：显示主窗口 / 播放暂停 / 上一首 / 下一首 / 悬浮窗 / 退出
- 曲库持久化（`library.json`）、封面缩略图缓存、增益缓存

## 📸 截图

| 主界面 | 专辑 Cover Flow |
| --- | --- |
| ![主界面](assets/screenshots/main.png) | ![Cover Flow](assets/screenshots/coverflow.png) |

| 全屏沉浸式正在播放 |
| --- |
| ![沉浸式](assets/screenshots/immersive.png) |

## ⬇️ 下载安装

> 安装包与 MSIX 在 [Releases](../../releases) 页面发布（发布后自动生成）。

- **安装版（.exe）**：`Tonalume-Setup-x.y.z.exe`，双击安装，自动创建开始菜单快捷方式
- **MSIX**：`Tonalume-x.y.z.msix`，适用于 Windows 10 1809+ / Windows 11，可侧载或上架 Microsoft Store
- **便携版**：解压 `Tonalume-x.y.z-win64.zip` 后直接运行 `Tonalume.exe`

> 数据目录：源码运行在 `./data`；安装版 / MSIX 在 `%APPDATA%\Tonalume`（可用 `TONALUME_DATA_DIR` 覆盖）。

## 🔧 从源码运行

环境：Windows 10/11、Python 3.9+（推荐 3.12/3.13）。

```bash
pip install -r requirements.txt
python app.py          # 启动图形界面（PySide6 + QML）
python cli.py          # 交互式命令行（输入 help 看命令）
```

`requirements.txt` 已包含 `imageio-ffmpeg`（自带 ffmpeg，无需单独安装）。

### 目录结构

```
.
├─ app.py                  # PySide6 + QML 入口 / Backend 桥接
├─ player_core.py          # 播放引擎（FFmpeg → numpy/scipy DSP → sounddevice/WASAPI）
├─ cli.py                  # 命令行启动器
├─ service.py              # JSON-RPC over stdin/stdout（供外部前端调用）
├─ qml/                    # QML 界面（main.qml / CoverFlow.qml / Reflect.qml ...）
├─ ui/icon.png|icon.ico    # 应用图标
├─ assets/                 # README / 商店素材（截图、图标）
├─ packaging/              # PyInstaller spec、Inno Setup 脚本、MSIX 清单与资源
├─ docs/                   # 隐私政策、EULA、路线图
├─ legacy/                 # 早期 Electron / Web 原型（不参与构建）
├─ data/                   # 本地数据（已 .gitignore，不提交）
└─ .github/                # CI、Issue 模板、FUNDING
```

## 📦 打包

需要：Python 依赖 + PyInstaller（`pip install pyinstaller`）、[Inno Setup 6](https://jrsoftware.org/isdl.php)（生成 exe 安装包）、Windows SDK（`makeappx` / `signtool`，生成 MSIX）。

```powershell
# 1) 打包成 onedir（dist/Tonalume/Tonalume.exe）
python -m PyInstaller packaging\tonalume.spec --noconfirm --clean

# 2) 生成 exe 安装包（需 Inno Setup）
iscc packaging\windows\tonalume.iss

# 3) 生成 MSIX（需 Windows SDK）
makeappx pack /d packaging\msix\layout /p release\Tonalume-3.0.0.msix /o
```

详细步骤见 [packaging/README.md](packaging/README.md)。

## 📄 许可证

本项目采用 **AGPL-3.0 与商业授权双许可**：

- 个人 / 学习 / 开源用途：遵循 [GNU AGPL v3](LICENSE)
- 闭源分发 / 商业发行 / 付费上架：需购买**商业授权**，见 [COMMERCIAL_LICENSE.md](COMMERCIAL_LICENSE.md)

第三方组件：PySide6 (LGPL-3.0)、FFmpeg (LGPL/GPL，由 `imageio-ffmpeg` 分发)、numpy/scipy (BSD)、sounddevice (MIT)、mutagen (BSD)、pypinyin (MIT)、Pillow (HPND) 等，详见 [docs/THIRD_PARTY.md](docs/THIRD_PARTY.md)。

## 🤝 参与 / 支持

- 欢迎 [提 Issue](../../issues) 反馈问题或想法，也欢迎点个 ⭐ Star
- 喜欢这个项目、想支持我继续更新？欢迎来 **爱发电** 请我喝杯咖啡：

  👉 **[https://afdian.com/a/tonalume](https://afdian.com/a/tonalume)**

  你的支持会用在：新功能开发、系统适配、界面打磨与日常维护。

---

<div align="center"><sub>Tonalume · 玻璃音匣 — Light through glass, music through you.</sub></div>
