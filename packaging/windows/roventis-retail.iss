; Roventis Retail — Inno Setup installer (Windows)
; Build: flutter build windows --release, then ISCC packaging\windows\roventis-retail.iss
; Unsigned until a code-signing certificate is configured. Windows real-PC test still required.
#define MyAppName "Roventis Retail"
#define MyAppVersion "0.5.0"
#define MyAppPublisher "Roventis Technologies"
[Setup]
AppId={{8F3A2C41-ROVENTIS-RETAIL}}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\Roventis Retail
DefaultGroupName=Roventis Retail
OutputDir=..\..\dist\windows
OutputBaseFilename=Roventis-Retail-Setup-0.5.0
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesInstallIn64BitMode=x64compatible
[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Additional shortcuts:"
[Files]
Source: "..\..\apps\retail_app\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
[Icons]
Name: "{group}\Roventis Retail"; Filename: "{app}\roventis_retail.exe"
Name: "{autodesktop}\Roventis Retail"; Filename: "{app}\roventis_retail.exe"; Tasks: desktopicon
[Run]
Filename: "{app}\roventis_retail.exe"; Description: "Launch Roventis Retail"; Flags: nowait postinstall skipifsilent
