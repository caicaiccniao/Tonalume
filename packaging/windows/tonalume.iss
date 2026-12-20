; Tonalume · 玻璃音匣 — Inno Setup 安装脚本（Inno Setup 6 / 7 通用）
; 构建：iscc packaging\windows\tonalume.iss
; 产物：release\Tonalume-Setup-3.0.0.exe

#define MyAppName "Tonalume"
#define MyAppDisplayName "Tonalume · 玻璃音匣"
#define MyAppVersion "3.0.0"
#define MyAppPublisher "caicaiccniao"
#define MyAppURL "https://github.com/caicaiccniao/Tonalume"
#define MyAppExeName "Tonalume.exe"

[Setup]
AppId={{8E6C3A1F-4B2D-4F7E-9C1A-7D5B2E8F3A60}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppDisplayName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}/issues
AppUpdatesURL={#MyAppURL}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppDisplayName}
OutputDir=..\..\release
OutputBaseFilename=Tonalume-Setup-{#MyAppVersion}
SetupIconFile=..\..\ui\icon.ico
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
; 需要管理员权限：部分机器/安全策略下，普通权限的安装器无法在 %TEMP% 创建解压目录（错误 5）
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes

[Languages]
Name: "chinesesimp"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式"; GroupDescription: "附加任务:"; Flags: unchecked

[Files]
; 程序本体（PyInstaller onedir 产物）
Source: "..\..\dist\Tonalume\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Comment: "{#MyAppDisplayName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon; Comment: "{#MyAppDisplayName}"

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "启动 {#MyAppDisplayName}"; Flags: nowait postinstall skipifsilent
