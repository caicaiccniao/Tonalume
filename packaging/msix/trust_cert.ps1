# 将自签名证书安装到「本地计算机」的受信任根与受信任人（需要管理员权限）
$ErrorActionPreference = 'Continue'
$cer = 'G:\DeepSeek\MusicPlayer\release\Tonalume-SelfSigned.cer'
$log = 'C:\Users\ASUS\AppData\Local\Temp\tonalume_trust2.log'
Set-Content -Path $log -Value "start $(Get-Date -Format o)" -Encoding UTF8
try {
  Import-Certificate -FilePath $cer -CertStoreLocation 'Cert:\LocalMachine\Root' -ErrorAction Stop | Out-Null
  Add-Content -Path $log -Value 'Root OK' -Encoding UTF8
} catch { Add-Content -Path $log -Value ("Root FAIL: " + $_.Exception.Message) -Encoding UTF8 }
try {
  Import-Certificate -FilePath $cer -CertStoreLocation 'Cert:\LocalMachine\TrustedPeople' -ErrorAction Stop | Out-Null
  Add-Content -Path $log -Value 'TrustedPeople OK' -Encoding UTF8
} catch { Add-Content -Path $log -Value ("TrustedPeople FAIL: " + $_.Exception.Message) -Encoding UTF8 }
Add-Content -Path $log -Value "done $(Get-Date -Format o)" -Encoding UTF8
