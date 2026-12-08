; Nightwish Servermanager – Setup (Inno Setup 6)
; Bauen: setup\build_setup.ps1  ->  release\NightwishServermanager-Setup-<Version>.exe
; Pro:   build_setup.ps1 -Edition Pro -Quelle <Pro-Ordner>  (gleiche AppId: Pro ersetzt Free beim Installieren)
#ifndef Edition
  #define Edition "Free"
#endif
#ifndef Quelle
  #define Quelle ".."
#endif
#if Edition == "Pro"
  #define AppName "Nightwish Servermanager Pro"
  #define Datei "NightwishServermanagerPro-Setup-"
#else
  #define AppName "Nightwish Servermanager"
  #define Datei "NightwishServermanager-Setup-"
#endif
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

[Setup]
AppId={{6E1C4C1B-7B4F-4F0D-9C2A-6A5F3E2B9D11}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher=Lucania
AppComments=Local web-based game server manager for Windows
DefaultDirName=C:\Nightwish Servermanager
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#Quelle}\release
OutputBaseFilename={#Datei}{#AppVersion}
SetupIconFile={#Quelle}\Monitor\bilder\favicon.ico
UninstallDisplayIcon={app}\Monitor\bilder\favicon.ico
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ShowLanguageDialog=yes
LanguageDetectionMethod=none
CloseApplications=no

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "de"; MessagesFile: "compiler:Languages\German.isl"

[CustomMessages]
de.KontoTitel=Admin-Konto und Port
de.KontoText=Mit diesem Konto meldest du dich im Servermanager an.
de.KontoName=Admin-Name (3 bis 24 Zeichen):
de.KontoPw=Passwort (mindestens 8 Zeichen):
de.KontoPw2=Passwort wiederholen:
de.KontoPort=Port der Weboberfläche:
de.FehlerName=Der Admin-Name muss 3 bis 24 Zeichen lang sein (Buchstaben, Zahlen, _ . -).
de.FehlerPw=Das Passwort muss mindestens 8 Zeichen haben.
de.FehlerPw2=Die Passwörter stimmen nicht überein.
de.FehlerPort=Bitte einen Port zwischen 1024 und 65535 angeben.
de.TaskFirewall=Weboberfläche im lokalen Netzwerk freigeben (Firewall)
de.TaskSteam=SteamCMD herunterladen (für ARK, Palworld, 7 Days to Die, Valheim, Rust und weitere Steam-Spiele)
de.TaskIcon=Desktop-Verknüpfung anlegen
de.Einrichten=Servermanager wird eingerichtet …
de.Oeffnen=Servermanager jetzt öffnen
de.FertigHinweis=Hinweise zu den Spielen:%n%n• Farming Simulator 25: Den Dedicated Server lädst du mit deiner Lizenz selbst bei Giants herunter und installierst ihn vorher: https://eshop.giants-software.com/downloads.php%n• Subnautica (Nitrox): Nitrox selbst herunterladen und entpacken (https://nitrox.rux.gg/download), Subnautica muss über Steam installiert sein.%n• ARK, Minecraft, Palworld, 7 Days to Die, Valheim, Enshrouded, Satisfactory, Project Zomboid, V Rising, Conan Exiles und Rust installierst du direkt im Servermanager.%n%nZugriff von außerhalb deines Netzwerks richtest du selbst ein.
de.UpdateHinweis=Vorhandene Installation gefunden: Konfiguration, Benutzer und Daten bleiben erhalten.
en.KontoTitel=Admin account and port
en.KontoText=You sign in to the server manager with this account.
en.KontoName=Admin name (3 to 24 characters):
en.KontoPw=Password (at least 8 characters):
en.KontoPw2=Repeat password:
en.KontoPort=Web interface port:
en.FehlerName=The admin name must be 3 to 24 characters (letters, digits, _ . -).
en.FehlerPw=The password must have at least 8 characters.
en.FehlerPw2=The passwords do not match.
en.FehlerPort=Please enter a port between 1024 and 65535.
en.TaskFirewall=Allow the web interface on the local network (firewall)
en.TaskSteam=Download SteamCMD (for ARK, Palworld, 7 Days to Die, Valheim, Rust and other Steam games)
en.TaskIcon=Create desktop shortcut
en.Einrichten=Setting up the server manager …
en.Oeffnen=Open the server manager now
en.FertigHinweis=Notes on the games:%n%n• Farming Simulator 25: download the dedicated server with your license from Giants and install it first: https://eshop.giants-software.com/downloads.php%n• Subnautica (Nitrox): download and extract Nitrox yourself (https://nitrox.rux.gg/download); Subnautica must be installed via Steam.%n• ARK, Minecraft, Palworld, 7 Days to Die, Valheim, Enshrouded, Satisfactory, Project Zomboid, V Rising, Conan Exiles and Rust are installed directly in the server manager.%n%nAccess from outside your network is up to you.
en.UpdateHinweis=Existing installation found: configuration, users and data are kept.

[Tasks]
Name: "firewall"; Description: "{cm:TaskFirewall}"
Name: "steamcmd"; Description: "{cm:TaskSteam}"
Name: "icon"; Description: "{cm:TaskIcon}"

[Files]
Source: "{#Quelle}\install.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Quelle}\README.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Quelle}\Monitor\*"; DestDir: "{app}\Monitor"; Excludes: "config.json,daten\*,app_profil\*,*.log"; Flags: ignoreversion recursesubdirs createallsubdirs

[UninstallRun]
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\install.ps1"" -Entfernen -Ziel ""{app}"""; Flags: runhidden waituntilterminated; RunOnceId: "Entfernen"

[Run]
Filename: "http://localhost:{code:GetPort}/"; Description: "{cm:Oeffnen}"; Flags: postinstall shellexec nowait skipifsilent

[Code]
var
  KontoSeite: TInputQueryWizardPage;
  IstUpdate: Boolean;

function GetPort(Param: String): String;
begin
  if IstUpdate then Result := '8090' else Result := Trim(KontoSeite.Values[3]);
end;

procedure InitializeWizard;
begin
  IstUpdate := False;
  KontoSeite := CreateInputQueryPage(wpSelectTasks, CustomMessage('KontoTitel'), CustomMessage('KontoText'), '');
  KontoSeite.Add(CustomMessage('KontoName'), False);
  KontoSeite.Add(CustomMessage('KontoPw'), True);
  KontoSeite.Add(CustomMessage('KontoPw2'), True);
  KontoSeite.Add(CustomMessage('KontoPort'), False);
  KontoSeite.Values[0] := 'admin';
  KontoSeite.Values[3] := '8090';
end;

function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := False;
  if (PageID = KontoSeite.ID) then begin
    IstUpdate := FileExists(ExpandConstant('{app}\Monitor\config.json'));
    Result := IstUpdate;
  end;
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var
  Name, Pw: String;
  Port, I: Integer;
  Ok: Boolean;
begin
  Result := True;
  if CurPageID = wpSelectDir then begin
    IstUpdate := FileExists(ExpandConstant('{app}\Monitor\config.json'));
    if IstUpdate and not WizardSilent then MsgBox(CustomMessage('UpdateHinweis'), mbInformation, MB_OK);
  end;
  if CurPageID = KontoSeite.ID then begin
    Name := Trim(KontoSeite.Values[0]);
    Ok := (Length(Name) >= 3) and (Length(Name) <= 24);
    for I := 1 to Length(Name) do
      if Pos(Name[I], 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-') = 0 then Ok := False;
    if not Ok then begin MsgBox(CustomMessage('FehlerName'), mbError, MB_OK); Result := False; exit; end;
    Pw := KontoSeite.Values[1];
    if Length(Pw) < 8 then begin MsgBox(CustomMessage('FehlerPw'), mbError, MB_OK); Result := False; exit; end;
    if Pw <> KontoSeite.Values[2] then begin MsgBox(CustomMessage('FehlerPw2'), mbError, MB_OK); Result := False; exit; end;
    Port := StrToIntDef(Trim(KontoSeite.Values[3]), 0);
    if (Port < 1024) or (Port > 65535) then begin MsgBox(CustomMessage('FehlerPort'), mbError, MB_OK); Result := False; exit; end;
  end;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  R: Integer;
begin
  { laufende Instanz anhalten, damit Dateien ersetzt werden koennen }
  Exec('schtasks.exe', '/End /TN "Nightwish Servermanager"', '', SW_HIDE, ewWaitUntilTerminated, R);
  Result := '';
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Args, PwDatei: String;
  R: Integer;
begin
  if CurStep = ssPostInstall then begin
    IstUpdate := FileExists(ExpandConstant('{app}\Monitor\config.json'));
    WizardForm.StatusLabel.Caption := CustomMessage('Einrichten');
    Args := '-NoProfile -ExecutionPolicy Bypass -File "' + ExpandConstant('{app}\install.ps1') + '" -Unbeaufsichtigt -Ziel "' + ExpandConstant('{app}') + '"';
    if not IstUpdate then begin
      PwDatei := ExpandConstant('{tmp}\nw_pw.txt');
      SaveStringToFile(PwDatei, KontoSeite.Values[1], False);
      Args := Args + ' -AdminName "' + Trim(KontoSeite.Values[0]) + '" -AdminPasswortDatei "' + PwDatei + '" -Port ' + Trim(KontoSeite.Values[3]);
    end;
    if WizardIsTaskSelected('firewall') then Args := Args + ' -Firewall';
    if not WizardIsTaskSelected('steamcmd') then Args := Args + ' -OhneSteamCmd';
    if not WizardIsTaskSelected('icon') then Args := Args + ' -KeineVerknuepfung';
    Exec('powershell.exe', Args, ExpandConstant('{app}'), SW_HIDE, ewWaitUntilTerminated, R);
    if FileExists(PwDatei) then DeleteFile(PwDatei);
  end;
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if CurPageID = wpFinished then
    WizardForm.FinishedLabel.Caption := WizardForm.FinishedLabel.Caption + #13#10#13#10 + CustomMessage('FertigHinweis');
end;
