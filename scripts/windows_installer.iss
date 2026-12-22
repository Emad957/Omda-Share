; Inno Setup script for OmdaShare Windows Installer
; Prerequisites:
;   1) cd app && flutter build windows --release
;   2) Open this script in Inno Setup Compiler (https://jrsoftware.org/isinfo.php) and click Build.

#define MyAppName "OmdaShare"
#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif
#define MyAppPublisher "OmdaShare"
#define MyAppExeName "omdashare.exe"
#define ReleaseDir "..\app\build\windows\x64\runner\Release"

[Setup]
AppId={{8D6B4B2A-5E6C-4C32-A9A5-91D5A21F4B10}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
AllowNoIcons=yes
OutputDir=Output
OutputBaseFilename=OmdaShare-Setup-{#MyAppVersion}
SetupIconFile=..\app\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName} {#MyAppVersion}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=admin

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "contextmenu"; Description: "Add 'Share with OmdaShare' to Windows Right-Click menu"; GroupDescription: "Windows Integration"
Name: "sendto"; Description: "Add 'OmdaShare' to Windows Right-Click -> Send to menu"; GroupDescription: "Windows Integration"
Name: "firewall"; Description: "Allow OmdaShare through Windows Defender Firewall (TCP 53318-53319, UDP 53317)"; GroupDescription: "Network"

[Files]
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon
Name: "{usersendto}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: sendto

[Registry]
Root: HKCU; Subkey: "Software\Classes\*\shell\OmdaShare"; ValueType: string; ValueName: ""; ValueData: "Share with OmdaShare"; Flags: uninsdeletekey; Tasks: contextmenu
Root: HKCU; Subkey: "Software\Classes\*\shell\OmdaShare"; ValueType: string; ValueName: "Icon"; ValueData: """{app}\{#MyAppExeName}"",0"; Tasks: contextmenu
Root: HKCU; Subkey: "Software\Classes\*\shell\OmdaShare\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"" ""%1"""; Tasks: contextmenu
Root: HKCU; Subkey: "Software\Classes\Directory\shell\OmdaShare"; ValueType: string; ValueName: ""; ValueData: "Share with OmdaShare"; Flags: uninsdeletekey; Tasks: contextmenu
Root: HKCU; Subkey: "Software\Classes\Directory\shell\OmdaShare"; ValueType: string; ValueName: "Icon"; ValueData: """{app}\{#MyAppExeName}"",0"; Tasks: contextmenu
Root: HKCU; Subkey: "Software\Classes\Directory\shell\OmdaShare\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"" ""%1"""; Tasks: contextmenu

[Run]
Filename: "netsh.exe"; Parameters: "advfirewall firewall add rule name=""OmdaShare Transfer TCP"" dir=in action=allow protocol=TCP localport=53318,53319 profile=any"; Flags: runhidden waituntilterminated; Tasks: firewall
Filename: "netsh.exe"; Parameters: "advfirewall firewall add rule name=""OmdaShare Discovery UDP"" dir=in action=allow protocol=UDP localport=53317 profile=any"; Flags: runhidden waituntilterminated; Tasks: firewall
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
