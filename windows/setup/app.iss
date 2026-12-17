; Installer for the Nightwish Servermanager Windows app (the desktop client, not the server itself).
; Per-user install, no admin rights needed. Built by .github/workflows/windows-app.yml:
;   iscc /DAppVersion=1.9.0 /DSourceDir=<publish folder> windows\setup\app.iss
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\NightwishWin\bin\publish"
#endif

[Setup]
AppId={{6B1E3C1A-8D57-4C11-9E7A-2F3B6A0C9D41}
AppName=Nightwish Servermanager App
AppVersion={#AppVersion}
AppPublisher=Nightwish Gaming
AppPublisherURL=https://github.com/lucal2211/Nightwish-Servermanager
DefaultDirName={localappdata}\Programs\Nightwish Servermanager App
DefaultGroupName=Nightwish Servermanager
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\..\release
OutputBaseFilename=NightwishServermanager-WindowsApp-Setup
SetupIconFile=..\NightwishWin\Assets\app.ico
UninstallDisplayIcon={app}\NightwishServermanager.exe
UninstallDisplayName=Nightwish Servermanager App
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "de"; MessagesFile: "compiler:Languages\German.isl"

[CustomMessages]
en.Autostart=Start with Windows (in the notification area)
de.Autostart=Mit Windows starten (im Infobereich)
en.Launch=Open Nightwish Servermanager
de.Launch=Nightwish Servermanager öffnen

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "autostart"; Description: "{cm:Autostart}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs

[Icons]
Name: "{userprograms}\Nightwish Servermanager"; Filename: "{app}\NightwishServermanager.exe"
Name: "{userdesktop}\Nightwish Servermanager"; Filename: "{app}\NightwishServermanager.exe"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "Nightwish Servermanager"; ValueData: """{app}\NightwishServermanager.exe"" --tray"; Tasks: autostart; Flags: uninsdeletevalue

[Run]
Filename: "{app}\NightwishServermanager.exe"; Description: "{cm:Launch}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "taskkill"; Parameters: "/IM NightwishServermanager.exe /F"; Flags: runhidden; RunOnceId: "StopApp"
