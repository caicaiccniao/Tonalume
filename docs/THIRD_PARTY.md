# 第三方组件与许可证（Third-Party Notices）

Tonalume 使用了以下开源组件，特此声明：

| 组件 | 用途 | 许可 |
| --- | --- | --- |
| PySide6 / Qt 6 | GUI 框架（QtCore/QtGui/QtQml/QtQuick） | LGPL-3.0（[Qt licensing](https://www.qt.io/licensing/)） |
| FFmpeg（经 `imageio-ffmpeg` 分发） | 音频解码 | LGPL-2.1+ / GPL（取决于构建，见 [FFmpeg license](https://ffmpeg.org/legal.html)） |
| numpy | 数值计算 | BSD-3-Clause |
| scipy | DSP（均衡器 / 滤波） | BSD-3-Clause |
| sounddevice | PortAudio 音频输出 | MIT |
| imageio-ffmpeg | FFmpeg 二进制封装 | BSD-2-Clause |
| mutagen | 音频标签读取 | GPL-2.0+（作为独立库使用） |
| pypinyin | 拼音首字母分组 | MIT |
| Pillow | 封面处理 | MIT-CMU / HPND |
| PyInstaller（仅构建时） | 打包 | GPL-2.0-with-bootloader-exception |

## 说明

- Qt / PySide6 采用 LGPL-3.0：本项目动态链接 Qt，并遵守 LGPL 条款；如果你修改了 Qt 本身，请按 LGPL 公开对 Qt 的修改。
- FFmpeg 的具体许可证取决于 `imageio-ffmpeg` 附带的构建版本；若你需要闭源商业分发，请自行确认 FFmpeg 构建是否包含 GPL 组件，或替换为 LGPL 构建。
- 以上信息仅供参考，不构成法律意见。
