# 生成 MSIX 包（需要：Python + Pillow、Windows SDK 的 makeappx；签名可选 signtool）
# 用法：
#   powershell -ExecutionPolicy Bypass -File packaging\msix\build_msix.ps1
#   powershell -ExecutionPolicy Bypass -File packaging\msix\build_msix.ps1 -Sign
param(
  [string]$Version = "3.0.0",
  [string]$Publisher = "CN=Tonalume",
  [switch]$Sign,
  [string]$PfxPath = "",
  [string]$PfxPassword = ""
)

$ErrorActionPreference = "Stop"
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root = (Resolve-Path (Join-Path $Here "..\..")).Path
$Layout = Join-Path $Here "layout"
$Release = Join-Path $Root "release"
$Python = "C:\Users\ASUS\miniconda3\python.exe"
$MakeAppx = "C:\Program Files (x86)\Windows Kits\10\bin\10.0.19041.0\x64\makeappx.exe"
$SignTool = "C:\Program Files (x86)\Windows Kits\10\bin\10.0.19041.0\x64\signtool.exe"

if (-not (Test-Path $MakeAppx)) { throw "找不到 makeappx.exe：$MakeAppx" }

# 1) 图标资源
if (Test-Path $Layout) { Remove-Item $Layout -Recurse -Force }
New-Item -ItemType Directory -Force -Path $Layout | Out-Null
& $Python (Join-Path $Here "make_assets.py") | Out-Null
Copy-Item (Join-Path $Here "AppxManifest.xml") (Join-Path $Layout "AppxManifest.xml") -Force
# 版本/Publisher 写入清单
$manifestPath = Join-Path $Layout "AppxManifest.xml"
$xml = Get-Content $manifestPath -Raw -Encoding UTF8
$xml = $xml.Replace('Version="3.0.0.0"', "Version=`"$Version.0`"")
if ($Publisher -ne 'CN=Tonalume') {
  $xml = $xml.Replace('Publisher="CN=Tonalume"', "Publisher=`"$Publisher`"")
}
[IO.File]::WriteAllText($manifestPath, $xml, (New-Object System.Text.UTF8Encoding($false)))

$appDir = Join-Path $Layout "Tonalume"
Copy-Item (Join-Path $Root "dist\Tonalume") $appDir -Recurse -Force

# 3) 打包
New-Item -ItemType Directory -Force -Path $Release | Out-Null
$Msix = Join-Path $Release "Tonalume-$Version.msix"
if (Test-Path $Msix) { Remove-Item $Msix -Force }
& $MakeAppx pack /d $Layout /p $Msix /o
if ($LASTEXITCODE -ne 0) { throw "makeappx 失败" }
"MSIX: $Msix ({0:N1} MB)" -f ((Get-Item $Msix).Length / 1MB)

# 4) 签名（可选）
if ($Sign) {
  if (-not $PfxPath) {
    $pfx = Join-Path $Release "Tonalume-SelfSigned.pfx"
    $pass = if ($PfxPassword) { $PfxPassword } else { "Tonalume123" }
    $cert = New-SelfSignedCertificate -Type Custom -Subject "CN=$Publisher" -KeyUsage DigitalSignature `
      -FriendlyName "Tonalume Self-Signed" -CertStoreLocation "Cert:\CurrentUser\My" `
      -TextExtension @("2.5.29.37={text}1.3.6.1.5.5.7.3.3")
    $sec = ConvertTo-SecureString -String $pass -Force -AsPlainText
    Export-PfxCertificate -Cert $cert -FilePath $pfx -Password $sec | Out-Null
    Export-Certificate -Cert $cert -FilePath (Join-Path $Release "Tonalume-SelfSigned.cer") | Out-Null
    # 信任（当前用户）
    Import-Certificate -FilePath (Join-Path $Release "Tonalume-SelfSigned.cer") -CertStoreLocation "Cert:\CurrentUser\TrustedPeople" | Out-Null
    $PfxPath = $pfx; $PfxPassword = $pass
  }
  & $SignTool sign /fd SHA256 /f $PfxPath /p $PfxPassword $Msix
  if ($LASTEXITCODE -ne 0) { throw "signtool 失败" }
  "signed: $Msix"
}
