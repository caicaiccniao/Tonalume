# 打包说明

所有构建产物输出到仓库根目录的 `release/`（已 gitignore）。

## 0. 准备环境

```powershell
pip install -r requirements.txt
pip install pyinstaller
```

- **exe 安装包**：需要 [Inno Setup](https://jrsoftware.org/isdl.php)（`ISCC.exe`）
- **MSIX**：需要 Windows SDK 的 `makeappx.exe` / `signtool.exe`
  （典型路径 `C:\Program Files (x86)\Windows Kits\10\bin\10.0.19041.0\x64\`）

## 1. PyInstaller（onedir）

```powershell
python -m PyInstaller packaging\tonalume.spec --noconfirm --clean --distpath dist --workpath build
```

产物：`dist\Tonalume\Tonalume.exe` + `_internal\`。

- 清单：`packaging\tonalume.spec`
- 版本资源：`packaging\version_info.txt`
- 已裁剪 WebEngine / Quick3D / 其他样式等用不到的 Qt 模块，体积约 360MB

## 2. exe 安装包（Inno Setup）

```powershell
& "C:\Program Files\Inno Setup 7\ISCC.exe" packaging\windows\tonalume.iss
```

产物：`release\Tonalume-Setup-3.0.0.exe`

- 脚本：`packaging\windows\tonalume.iss`
- 默认安装到 `%LOCALAPPDATA%\Programs\Tonalume`（`PrivilegesRequired=lowest`，免管理员）
- 卸载信息写入 `HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\{8E6C3A1F-...}_is1`

## 3. MSIX

```powershell
powershell -ExecutionPolicy Bypass -File packaging\msix\build_msix.ps1
# 带自签名：
powershell -ExecutionPolicy Bypass -File packaging\msix\build_msix.ps1 -Sign
```

产物：`release\Tonalume-3.0.0.msix`

- 清单：`packaging\msix\AppxManifest.xml`
- 图标：`packaging\msix\make_assets.py` 生成到 `packaging\msix\layout\Assets\`
- 清单里 `Identity Publisher="CN=Tonalume"` 必须与签名证书 Subject 一致
  - 本仓库用自签名证书（`release\Tonalume-SelfSigned.cer` / `.pfx`）做侧载测试
  - **上架 Microsoft Store** 时：把 `Publisher` 改成 Partner Center 给你的身份（如 `CN=xxxx`），在 Partner Center 提交时由商店重新签名（无需本地签名）

### 侧载安装 MSIX

1. 双击 `release\Tonalume-SelfSigned.cer` → 安装证书 → 本地计算机 → **受信任的根证书颁发机构**
2. 双击 `release\Tonalume-3.0.0.msix`，或：
   ```powershell
   Add-AppxPackage "release\Tonalume-3.0.0.msix"
   ```

## 4. 数据目录

| 运行方式 | 数据目录 |
| --- | --- |
| 源码运行 | `数据在仓库 data\` |
| 打包版 / 安装版 / MSIX | `%APPDATA%\Tonalume` |
| 任意 | 环境变量 `TONALUME_DATA_DIR` 可覆盖 |

## 5. GitHub Actions

`.github/workflows/build.yml` 在 push tag（`v*`）时自动构建 PyInstaller 产物并生成 zip 作为 Release 附件。
安装包（Inno Setup）与 MSIX 需要 Windows SDK / Inno Setup，可在本地构建后手动上传到 Release。
