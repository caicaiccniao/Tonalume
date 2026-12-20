# 参与贡献

感谢你愿意参与 Tonalume（玻璃音匣）！

## 提 Issue

- 用 `.github/ISSUE_TEMPLATE` 里的模板，写清楚版本、环境、复现步骤、期望结果
- 界面问题请附截图（设置页里的版本号 + Windows 版本）

## 提 PR

1. Fork 本仓库并创建分支：`feat/xxx` 或 `fix/xxx`
2. 保持改动聚焦，说明动机与效果
3. 自测：`python app.py` 启动，确认没有 QML 报错
4. 提交 PR 时说明关联 Issue

## 代码约定

- 后端 `player_core.py`：纯 Python（FFmpeg + WASAPI + numpy/scipy DSP）
- 前端 `app.py`（PySide6 Backend）+ `qml/*.qml`
- 不要改动 `data/`（用户数据），不要提交 `release/` `dist/` `build/`
- 提交前请确认许可证：贡献代码默认按 AGPL-3.0（以及作者的商业授权）发布
