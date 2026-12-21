# ============================================================
#  Nightwish ARK - Server-Monitor (BattleMetrics-Stil)
#  Fragt alle Server per RCON ab, speichert den Verlauf und stellt
#  eine Webseite bereit:  http://<Server>:<Port>/
#  Laeuft als geplanter Task "ARK Monitor" (Konto SYSTEM) beim Systemstart.
#  Einstellungen: config.json   Zugangsdaten: ZUGANGSDATEN.txt
# ============================================================

$ErrorActionPreference = "Stop"
$Basis   = $PSScriptRoot
$Daten   = Join-Path $Basis "daten"
$LogDatei = Join-Path $Basis "monitor.log"
. (Join-Path $Basis "Rcon.ps1")
New-Item -ItemType Directory -Force -Path $Daten, (Join-Path $Daten "zaehlung") | Out-Null

function Write-Log($text) {
    $zeile = "[{0:yyyy-MM-dd HH:mm:ss}] {1}" -f (Get-Date), $text
    try { Add-Content -LiteralPath $LogDatei -Value $zeile -Encoding UTF8 } catch {}
    if ($script:DiscordBereit) { try { Send-LogEreignis $text } catch {} }
    # Log klein halten
    try { if ((Get-Item -LiteralPath $LogDatei).Length -gt 5MB) { Move-Item -LiteralPath $LogDatei "$LogDatei.alt" -Force } } catch {}
}
function Get-Hash($text) {
    $sha = [Security.Cryptography.SHA256]::Create()
    -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($text)) | ForEach-Object { $_.ToString("x2") })
}

# ---------- Konfiguration ----------
$KonfigDatei = Join-Path $Basis "config.json"
if (-not (Test-Path $KonfigDatei)) {
    $pw = -join ((48..57) + (65..90) + (97..122) | Get-Random -Count 14 | ForEach-Object { [char]$_ })
    $k = [ordered]@{
        Port = 8090; AbfrageSekunden = 60; Benutzer = "admin"; PasswortHash = (Get-Hash $pw)
        Auslassen = @("Test"); VerlaufTage = 90
    }
    $k | ConvertTo-Json | Set-Content -LiteralPath $KonfigDatei -Encoding UTF8
    @"
Nightwish ARK Monitor - Zugangsdaten
====================================
Adresse:   http://<IP-des-Servers>:$($k.Port)/
Benutzer:  $($k.Benutzer)
Passwort:  $pw

Passwort aendern: in der App "ARK Tools" oder neues Passwort mit
  Benutzer-Bereich im Servermanager
"@ | Set-Content -LiteralPath (Join-Path $Basis "ZUGANGSDATEN.txt") -Encoding UTF8
}
$K = Get-Content -LiteralPath $KonfigDatei -Raw | ConvertFrom-Json
# Pfade und Umgebung aus config.json (mit Standardwerten, damit der Manager auch ohne diese Eintraege laeuft)
function Get-KonfigWert($name, $standard) { if ($K.PSObject.Properties[$name] -and "$($K.$name)") { $K.$name } else { $standard } }
$Werkzeuge = Split-Path $Basis -Parent                                            # Ordner, in dem Monitor, steamcmd, Java liegen
$WinBenutzer = Get-KonfigWert "WindowsBenutzer" "Administrator"                  # Konto fuer Aufgaben, die eine Benutzersitzung brauchen (FS25, Nitrox)
$WinProfil = Get-KonfigWert "WindowsProfil" (Join-Path (Split-Path $env:PUBLIC -Parent) $WinBenutzer)
$BackupBasis = Get-KonfigWert "BackupOrdner" (Join-Path $Werkzeuge "Backups")    # Standardordner fuer Spiel-Backups
$ServerBasis = Get-KonfigWert "ServerOrdner" (Join-Path $Werkzeuge "Server")      # Vorschlag fuer neue Spieleserver
$ArkBasis = Get-KonfigWert "ArkOrdner" (Join-Path $ServerBasis "ARK")             # Vorschlag fuer neue ARK-Server
$OeffentlicheIP = Get-KonfigWert "OeffentlicheIP" ""                              # optional: externe IP (z. B. fuer Palworld PublicIP)
$SteamCmdPfad = Get-KonfigWert "SteamCmd" (Join-Path $Werkzeuge "steamcmd\steamcmd.exe")

# ---------- Zustand ----------
$SpielerDatei = Join-Path $Daten "spieler.json"
$SessionDatei = Join-Path $Daten "sessions.csv"
$Spieler = @{}     # Id -> @{ Namen; Erst; Zuletzt; Minuten; Server }
if (Test-Path $SpielerDatei) {
    try { (Get-Content -LiteralPath $SpielerDatei -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object {
        $v = $_.Value; $Spieler[$_.Name] = @{ Namen = @($v.Namen); Erst = [datetime]$v.Erst; Zuletzt = [datetime]$v.Zuletzt; Minuten = [double]$v.Minuten; Server = $v.Server } } } catch { Write-Log "spieler.json nicht lesbar: $_" }
}
if (-not (Test-Path $SessionDatei)) { "Server;Name;Id;Beginn;Ende;Minuten" | Set-Content -LiteralPath $SessionDatei -Encoding UTF8 }
$Online   = @{}    # Server -> @{ Id -> @{ Name; Seit; Zuletzt } }
# Sessions, die beim letzten (harten) Beenden noch offen waren, abschliessen
$OnlineDatei = Join-Path $Daten "online.json"
if (Test-Path $OnlineDatei) {
    try { foreach ($o in @(Get-Content -LiteralPath $OnlineDatei -Raw | ConvertFrom-Json)) {
        if (-not $o.id) { continue }
        $min = [math]::Round(([datetime]$o.z - [datetime]$o.a).TotalMinutes)
        Add-Content -LiteralPath $SessionDatei -Value ("{0};{1};{2};{3:yyyy-MM-dd HH:mm};{4:yyyy-MM-dd HH:mm};{5}" -f $o.s, ($o.n -replace ';', ','), $o.id, [datetime]$o.a, [datetime]$o.z, $min) -Encoding UTF8 } } catch {}
    Remove-Item -LiteralPath $OnlineDatei -Force -ErrorAction SilentlyContinue
}
$Status   = @{}    # Server -> letzter Status
$CpuAlt   = @{}    # Pid -> @(Zeit, CPU-Zeit)

function Get-IniWert($datei, $schluessel) {
    if (-not (Test-Path -LiteralPath $datei)) { return $null }
    $m = Select-String -LiteralPath $datei -Pattern "^\s*$([regex]::Escape($schluessel))\s*=(.*)$" | Select-Object -First 1
    if ($m) { $m.Matches[0].Groups[1].Value.Trim() }
}

# ARK-Serverliste des Servermanagers (daten\eigene_server.json). Alle ARK-Server werden vom Servermanager selbst verwaltet.
$EigeneServerDatei = Join-Path $Daten "eigene_server.json"
function Get-ServerListe {
    $l = @(if (Test-Path -LiteralPath $EigeneServerDatei) { (Get-Content -LiteralPath $EigeneServerDatei -Raw | ConvertFrom-Json) | Where-Object { $_ } })
    $weg = Join-Path $Daten "entfernte_server.json"; if (Test-Path -LiteralPath $weg) { $wl = @(Get-Content -LiteralPath $weg -Raw | ConvertFrom-Json); $l = @($l | Where-Object { $wl -notcontains $_.Name }) }
    $l
}
function Get-ServerDefinitionen {
    $liste = @()
    $profile = Get-ServerListe
    foreach ($p in $profile) {
        if ($K.Auslassen -contains $p.Name) { continue }
        $gus = Join-Path $p.ServerPath "ShooterGame\Saved\Config\WindowsServer\GameUserSettings.ini"
        $sp  = $null; $spf = Join-Path (Get-ProfilOrdner $p.Name $p.ServerPath) "serverProfil.json"
        if (Test-Path -LiteralPath $spf) { try { $sp = Get-Content -LiteralPath $spf -Raw | ConvertFrom-Json } catch {} }
        $liste += [pscustomobject]@{
            Name = $p.Name; Pfad = $p.ServerPath
            Map = if ($sp) { $sp.MapFolder } else { "" }
            Sitzung = Get-IniWert $gus "SessionName"
            Port = Get-IniWert $gus "Port"
            RconPort = [int](Get-IniWert $gus "RCONPort")
            RconPw = Get-IniWert $gus "ServerAdminPassword"
            Max = if ($sp -and $sp.MaxPlayers) { [int]$sp.MaxPlayers } else { [int](Get-IniWert $gus "MaxPlayers") }
        }
    }
    $liste | Sort-Object Name
}

# ---------- Servermanager Stufe 1: Einstellungen aus den Manager-Profilen (nur lesen) ----------
$ProfilFelder = @("MapFolder","ServerPort","RCONPort","MaxPlayers","ServerPlatform","BattlEye","CustomCommand","OverrideIniPorts",
    "EnableCluster","ClutserId","ClutserPath","BackupPath","BackupInterval","BackupFilesToKeep","BackupPlayerProfileFilesToKeep","EnableBackup","PerformFullBackup",
    "AutoUpdate","SelectedUpdateInterval","WarnDelayMinutes","ScheduleMode","AdvancedShutdownTime","RestartAfterShutdown","PerformUpdate","DestroyWildDinoAfterShutdown",
    "AdvancedRestartWarnTimes","AutoStartServer","ZombieDetectionEnabled","ServerStartupTimeoutMinutes","RespawnDinos","servergamelog","ServerRCONOutputTribeLogs",
    "Culture","Culturelang","SelectedCpuPriority","EnableAffinity","CleanModsOnLaunch","ServerVersion")
# Startbefehl wie ihn der ASA Manager baut (mitgelesen bei einem echten Manager-Start)
# Custom Command kommt direkt nach SessionName. Map = MapFile ohne .ark (z. B. ClubARK: MapFolder BobsMissions, Map BobsMissions_WP).
# $planNeustart: beim geplanten Neustart mit DestroyWildDinoAfterShutdown haengt der Manager am Ende nochmal -ForceRespawnDinos an.
function Get-StartBefehl($sp, $exePfad, $sitzung, $modIds, [switch]$planNeustart, $passivIds = @()) {
    $map = if ([string]$sp.MapFile) { [IO.Path]::GetFileNameWithoutExtension([string]$sp.MapFile) } else { $sp.MapFolder }
    $t = @("`"$exePfad`"", ('\"{0}\"?SessionName=\"{1}\"' -f $map, $sitzung))
    if ([string]$sp.CustomCommand -and ([string]$sp.CustomCommand).Trim()) { $t += ([string]$sp.CustomCommand).Trim() }
    $t += @("-port=$($sp.ServerPort)", "-RCONEnabled", "-RCONPort=$($sp.RCONPort)")
    if ($modIds.Count) { $t += "-mods=" + ($modIds -join ",") }
    if (@($passivIds).Count) { $t += "-passivemods=" + (@($passivIds) -join ",") }
    if ($sp.ServerPlatform) { $t += "-ServerPlatform=$($sp.ServerPlatform)" }
    if ($sp.MaxPlayers) { $t += "-WinLiveMaxPlayers=$($sp.MaxPlayers)" }
    if ($sp.RespawnDinos) { $t += "-ForceRespawnDinos" }
    if ($sp.EnableCluster) {
        $t += "-clusterid=$($sp.ClutserId)"
        if ($sp.EnableClusterCustomPath -and $sp.ClutserPath) { $t += ('-ClusterDirOverride=\"{0}\"' -f $sp.ClutserPath) }
    }
    if ($sp.Culture -and $sp.Culturelang) { $t += "-culture=$($sp.Culturelang)" }
    if ($sp.servergamelog) { $t += "-servergamelog" }
    if ($sp.servergamelogincludetribelogs) { $t += "-servergamelogincludetribelogs" }
    if ($sp.ServerRCONOutputTribeLogs) { $t += "-ServerRCONOutputTribeLogs" }
    if ($planNeustart -and $sp.DestroyWildDinoAfterShutdown) { $t += "-ForceRespawnDinos" }
    $t -join " "
}
# Eigene Profilkopie fuer verwaltete Server (daten\profile\<Name>). Der Manager haelt seine Profile im Speicher
# und wuerde Aenderungen an seinen Dateien ueberschreiben - deshalb bearbeitet der Monitor nur seine Kopie.
$ProfilBasis = Join-Path $Daten "profile"
function Get-ProfilOrdner($name, $serverPfad) {
    $eigen = Join-Path $ProfilBasis $name
    if (Test-Path -LiteralPath (Join-Path $eigen "serverProfil.json")) { return $eigen }
    Join-Path $serverPfad "Profile"
}
function Copy-ProfilZumMonitor($name, $serverPfad, [switch]$neu) {
    $eigen = Join-Path $ProfilBasis $name
    if (Test-Path -LiteralPath (Join-Path $eigen "serverProfil.json")) {
        if (-not $neu) { return }
        # Beim Umzug zum Monitor den aktuellen Stand aus dem Manager uebernehmen; alte Kopie aufheben
        $alt = Join-Path $ProfilBasis ("_alt\{0}_{1:yyyy-MM-dd_HH-mm-ss}" -f $name, (Get-Date)); New-Item -ItemType Directory -Force -Path (Split-Path $alt) | Out-Null
        Move-Item -LiteralPath $eigen -Destination $alt
    }
    New-Item -ItemType Directory -Force -Path $eigen | Out-Null
    foreach ($f in "serverProfil.json", "modInfos.json") { $q0 = Join-Path $serverPfad "Profile\$f"; if (Test-Path -LiteralPath $q0) { Copy-Item -LiteralPath $q0 -Destination $eigen -Force } }
    Write-Log "Profilkopie fuer $name angelegt ($eigen)"
}
function Save-JsonDatei($pfad, $obj) { (ConvertTo-Json -InputObject $obj -Depth 8) | Set-Content -LiteralPath $pfad -Encoding UTF8 }
# Echte ARK-Version aus dem ShooterGame.log des letzten Starts (das Profil-Feld ServerVersion stammt noch vom ASA Manager)
function Get-ArkVersion($pfad) {
    $l = Join-Path $pfad "ShooterGame\Saved\Logs\ShooterGame.log"; if (-not (Test-Path -LiteralPath $l)) { return $null }
    try { $fs = New-Object IO.FileStream($l, "Open", "Read", "ReadWrite"); try { $sr = New-Object IO.StreamReader($fs); for ($i = 0; $i -lt 300 -and -not $sr.EndOfStream; $i++) { $z = $sr.ReadLine(); if ($z -match 'ARK Version: ([\d.]+)') { return $Matches[1] } } } finally { $fs.Dispose() } } catch {}
    $null
}
# Version je Server zwischenspeichern, solange das ShooterGame.log dasselbe ist (wird bei jedem Start neu angelegt)
$ArkVerCache = @{}
function Get-ArkVersionCache($pfad) {
    $l = Join-Path $pfad "ShooterGame\Saved\Logs\ShooterGame.log"; $k = [long]((Get-Date).Ticks / 600000000)   # hoechstens einmal pro Minute neu lesen
    $c = $ArkVerCache[$pfad]; if ($c -and $c.k -eq $k -and $c.v) { return $c.v }
    $v = Get-ArkVersion $pfad; $ArkVerCache[$pfad] = @{ k = $k; v = $v }; $v
}
function Get-ServerEinstellungen {
    $alleProz = @(Get-CimInstance Win32_Process -Filter "Name='ArkAscendedServer.exe'" -ErrorAction SilentlyContinue)
    foreach ($p in ((Get-ServerListe) | Sort-Object Name)) {
        $ordner = Get-ProfilOrdner $p.Name $p.ServerPath
        $sp = $null; try { $sp = Get-Content -LiteralPath (Join-Path $ordner "serverProfil.json") -Raw | ConvertFrom-Json } catch {}
        # alle einfachen Profilwerte (wie im Manager), ohne Discord-Zugangsdaten
        $werte = [ordered]@{}; if ($sp) { foreach ($pr in $sp.PSObject.Properties) { if ($pr.Name -notmatch '^discord|Discord' -and ($pr.Value -is [string] -or $pr.Value -is [ValueType] -or $null -eq $pr.Value)) { $werte[$pr.Name] = $pr.Value } } }
        # Status wie im Manager-Feld "Server Status"
        $exePfad0 = Join-Path $p.ServerPath "ShooterGame\Binaries\Win64\ArkAscendedServer.exe"
        $proz = $alleProz | Where-Object { $_.ExecutablePath -eq $exePfad0 } | Select-Object -First 1
        $bOrdner = if ($sp -and $sp.BackupPath) { [string]$sp.BackupPath } else { $null }
        $backups = @(); if ($bOrdner -and (Test-Path -LiteralPath $bOrdner)) { $backups = @(Get-ChildItem -LiteralPath $bOrdner -File -Filter *.zip -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending) }
        $absturz = $null; $c = Get-ChildItem -LiteralPath (Join-Path $p.ServerPath "ShooterGame\Saved\Crashes") -Directory -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($c) { $absturz = $c.LastWriteTime.ToString("s") }
        # Spielstaende je Map-Ordner (fuer die Dropdowns "Map-Ordner" / "Map-Datei"), ohne datierte Sicherungen
        $arkDateien = [ordered]@{}
        Get-ChildItem -LiteralPath (Join-Path $p.ServerPath "ShooterGame\Saved\SavedArks") -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike "_*" -and $_.Name -ne "Full_Serveur_Backup" } | ForEach-Object {
            $arkDateien[$_.Name] = @(Get-ChildItem -LiteralPath $_.FullName -Filter *.ark -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch "_\d{2}\.\d{2}\.\d{4}_" } | ForEach-Object { "$($_.Name)" }) }
        $st = $Status[$p.Name]
        $zustand = [ordered]@{
            pid = if ($proz) { $proz.ProcessId } else { $null }
            seit = if ($proz) { $proz.CreationDate.ToString("s") } else { $null }
            ramGB = if ($proz) { [math]::Round($proz.WorkingSetSize / 1GB, 1) } else { $null }
            spieler = if ($st) { $st.anzahl } else { $null }; online = [bool]($st -and $st.online)
            manager = $ManagerStatus[$p.Name]
            backupAnzahl = $backups.Count; backupGB = [math]::Round((($backups | Measure-Object Length -Sum).Sum) / 1GB, 1)
            letztesBackup = if ($backups.Count) { $backups[0].LastWriteTime.ToString("s") } else { $null }
            letzterAbsturz = $absturz
        }
        # Klammern noetig: ConvertFrom-Json gibt in PS 5.1 das ganze Array als EIN Objekt in die Pipeline
        $mods = @(); try { $mods = @((Get-Content -LiteralPath (Join-Path $ordner "modInfos.json") -Raw | ConvertFrom-Json) | ForEach-Object {
            [ordered]@{ id = [string]$_.ProjectId; name = [string]$_.ModName; aktiv = [bool]$_.IsSelected; passiv = [bool]$_.IsPassiveMod; dev = [bool]$_.IsDevMod; stand = [string]$_.LastUpdated; autor = [string]$_.AuthorName; url = [string]$_.DownloadUrl } }) } catch {}
        $gus = Join-Path $p.ServerPath "ShooterGame\Saved\Config\WindowsServer\GameUserSettings.ini"
        $build = $null; $acf = Join-Path $p.ServerPath "steamapps\appmanifest_2430930.acf"
        if (Test-Path -LiteralPath $acf) { $m = Select-String -LiteralPath $acf -Pattern '"buildid"\s+"(\d+)"' | Select-Object -First 1; if ($m) { $build = $m.Matches[0].Groups[1].Value } }
        $exePfad = Join-Path $p.ServerPath "ShooterGame\Binaries\Win64\ArkAscendedServer.exe"
        $laeuft = if ($proz) { $proz.CommandLine } else { $null }
        $befehl = if ($sp) { Get-StartBefehl $sp $exePfad (Get-IniWert $gus "SessionName") @($mods | Where-Object { $_.aktiv -and -not $_.passiv } | ForEach-Object { $_.id }) -passivIds @($mods | Where-Object { $_.aktiv -and $_.passiv } | ForEach-Object { $_.id }) } else { $null }
        [ordered]@{
            befehl = $befehl; laufBefehl = $laeuft; gleich = [bool]($laeuft -and $befehl -and (($laeuft.Trim() -eq $befehl.Trim()) -or ($laeuft.Trim() -eq ($befehl.Trim() + " -ForceRespawnDinos"))))
            name = $p.Name; pfad = $p.ServerPath; sitzung = Get-IniWert $gus "SessionName"
            exe = Test-Path -LiteralPath (Join-Path $p.ServerPath "ShooterGame\Binaries\Win64\ArkAscendedServer.exe")
            build = $build; profil = [bool]$sp; werte = $werte; mods = $mods; zustand = $zustand; arkDateien = $arkDateien; umzug = (Get-UmzugStatus "ark:$($p.Name)"); arkVersion = (Get-ArkVersion $p.ServerPath)
        }
    }
}

# ---------- Servermanager Stufe 2: Server selbst starten/stoppen (nur fuer "verwaltete" Server) ----------
# Ein verwalteter Server wird NUR vom Monitor gesteuert. Im ASA Manager muessen dafuer Auto-Update, Neustartplan und Autostart aus sein.
$VerwaltungsDatei = Join-Path $Daten "verwaltung.json"
$Verwaltet = @{}   # Name -> @{ soll = "an"|"aus"; phase; stoppZeit; letzteWarnung; startZeit; neustarts = List[datetime]; meldung }
if (Test-Path -LiteralPath $VerwaltungsDatei) { try { (Get-Content -LiteralPath $VerwaltungsDatei -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object {
    $Verwaltet[$_.Name] = @{ soll = [string]$_.Value.soll; kerne = [string]$_.Value.kerne; haenger = [int]$_.Value.haenger; phase = ""; neustarts = (New-Object System.Collections.Generic.List[datetime]); meldung = "" } } } catch {} }
function Save-Verwaltung {
    $aus = [ordered]@{}; foreach ($n in ($Verwaltet.Keys | Sort-Object)) { $aus[$n] = @{ soll = $Verwaltet[$n].soll; kerne = [string]$Verwaltet[$n].kerne; haenger = [int]$Verwaltet[$n].haenger } }
    (ConvertTo-Json -InputObject $aus -Compress) | Set-Content -LiteralPath $VerwaltungsDatei -Encoding UTF8
}
# ---------- ARK-Server importieren (aus anderen Managern oder bestehenden Ordnern) ----------
# Quellen: Serverlisten des ASA Dedicated Managers (profils.json) und beliebige Ordner mit einer ARK-Server-Installation.
function Get-ArkImportInfo($name, $pfad, $quelle) {
    $exe = Join-Path $pfad "ShooterGame\Binaries\Win64\ArkAscendedServer.exe"
    if (-not (Test-Path -LiteralPath $exe)) { return $null }
    $gus = Join-Path $pfad "ShooterGame\Saved\Config\WindowsServer\GameUserSettings.ini"
    $spf = Join-Path $pfad "Profile\serverProfil.json"; $sp = $null
    if (Test-Path -LiteralPath $spf) { try { $sp = Get-Content -LiteralPath $spf -Raw | ConvertFrom-Json } catch {} }
    $map = if ($sp -and $sp.MapFolder) { [string]$sp.MapFolder } else {
        $o = Get-ChildItem -LiteralPath (Join-Path $pfad "ShooterGame\Saved\SavedArks") -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike "_*" -and (Get-ChildItem -LiteralPath $_.FullName -Filter *.ark -File -ErrorAction SilentlyContinue) } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($o) { $o.Name } else { "" } }
    $port = if ($sp -and $sp.ServerPort) { [string]$sp.ServerPort } else { [string](Get-IniWert $gus "Port") }
    $rcon = if ($sp -and $sp.RCONPort) { [string]$sp.RCONPort } else { [string](Get-IniWert $gus "RCONPort") }
    [ordered]@{ name = ([string]$name -replace '[^A-Za-z0-9 _\-]', '').Trim(); pfad = $pfad; map = $map; port = $port; rcon = $rcon; sitzung = [string](Get-IniWert $gus "SessionName")
        profil = [bool]$sp; quelle = $quelle; laeuft = [bool](Get-ServerProzess $exe) }
}
function Find-ArkImport($pfad) {
    $gefunden = @()
    $listen = @()
    if ($pfad) {
        if ($pfad -like "*.json") { $listen += $pfad }
        elseif (Test-Path -LiteralPath $pfad -PathType Container) {
            if (Test-Path -LiteralPath (Join-Path $pfad "ShooterGame\Binaries\Win64\ArkAscendedServer.exe")) { $gefunden += Get-ArkImportInfo (Split-Path $pfad -Leaf) $pfad "Ordner" }
            else { foreach ($u in Get-ChildItem -LiteralPath $pfad -Directory -ErrorAction SilentlyContinue) { $x = Get-ArkImportInfo $u.Name $u.FullName "Ordner"; if ($x) { $gefunden += $x } } }
        } else { throw "Pfad nicht gefunden: $pfad" }
    } else {
        $listen += @(Get-ChildItem "C:\Users\*\AppData\Roaming\ASADedicatedManager\profils.json" -ErrorAction SilentlyContinue | ForEach-Object FullName)
        $listen += @(Get-ChildItem "$env:WINDIR\System32\config\systemprofile\AppData\Roaming\ASADedicatedManager\profils.json" -ErrorAction SilentlyContinue | ForEach-Object FullName)
    }
    foreach ($l in ($listen | Select-Object -Unique)) {
        try { foreach ($e in @((Get-Content -LiteralPath $l -Raw | ConvertFrom-Json) | Where-Object { $_ -and $_.ServerPath })) { $x = Get-ArkImportInfo $e.Name $e.ServerPath "ASA Dedicated Manager"; if ($x) { $gefunden += $x } } } catch {}
    }
    $vorhanden = @(Get-ServerListe | ForEach-Object { $_.ServerPath.TrimEnd("\").ToLower() }); $namen = @(Get-ServerListe | ForEach-Object Name)
    $gesehen = @{}
    foreach ($g in $gefunden) { $k0 = $g.pfad.TrimEnd("\").ToLower(); if ($gesehen[$k0]) { continue }; $gesehen[$k0] = $true
        $g.vorhanden = $vorhanden -contains $k0; $g.nameBelegt = $namen -contains $g.name; [pscustomobject]$g }
}
function Import-ArkServer($name, $pfad, $wer) {
    $name = ([string]$name).Trim(); $pfad = ([string]$pfad).TrimEnd("\")
    if ($name -notmatch '^[A-Za-z0-9 _\-]{2,30}$') { throw "${name}: Name 2 bis 30 Zeichen, Buchstaben, Zahlen, Leerzeichen, _ und -" }
    $info = Get-ArkImportInfo $name $pfad "Import"; if (-not $info) { throw "${name}: in $pfad liegt kein ARK-Server (ShooterGame\Binaries\Win64\ArkAscendedServer.exe fehlt)" }
    $liste = @(Get-ServerListe)
    if (@($liste | ForEach-Object Name) -contains $name) { throw "${name}: einen Server mit diesem Namen gibt es schon" }
    if (@($liste | ForEach-Object { $_.ServerPath.TrimEnd("\").ToLower() }) -contains $pfad.ToLower()) { throw "${name}: dieser Ordner ist schon eingetragen" }
    $ziel = Join-Path $ProfilBasis $name
    if (Test-Path -LiteralPath $ziel) { $alt = Join-Path $ProfilBasis ("_alt\{0}_{1:yyyy-MM-dd_HH-mm-ss}" -f $name, (Get-Date)); New-Item -ItemType Directory -Force -Path (Split-Path $alt) | Out-Null; Move-Item -LiteralPath $ziel -Destination $alt }
    New-Item -ItemType Directory -Force -Path $ziel | Out-Null
    if ($info.profil) {
        foreach ($f in "serverProfil.json", "modInfos.json") { $q0 = Join-Path $pfad "Profile\$f"; if (Test-Path -LiteralPath $q0) { Copy-Item -LiteralPath $q0 -Destination $ziel -Force } }
    } else {
        # kein Profil vorhanden: Standardvorlage, Map und Ports aus dem Serverordner
        $sp = Get-Content -LiteralPath (Join-Path $Basis "vorlagen\ark\serverProfil.json") -Raw | ConvertFrom-Json
        if ($info.map) { $sp.MapFolder = $info.map; $ark = Get-ChildItem -LiteralPath (Join-Path $pfad "ShooterGame\Saved\SavedArks\$($info.map)") -Filter *.ark -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch "_\d{2}\.\d{2}\.\d{4}_" } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
            $sp.MapFile = if ($ark) { $ark.Name } elseif ($info.map -like "*_WP") { "$($info.map).ark" } else { "$($info.map)_WP.ark" } }
        if ($info.port) { $sp.ServerPort = $info.port }; if ($info.rcon) { $sp.RCONPort = $info.rcon }
        $sp.BackupPath = Join-Path (Join-Path $BackupBasis "ARK") $name; $sp.ServerVersion = ""; $sp.AutoStartServer = $false
        (ConvertTo-Json -InputObject $sp -Depth 8) | Set-Content -LiteralPath (Join-Path $ziel "serverProfil.json") -Encoding UTF8
        "[]" | Set-Content -LiteralPath (Join-Path $ziel "modInfos.json") -Encoding UTF8
    }
    $eigene = @(if (Test-Path -LiteralPath $EigeneServerDatei) { (Get-Content -LiteralPath $EigeneServerDatei -Raw | ConvertFrom-Json) | Where-Object { $_ } })
    $eigene += [pscustomobject]@{ Name = $name; ServerPath = $pfad; IsSelected = $false }
    (ConvertTo-Json -InputObject @($eigene) -Depth 3) | Set-Content -LiteralPath $EigeneServerDatei -Encoding UTF8
    $weg = Join-Path $Daten "entfernte_server.json"
    if (Test-Path -LiteralPath $weg) { $wl = @(Get-Content -LiteralPath $weg -Raw | ConvertFrom-Json | Where-Object { $_ -ne $name }); (ConvertTo-Json -InputObject @($wl)) | Set-Content -LiteralPath $weg -Encoding UTF8 }
    $Verwaltet[$name] = @{ soll = $(if ($info.laeuft) { "an" } else { "aus" }); phase = ""; neustarts = (New-Object System.Collections.Generic.List[datetime]); meldung = "" }; Save-Verwaltung
    if ($K.Auslassen -contains $name) { $K.Auslassen = @($K.Auslassen | Where-Object { $_ -ne $name }); Save-Konfig }
    Write-Log "Server importiert: $name aus $pfad (Map $($info.map), Port $($info.port), von $wer)"
    "${name}: importiert" + $(if ($info.profil) { " (mit Einstellungen und Mods)" } else { " (Standardeinstellungen, Map $($info.map))" })
}
# Einmalige Uebernahme vom alten ASA Dedicated Manager: dessen Serverliste (profils.json) wandert in die eigene Liste,
# die Profile werden kopiert, alle ARK-Server sind danach vom Servermanager verwaltet. Danach wird nichts mehr vom ASA Manager gelesen.
function Move-AsaManagerServer {
    $eigene = @(if (Test-Path -LiteralPath $EigeneServerDatei) { (Get-Content -LiteralPath $EigeneServerDatei -Raw | ConvertFrom-Json) | Where-Object { $_ } })
    $quelle = [string]$K.ProfileListe
    if ($quelle -and (Test-Path -LiteralPath $quelle)) {
        $weg = Join-Path $Daten "entfernte_server.json"; $wl = @(if (Test-Path -LiteralPath $weg) { Get-Content -LiteralPath $weg -Raw | ConvertFrom-Json })
        $neu = 0
        foreach ($e in @((Get-Content -LiteralPath $quelle -Raw | ConvertFrom-Json) | Where-Object { $_ })) {
            if ($wl -contains $e.Name -or $K.Auslassen -contains $e.Name -or @($eigene | Where-Object { $_.Name -eq $e.Name }).Count) { continue }
            $eigene += [pscustomobject]@{ Name = $e.Name; ServerPath = $e.ServerPath; IsSelected = $false }; $neu++
        }
        if ($neu) { (ConvertTo-Json -InputObject @($eigene) -Depth 3) | Set-Content -LiteralPath $EigeneServerDatei -Encoding UTF8 }
        Write-Log "ASA Manager: $neu Server in die eigene Serverliste uebernommen, profils.json wird nicht mehr gelesen"
    }
    $geaendert = $false
    foreach ($e in $eigene) {
        Copy-ProfilZumMonitor $e.Name $e.ServerPath
        if (-not $Verwaltet.ContainsKey($e.Name)) {
            $Verwaltet[$e.Name] = @{ soll = "aus"; phase = ""; neustarts = (New-Object System.Collections.Generic.List[datetime]); meldung = "" }; $geaendert = $true
        }
    }
    if ($geaendert) { Save-Verwaltung }
    if ($K.PSObject.Properties["ProfileListe"]) {
        $K.PSObject.Properties.Remove("ProfileListe")
        [IO.File]::WriteAllText($KonfigDatei, (ConvertTo-Json -InputObject $K -Depth 6), (New-Object Text.UTF8Encoding $false))
    }
}
try { Move-AsaManagerServer } catch { Write-Log "Uebernahme vom ASA Manager fehlgeschlagen: $($_.Exception.Message)" }
function Get-ServerInfo($name) {
    $p = (Get-ServerListe) | Where-Object { $_.Name -eq $name } | Select-Object -First 1
    if (-not $p) { return $null }
    $pord = Get-ProfilOrdner $name $p.ServerPath; $sp = Get-Content -LiteralPath (Join-Path $pord "serverProfil.json") -Raw | ConvertFrom-Json
    $gus = Join-Path $p.ServerPath "ShooterGame\Saved\Config\WindowsServer\GameUserSettings.ini"
    $mods = @(); $passiv = @(); try { $alleM = @((Get-Content -LiteralPath (Join-Path $pord "modInfos.json") -Raw | ConvertFrom-Json) | Where-Object { $_.IsSelected })
        $mods = @($alleM | Where-Object { -not $_.IsPassiveMod } | ForEach-Object { [string]$_.ProjectId }); $passiv = @($alleM | Where-Object { $_.IsPassiveMod } | ForEach-Object { [string]$_.ProjectId }) } catch {}
    $exe = Join-Path $p.ServerPath "ShooterGame\Binaries\Win64\ArkAscendedServer.exe"
    [pscustomobject]@{ Name = $name; Pfad = $p.ServerPath; Exe = $exe; Profil = $sp
        RconPort = [int]$sp.RCONPort; RconPw = Get-IniWert $gus "ServerAdminPassword"
        Befehl = Get-StartBefehl $sp $exe (Get-IniWert $gus "SessionName") $mods -planNeustart:([bool]($Verwaltet.ContainsKey($name) -and $Verwaltet[$name].planNeustart)) -passivIds $passiv }
}
# CPU-Zuweisung: Text wie "0-7,16-23" (Threads ab 0) -> Bitmaske. Leer = alle Kerne.
function ConvertTo-KernMaske([string]$text) {
    if (-not $text.Trim()) { return $null }
    [long]$m = 0; $max = [Environment]::ProcessorCount
    foreach ($teil in ($text -split ',')) { $teil = $teil.Trim(); if (-not $teil) { continue }
        if ($teil -notmatch '^(\d+)(?:-(\d+))?$') { throw "CPU-Kerne: '$teil' verstehe ich nicht (Beispiel: 0-7,16-23)" }
        $a = [int]$Matches[1]; $b = if ($Matches[2]) { [int]$Matches[2] } else { $a }
        if ($a -gt $b -or $b -ge $max) { throw "CPU-Kerne: '$teil' liegt ausserhalb 0-$($max - 1)" }
        for ($k = $a; $k -le $b; $k++) { $m = $m -bor ([long]1 -shl $k) } }
    $m
}
function Set-ServerKerne($name, $prozessId) {
    $text = [string]$Verwaltet[$name].kerne; $maske = ConvertTo-KernMaske $text
    $pr = Get-Process -Id $prozessId -ErrorAction Stop
    $pr.ProcessorAffinity = if ($maske) { [IntPtr]$maske } else { [IntPtr](([long]1 -shl [Environment]::ProcessorCount) - 1) }
    Write-Log "CPU-Zuweisung: $name -> $(if ($text) { $text } else { 'alle Kerne' })"
}
function Get-ServerProzess($exe) { Get-CimInstance Win32_Process -Filter "Name='ArkAscendedServer.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.ExecutablePath -eq $exe } | Select-Object -First 1 }
function Start-EigenerServer($name, $grund) {
    $i = Get-ServerInfo $name; if (-not $i) { throw "Server $name unbekannt" }
    if ($UmzugJobs["ark:$name"]) { throw "Der Server wird gerade umgezogen" }
    if (-not (Test-Path -LiteralPath $i.Exe)) { throw "ArkAscendedServer.exe fehlt (Update kaputt?)" }
    if (Get-ServerProzess $i.Exe) { return "laeuft schon" }
    # Ueber WMI starten: der Server haengt dann nicht am Monitor-Prozess und laeuft weiter, wenn der Monitor neu startet.
    $r = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $i.Befehl; CurrentDirectory = (Split-Path $i.Exe) }
    if ($r.ReturnValue -ne 0) { throw "Start fehlgeschlagen (Win32 Code $($r.ReturnValue))" }
    $v = $Verwaltet[$name]; $v.soll = "an"; $v.phase = "startet"; $v.startZeit = Get-Date; $v.meldung = ""; $v.planNeustart = $false; Save-Verwaltung
    Write-Log "Eigenstart: $name ($grund), PID $($r.ProcessId)"
    if ($v.kerne) { try { Set-ServerKerne $name $r.ProcessId } catch { Write-Log "CPU-Zuweisung $name fehlgeschlagen: $($_.Exception.Message)" } }
    "gestartet"
}
function Request-EigenerStopp($name, $minuten, $grund) {
    $v = $Verwaltet[$name]; $v.soll = "aus"; Save-Verwaltung
    $i = Get-ServerInfo $name
    if (-not (Get-ServerProzess $i.Exe)) { $v.phase = ""; return "war schon aus" }
    $v.phase = "stoppt"; $v.stoppZeit = (Get-Date).AddMinutes([double]$minuten); $v.letzteWarnung = $null; $v.grund = $grund
    Write-Log "Eigenstopp: $name in $minuten min ($grund)"
    if ($minuten -gt 0) { "Stopp in $minuten Minuten, Spieler werden gewarnt" } else { "wird gespeichert und beendet" }
}
# ---------- Stufe 4: Updates ueber SteamCMD (nur verwaltete Server) ----------
$SteamCmdPruef = $SteamCmdPfad      # zentrale SteamCMD-Kopie (Versionsabfrage und Updates)
# SteamCMD wird bei der Installation nicht mehr automatisch geladen, sondern erst, wenn jemand den ersten Steam-Server anlegt oder aktualisiert.
function Confirm-SteamCmd {
    if (Test-Path -LiteralPath $SteamCmdPruef) { return }
    $ordner = Split-Path $SteamCmdPruef; New-Item -ItemType Directory -Force -Path $ordner | Out-Null
    $zip = Join-Path $ordner "steamcmd.zip"
    Write-Log "SteamCMD fehlt, wird jetzt einmalig heruntergeladen nach $ordner"
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest "https://steamcdn-a.akamaihd.net/client/installer/steamcmd.zip" -OutFile $zip -UseBasicParsing -TimeoutSec 120
    Expand-Archive -LiteralPath $zip -DestinationPath $ordner -Force; Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
    if (-not (Test-Path -LiteralPath $SteamCmdPruef)) { throw "SteamCMD konnte nicht heruntergeladen werden" }
}

# ---------- Update des Servermanagers selbst ----------
# Prueft hoechstens alle 6 Stunden die neueste Version auf GitHub. Installiert wird nur auf Knopfdruck eines Admins:
# update.ps1 laeuft als eigener Prozess (ueber WMI, gehoert nicht zur geplanten Aufgabe), laedt das Setup, prueft die
# SHA-256 und installiert still. Das Setup haelt den Manager an, ersetzt die Dateien (config.json und daten\ bleiben)
# und startet ihn neu. Spielserver laufen dabei weiter, weil sie ebenfalls ueber WMI gestartet werden.
$UpdateRepo = "lucal2211/Nightwish-Servermanager"
$UpdateOrdner = Join-Path $Daten "update"
$script:UpdateInfo = $null; $script:UpdateZeit = [datetime]::MinValue; $script:UpdateAsset = $null
function Get-ManagerVersion {
    $d = Join-Path $Basis "version.txt"
    if (Test-Path -LiteralPath $d) { $v = ([IO.File]::ReadAllText($d)).Trim(); if ($v -match '^\d+(\.\d+){1,3}$') { return $v } }
    return "0.0.0"
}
function Get-ManagerEdition { if (Get-Command Invoke-LizenzApi -ErrorAction SilentlyContinue) { "pro" } else { "free" } }
function Get-ManagerUpdate([switch]$Neu) {
    if (-not $Neu -and $script:UpdateInfo -and ((Get-Date) - $script:UpdateZeit).TotalHours -lt 6) { return $script:UpdateInfo }
    $akt = Get-ManagerVersion; $ed = Get-ManagerEdition
    $info = [ordered]@{ aktuell = $akt; edition = $ed; neueste = $null; verfuegbar = $false; installierbar = $false; seite = "https://github.com/$UpdateRepo/releases"; notizen = ""; datum = $null; fehler = $null; geprueft = (Get-Date).ToString("s") }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $r = Invoke-RestMethod "https://api.github.com/repos/$UpdateRepo/releases/latest" -Headers @{ "User-Agent" = "Nightwish-Servermanager"; "Accept" = "application/vnd.github+json" } -TimeoutSec 10 -UseBasicParsing
        $tag = ([string]$r.tag_name).TrimStart("v", "V")
        $info.neueste = $tag; $info.seite = [string]$r.html_url; $info.datum = [string]$r.published_at
        $info.notizen = $(if ($r.body) { $t = [string]$r.body; if ($t.Length -gt 4000) { $t.Substring(0, 4000) + " …" } else { $t } } else { "" })
        $neuer = $false; try { $neuer = [version]$tag -gt [version]$akt } catch {}
        $info.verfuegbar = $neuer
        $muster = $(if ($ed -eq "pro") { '^NightwishServermanagerPro-Setup-[\d.]+\.exe$' } else { '^NightwishServermanager-Setup-[\d.]+\.exe$' })
        $a = @(foreach ($x in $r.assets) { $x }) | Where-Object { [string]$_.name -match $muster } | Select-Object -First 1
        if ($a -and ([string]$a.browser_download_url) -like "https://github.com/$UpdateRepo/releases/download/*") {
            $script:UpdateAsset = @{ url = [string]$a.browser_download_url; sha256 = $(if ([string]$a.digest -match '^sha256:([0-9a-fA-F]{64})$') { $Matches[1] } else { "" }); name = [string]$a.name }
            $info.installierbar = $neuer
        } else { $script:UpdateAsset = $null }
    } catch { $info.fehler = $_.Exception.Message }
    $script:UpdateInfo = $info; $script:UpdateZeit = Get-Date
    return $info
}
function Get-ManagerUpdateStatus {
    $d = Join-Path $UpdateOrdner "status.json"
    if (Test-Path -LiteralPath $d) { try { return (Get-Content -LiteralPath $d -Raw -Encoding UTF8 | ConvertFrom-Json) } catch {} }
    return $null
}
function Start-ManagerUpdate([string]$wer) {
    $info = Get-ManagerUpdate -Neu
    if ($info.fehler) { throw "GitHub ist gerade nicht erreichbar: $($info.fehler)" }
    if (-not $info.verfuegbar) { throw "Du hast schon die neueste Version ($($info.aktuell))." }
    if (-not $info.installierbar -or -not $script:UpdateAsset) {
        if ($info.edition -eq "pro") { throw "Das Pro-Setup gibt es nicht auf GitHub. Lade das Pro-Setup $($info.neueste) über deinen Kauf-Link und starte es, deine Daten bleiben erhalten." }
        throw "Zu Version $($info.neueste) gibt es noch kein Setup zum Herunterladen." }
    $st = Get-ManagerUpdateStatus
    if ($st -and ([string]$st.phase) -in "laden", "installieren" -and $st.zeit -and ((Get-Date) - [datetime]$st.zeit).TotalMinutes -lt 15) { throw "Das Update läuft bereits." }
    New-Item -ItemType Directory -Force -Path $UpdateOrdner | Out-Null
    $skript = Join-Path $Basis "update.ps1"
    if (-not (Test-Path -LiteralPath $skript)) { throw "update.ps1 fehlt im Monitor-Ordner" }
    $a = $script:UpdateAsset
    $cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$skript`" -Url `"$($a.url)`" -Sha256 `"$($a.sha256)`" -Ordner `"$UpdateOrdner`" -Version `"$($info.neueste)`" -Von `"$($wer -replace '[^\w.\-]', '')`""
    $r = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $cmd; CurrentDirectory = $UpdateOrdner }
    if ($r.ReturnValue -ne 0) { throw "Update-Prozess konnte nicht gestartet werden (Code $($r.ReturnValue))" }
    Write-Log "Servermanager-Update auf $($info.neueste) gestartet von $wer"
    return "Update auf $($info.neueste) gestartet. Der Servermanager startet in ein bis zwei Minuten neu, deine Spielserver laufen weiter."
}
$SteamInfo = @{ build = $null; zeit = $null; proz = $null; datei = (Join-Path $Daten "steam_info.txt"); naechste = (Get-Date).AddMinutes(2) }
# letzten bekannten Steam-Build gleich beim Start uebernehmen, damit die Anzeige "aktuell/Update" sofort stimmt
try { $m0 = [regex]::Match([string](Get-Content -LiteralPath $SteamInfo.datei -Raw -ErrorAction Stop), '"branches"\s*\{\s*"public"\s*\{\s*"buildid"\s*"(\d+)"'); if ($m0.Success) { $SteamInfo.build = $m0.Groups[1].Value; $SteamInfo.zeit = (Get-Item -LiteralPath $SteamInfo.datei).LastWriteTime } } catch {}
$UpdateSchlange = New-Object System.Collections.ArrayList
$UpdateLauf = $null   # @{ name; proz; datei; start; altBuild }
function Get-Build($pfad) {
    $acf = Join-Path $pfad "steamapps\appmanifest_2430930.acf"
    if (Test-Path -LiteralPath $acf) { $m = Select-String -LiteralPath $acf -Pattern '"buildid"\s+"(\d+)"' | Select-Object -First 1; if ($m) { return $m.Matches[0].Groups[1].Value } }
    $null
}
function Start-VersionsPruefung {
    if (($SteamInfo.proz -and -not $SteamInfo.proz.HasExited) -or $script:UpdateLauf) { return }   # nie zwei SteamCMD gleichzeitig
    if (-not (Test-Path -LiteralPath $SteamCmdPruef)) { Write-Log "Update-Pruefung: $SteamCmdPruef fehlt"; return }
    $SteamInfo.proz = Start-Process $SteamCmdPruef -ArgumentList '+login anonymous +app_info_update 1 +app_info_print 2430930 +quit' -RedirectStandardOutput $SteamInfo.datei -PassThru -WindowStyle Hidden
}
function Request-EigenesUpdate($name, $minuten, $grund, [switch]$pruefen) {
    $v = $Verwaltet[$name]; $i = Get-ServerInfo $name
    if ($v.phase -eq "update" -or $UpdateSchlange -contains $name -or $v.updateWartet) { return "Update läuft bereits" }
    if ($UmzugJobs["ark:$name"]) { return "Der Server wird gerade umgezogen, Update später" }
    $laeuft = [bool](Get-ServerProzess $i.Exe)
    $v.updateWartet = $true; $v.nachUpdateStart = ($laeuft -or $v.soll -eq "an"); $v.validieren = [bool]$pruefen
    Write-Log "Update: $name angefordert ($grund)"
    if ($laeuft) { [void](Request-EigenerStopp $name $minuten "Update"); return "Update: Spieler werden $minuten min vorher gewarnt, dann Stopp, Update und Neustart" }
    "Update startet gleich"
}
function Invoke-Updates {
    if (-not (Test-Modul "ark")) { return }
    # 1) Versionsabfrage auswerten
    if ($SteamInfo.proz -and $SteamInfo.proz.HasExited) {
        $SteamInfo.proz = $null
        $txt = Get-Content -LiteralPath $SteamInfo.datei -Raw -ErrorAction SilentlyContinue
        $m = [regex]::Match([string]$txt, '"branches"\s*\{\s*"public"\s*\{\s*"buildid"\s*"(\d+)"')
        if ($m.Success) {
            $neu = $m.Groups[1].Value
            if ($SteamInfo.build -ne $neu) { Write-Log "Update-Pruefung: aktuelle ARK-Version bei Steam = Build $neu" }
            $SteamInfo.build = $neu; $SteamInfo.zeit = Get-Date
            # Automatische Updates fuer verwaltete Server mit AutoUpdate
            foreach ($n in @($Verwaltet.Keys)) {
                $v = $Verwaltet[$n]; $i = Get-ServerInfo $n; if (-not $i -or -not $i.Profil.AutoUpdate) { continue }
                $b = Get-Build $i.Pfad
                if ($b -and [long]$b -lt [long]$neu -and -not $v.updateWartet -and $v.phase -ne "update" -and $UpdateSchlange -notcontains $n) {
                    $warn = if ([int]$i.Profil.WarnDelayMinutes -gt 0) { [int]$i.Profil.WarnDelayMinutes } else { 10 }
                    Write-Log "Auto-Update: $n hat Build $b, Steam hat $neu"
                    [void](Request-EigenesUpdate $n $warn "Auto-Update")
                }
            }
        } else { Write-Log "Update-Pruefung: keine Build-Nummer in der SteamCMD-Ausgabe gefunden" }
    }
    # 2) Regelmaessig pruefen: kuerzestes Intervall aller verwalteten Server mit AutoUpdate (Standard 60 min)
    if ((Get-Date) -ge $SteamInfo.naechste) {
        $iv = @($Verwaltet.Keys | ForEach-Object { $i = Get-ServerInfo $_; if ($i -and $i.Profil.AutoUpdate) { [int]$i.Profil.SelectedUpdateInterval } } | Where-Object { $_ -gt 0 })
        $min = if ($iv.Count) { ($iv | Measure-Object -Minimum).Minimum } else { 60 }
        $SteamInfo.naechste = (Get-Date).AddMinutes([math]::Max(5, $min))
        if ($Verwaltet.Count) { Start-VersionsPruefung }
    }
    # 3) Gestoppte Server in die Warteschlange
    foreach ($n in @($Verwaltet.Keys)) {
        $v = $Verwaltet[$n]
        if ($v.updateWartet -and -not $v.phase) {
            $i = Get-ServerInfo $n
            if (-not (Get-ServerProzess $i.Exe)) { $v.updateWartet = $false; $v.phase = "update"; [void]$UpdateSchlange.Add($n); Write-Log "Update: $n wartet auf SteamCMD" }
        }
    }
    # 4) Laufendes Update auswerten / naechstes starten (immer nur eins gleichzeitig)
    if ($script:UpdateLauf) {
        $u = $script:UpdateLauf
        if ($u.proz.HasExited) {
            $v = $Verwaltet[$u.name]; $i = Get-ServerInfo $u.name
            $txt = [string](Get-Content -LiteralPath $u.datei -Raw -ErrorAction SilentlyContinue)
            $nachher = Get-Build $i.Pfad; $ok = $txt -match "Success! App '2430930' (fully installed|already up to date)" -and (Test-Path -LiteralPath $i.Exe)
            $dauer = [int]((Get-Date) - $u.start).TotalMinutes
            if ($ok) { Write-Log "Update: $($u.name) fertig nach $dauer min (Build $($u.altBuild) -> $nachher)"; $v.meldung = "" }
            else { $zl = @($txt -split "`n" | Where-Object { $_.Trim() }); $z = ($zl | Where-Object { $_ -match "ERROR|Error!|Failed|failed" } | Select-Object -Last 1); if (-not $z) { $z = ($zl | Where-Object { $_ -match "2430930" } | Select-Object -Last 1) }; if (-not $z) { $z = $zl | Select-Object -Last 1 }; Write-Log "Update: $($u.name) FEHLGESCHLAGEN nach $dauer min: $z"; $v.meldung = "Update fehlgeschlagen: $z" }
            # SteamCMD aktualisiert sich beim ersten Lauf oft nur selbst und beendet sich dann ohne ARK anzufassen -> einmal automatisch wiederholen
            if (-not $ok -and $txt -notmatch "2430930" -and -not $v.updateWiederholt) {
                $v.updateWiederholt = $true; $v.meldung = ""; [void]$UpdateSchlange.Add($u.name); Write-Log "Update: $($u.name) - SteamCMD hat sich nur selbst aktualisiert, starte erneut"
                $script:UpdateLauf = $null; return
            }
            $v.updateWiederholt = $false
            $v.phase = ""
            if ($v.nachUpdateStart) { $v.nachUpdateStart = $false; if (Test-Path -LiteralPath $i.Exe) { try { [void](Start-EigenerServer $u.name "nach Update") } catch { Write-Log "Start nach Update $($u.name) fehlgeschlagen: $($_.Exception.Message)" } } }
            $script:UpdateLauf = $null
        } elseif (((Get-Date) - $u.start).TotalMinutes -gt 90) { Stop-Process -Id $u.proz.Id -Force -ErrorAction SilentlyContinue; Write-Log "Update: $($u.name) nach 90 min abgebrochen" }
    }
    # Nach einem Neustart des Monitors: noch laufendes SteamCMD eines verwalteten Servers wieder uebernehmen
    if (-not $script:UpdateLauf) {
        foreach ($n0 in @($Verwaltet.Keys)) { $i0 = Get-ServerInfo $n0; if (-not $i0) { continue }
            $sp0 = $null; $skr0 = Join-Path $Daten "update_$($n0 -replace '[^A-Za-z0-9]', '_')_skript.txt"; if (Test-Path -LiteralPath $skr0) { $sp0 = Get-CimInstance Win32_Process -Filter "Name='steamcmd.exe'" | Where-Object { $_.CommandLine -like "*$skr0*" } | ForEach-Object { Get-Process -Id $_.ProcessId -ErrorAction SilentlyContinue } | Select-Object -First 1 }
            if ($sp0) { $Verwaltet[$n0].phase = "update"; $Verwaltet[$n0].nachUpdateStart = ($Verwaltet[$n0].soll -eq "an")
                $script:UpdateLauf = @{ name = $n0; proz = $sp0; datei = (Join-Path $Daten "update_$($n0 -replace '[^A-Za-z0-9]', '_').txt"); start = $sp0.StartTime; altBuild = (Get-Build $i0.Pfad) }
                Write-Log "Update: laufendes SteamCMD von $n0 übernommen (PID $($sp0.Id))"; break } }
    }
    if (-not $script:UpdateLauf -and $UpdateSchlange.Count -and -not ($SteamInfo.proz -and -not $SteamInfo.proz.HasExited)) {
        $n = $UpdateSchlange[0]; $UpdateSchlange.RemoveAt(0)
        $i = Get-ServerInfo $n
        # Zentrales SteamCMD verwenden: liegt SteamCMD IM Serverordner, lehnt es den Serverordner als Ziel ab
        # ("Please set the game install path to something other than the Steam install folder") und installiert in steamcmd\steamapps.
        $sc = $SteamCmdPruef
        try { Confirm-SteamCmd } catch { $Verwaltet[$n].phase = ""; $Verwaltet[$n].meldung = "Update fehlgeschlagen: $($_.Exception.Message)"; Write-Log "Update: $n - $($_.Exception.Message)"; return }
        $datei = Join-Path $Daten "update_$($n -replace '[^A-Za-z0-9]', '_').txt"
        $val = [bool]$Verwaltet[$n].validieren; $Verwaltet[$n].validieren = $false
        # Befehle per Runscript-Datei: auf der Befehlszeile trennt SteamCMD Pfade mit Leerzeichen ("D:\ARK Server" -> "D:\ARK")
        # bzw. ignoriert Pfade in Anfuehrungszeichen. Im Runscript funktionieren Anfuehrungszeichen zuverlaessig. (Fehler bis 26.11.2026 22:45)
        $skript = Join-Path $Daten "update_$($n -replace '[^A-Za-z0-9]', '_')_skript.txt"
        @("force_install_dir `"$($i.Pfad)`"", "login anonymous", "app_update 2430930$(if ($val) { ' validate' })", "quit") | Set-Content -LiteralPath $skript -Encoding ASCII
        $arg = "+runscript `"$skript`""
        $proz = Start-Process $sc -ArgumentList $arg -RedirectStandardOutput $datei -PassThru -WindowStyle Hidden
        $script:UpdateLauf = @{ name = $n; proz = $proz; datei = $datei; start = Get-Date; altBuild = (Get-Build $i.Pfad) }
        Write-Log "Update: $n - SteamCMD gestartet ($sc)$(if ($val) { ' mit Dateipruefung (validate)' })"
    }
}
# ---------- Stufe 5: Backups, Config-Backups, Neustartplan (nur verwaltete Server) ----------
# Welt-Backup wie der Manager: ZIP des Map-Ordners (ohne datierte .ark-Sicherungen) als <Map>_yyyyMMddHHmmss.zip im BackupPath,
# die neuesten BackupFilesToKeep bleiben. Config-Backup: GameUserSettings.ini + Game.ini als Config_yyyyMMddHHmmss.zip.
$BackupStatusDatei = Join-Path $Daten "backups.json"
$BackupStand = @{}; if (Test-Path -LiteralPath $BackupStatusDatei) { try { (Get-Content -LiteralPath $BackupStatusDatei -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $BackupStand[$_.Name] = [datetime]$_.Value } } catch {} }
$BackupJob = $null   # @{ ps; handle; text }
$BackupSchlange = New-Object System.Collections.ArrayList   # @{ art = "welt"|"config"; name }
function Save-BackupStand { $aus = @{}; foreach ($k in $BackupStand.Keys) { $aus[$k] = $BackupStand[$k].ToString("o") }; (ConvertTo-Json -InputObject $aus -Compress) | Set-Content -LiteralPath $BackupStatusDatei -Encoding UTF8 }
function Get-Minuten($wert, $standard) { $m = [regex]::Match([string]$wert, '\d+'); if ($m.Success -and [int]$m.Value -gt 0) { [int]$m.Value } else { $standard } }
$ZipSkript = {
    param($quellen, $ziel, $behalten, $muster)
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    try {
        $tmp = "$ziel.tmp"; if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
        $zip = [IO.Compression.ZipFile]::Open($tmp, "Create")
        foreach ($q in $quellen) {
            # Datei ggf. vom Server noch geoeffnet -> mit FileShare.ReadWrite lesen
            $fs = New-Object IO.FileStream($q, "Open", "Read", "ReadWrite")
            try { $e = $zip.CreateEntry([IO.Path]::GetFileName($q), "Optimal"); $es = $e.Open(); $fs.CopyTo($es); $es.Dispose() } finally { $fs.Dispose() }
        }
        $zip.Dispose(); Move-Item -LiteralPath $tmp -Destination $ziel -Force
        $alt = @(Get-ChildItem -LiteralPath (Split-Path $ziel) -Filter $muster -File | Sort-Object LastWriteTime -Descending | Select-Object -Skip $behalten)
        $alt | Remove-Item -Force -ErrorAction SilentlyContinue
        "OK: $([IO.Path]::GetFileName($ziel)) ($([math]::Round((Get-Item -LiteralPath $ziel).Length / 1MB, 1)) MB), $($alt.Count) alte geloescht"
    } catch { "Fehler: $($_.Exception.Message)" }
}
function Start-BackupJob($art, $name) {
    $i = Get-ServerInfo $name; if (-not $i) { return }
    $sp = $i.Profil; $stamp = (Get-Date).ToString("yyyyMMddHHmmss")
    if ($art -eq "welt") {
        $ordner = Join-Path $i.Pfad "ShooterGame\Saved\SavedArks\$($sp.MapFolder)"
        $quellen = @(Get-ChildItem -LiteralPath $ordner -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in ".ark", ".bak", ".arktribe", ".tribebak", ".arktributetribe", ".arkprofile", ".profilebak" -and $_.Name -notmatch "_\d{2}\.\d{2}\.\d{4}_" } | ForEach-Object FullName)
        $zielOrdner = if ([string]$sp.BackupPath) { [string]$sp.BackupPath } else { Join-Path $i.Pfad "Backups" }
        $mapName = [IO.Path]::GetFileNameWithoutExtension([string]$sp.MapFile); if (-not $mapName) { $mapName = $sp.MapFolder }
        $ziel = Join-Path $zielOrdner "${mapName}_$stamp.zip"; $behalten = [math]::Max(1, [int]$sp.BackupFilesToKeep); $muster = "${mapName}_*.zip"
    } else {
        $cfg = Join-Path $i.Pfad "ShooterGame\Saved\Config\WindowsServer"
        $quellen = @("GameUserSettings.ini", "Game.ini" | ForEach-Object { Join-Path $cfg $_ } | Where-Object { Test-Path -LiteralPath $_ })
        $zielOrdner = if ([string]$sp.ConfigBackupFolder) { [string]$sp.ConfigBackupFolder } else { Join-Path $i.Pfad "ConfigBackups" }
        $ziel = Join-Path $zielOrdner "Config_$stamp.zip"; $behalten = [math]::Max(1, [int]$sp.ConfigBackupsToKeep); $muster = "Config_*.zip"
    }
    if (-not $quellen.Count) { Write-Log "Backup ($art) ${name}: keine Dateien gefunden"; return }
    New-Item -ItemType Directory -Force -Path $zielOrdner | Out-Null
    $ps = [PowerShell]::Create(); [void]$ps.AddScript($ZipSkript).AddArgument($quellen).AddArgument($ziel).AddArgument($behalten).AddArgument($muster)
    $script:BackupJob = @{ ps = $ps; handle = $ps.BeginInvoke(); text = "$art $name"; name = $name; art = $art }
}
function Request-Backup($art, $name, $grund) {
    if (@($BackupSchlange | Where-Object { $_.art -eq $art -and $_.name -eq $name }).Count -or ($script:BackupJob -and $script:BackupJob.name -eq $name -and $script:BackupJob.art -eq $art)) { return "Backup läuft bereits" }
    if ($art -eq "welt") {   # vorher speichern, wenn der Server laeuft
        $i = Get-ServerInfo $name
        if ($i -and (Get-ServerProzess $i.Exe)) { try { [void](Invoke-Rcon -Port $i.RconPort -Password $i.RconPw -Command "SaveWorld" -TimeoutMs 30000) } catch { Write-Log "Backup ${name}: SaveWorld fehlgeschlagen ($($_.Exception.Message))" } }
    }
    [void]$BackupSchlange.Add(@{ art = $art; name = $name }); Write-Log "Backup ($art) $name angefordert ($grund)"
    "Backup gestartet"
}
$ProfilSchlange = New-Object System.Collections.ArrayList
function Get-ProfilBackupOrdner($i) { $b = if ([string]$i.Profil.BackupPath) { [string]$i.Profil.BackupPath } else { Join-Path $i.Pfad "Backups" }; Join-Path $b "PlayerProfile" }
function Request-ProfilBackup($server, $id, $name, $art) {
    if (-not $Verwaltet.ContainsKey($server) -or $id -notmatch '^[0-9a-f]{32}$') { return }
    $i = Get-ServerInfo $server; if (-not $i -or -not $i.Profil.EnableBackupPlayerProfile) { return }
    # wie der Manager: etwas warten, bis ARK das Profil geschrieben hat
    [void]$ProfilSchlange.Add(@{ server = $server; id = $id; name = [string]$name; art = $art; ab = (Get-Date).AddSeconds(5) })
}
function Invoke-ProfilBackups {
    foreach ($e in @($ProfilSchlange)) {
        if ((Get-Date) -lt $e.ab) { continue }
        $ProfilSchlange.Remove($e)
        try {
            $i = Get-ServerInfo $e.server; $quelle = Join-Path $i.Pfad "ShooterGame\Saved\SavedArks\$($i.Profil.MapFolder)\$($e.id).arkprofile"
            if (-not (Test-Path -LiteralPath $quelle)) { continue }
            $ordner = Get-ProfilBackupOrdner $i; New-Item -ItemType Directory -Force -Path $ordner | Out-Null
            $sauber = ($e.name -replace '[^\w\.\- ]', '_').Trim(); if (-not $sauber) { $sauber = "Spieler" }
            $ziel = Join-Path $ordner ("{0}-{1:yyyyMMddHHmmss}-{2}-{3}.zip" -f $e.art, (Get-Date), $sauber, $e.id)
            Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
            $zip = [IO.Compression.ZipFile]::Open($ziel, "Create")
            try { $fs = New-Object IO.FileStream($quelle, "Open", "Read", "ReadWrite"); try { $es = $zip.CreateEntry("$($e.id).arkprofile", "Optimal").Open(); $fs.CopyTo($es); $es.Dispose() } finally { $fs.Dispose() } } finally { $zip.Dispose() }
            $behalten = [math]::Max(1, [int]$i.Profil.BackupPlayerProfileFilesToKeep)
            Get-ChildItem -LiteralPath $ordner -Filter "*-$($e.id).zip" -File | Sort-Object LastWriteTime -Descending | Select-Object -Skip $behalten | Remove-Item -Force -ErrorAction SilentlyContinue
        } catch { Write-Log "Profil-Backup $($e.server) $($e.name) fehlgeschlagen: $($_.Exception.Message)" }
    }
}
function Invoke-Backups {
    if (-not (Test-Modul "ark")) { return }
    Invoke-ProfilBackups
    if ($script:BackupJob -and $script:BackupJob.handle.IsCompleted) {
        $j = $script:BackupJob; $erg = try { ($j.ps.EndInvoke($j.handle) | Out-String).Trim() } catch { "Fehler: $($_.Exception.Message)" }
        $j.ps.Dispose(); $script:BackupJob = $null; Write-Log "Backup ($($j.art)) $($j.name): $erg"
        if ($erg -like "OK*") { $BackupStand["$($j.art)|$($j.name)"] = Get-Date; Save-BackupStand }
        elseif ($Verwaltet.ContainsKey($j.name)) { $Verwaltet[$j.name].meldung = "Backup fehlgeschlagen: $erg" }
    }
    # faellige Backups einplanen
    foreach ($n in @($Verwaltet.Keys)) {
        $i = Get-ServerInfo $n; if (-not $i) { continue }; $sp = $i.Profil; $v = $Verwaltet[$n]
        if ($v.phase -eq "update") { continue }
        $laeuft = [bool](Get-ServerProzess $i.Exe)
        if ($sp.EnableBackup -and $laeuft) {
            $iv = Get-Minuten $sp.BackupInterval 60; $letzt = $BackupStand["welt|$n"]
            if (-not $letzt -or ((Get-Date) - $letzt).TotalMinutes -ge $iv) { $BackupStand["welt|$n"] = Get-Date; [void](Request-Backup "welt" $n "alle $iv min") }
        }
        if ($sp.AutoStartConfigBackupTimer) {
            $iv = Get-Minuten $sp.ConfigBackupIntervalMinutes 60; $letzt = $BackupStand["config|$n"]
            if (-not $letzt -or ((Get-Date) - $letzt).TotalMinutes -ge $iv) { $BackupStand["config|$n"] = Get-Date; [void](Request-Backup "config" $n "alle $iv min") }
        }
    }
    if (-not $script:BackupJob -and $BackupSchlange.Count) { $b = $BackupSchlange[0]; $BackupSchlange.RemoveAt(0); try { Start-BackupJob $b.art $b.name } catch { Write-Log "Backup ($($b.art)) $($b.name) Fehler: $($_.Exception.Message)" } }
}
# Neustartplan wie im Manager: ShutdownServer, AdvancedShutdownTime, Wochentage, Warnzeiten, danach Update/Neustart/Wilddinos
function Invoke-Neustartplan {
    if (-not (Test-Modul "ark")) { return }
    $jetzt = Get-Date
    foreach ($n in @($Verwaltet.Keys)) {
        $v = $Verwaltet[$n]; $i = Get-ServerInfo $n; if (-not $i) { continue }; $sp = $i.Profil
        if (-not $sp.ShutdownServer -or -not [string]$sp.AdvancedShutdownTime) { continue }
        if (-not $sp.($jetzt.DayOfWeek.ToString())) { continue }
        $zt = [datetime]::MinValue; if (-not [datetime]::TryParseExact("$($jetzt.ToString('yyyy-MM-dd')) $($sp.AdvancedShutdownTime)", "yyyy-MM-dd HH:mm", $null, "None", [ref]$zt)) { continue }
        $warn = @(([string]$sp.AdvancedRestartWarnTimes -split '[,; ]+') | Where-Object { $_ -match '^\d+$' } | ForEach-Object { [int]$_ })
        $vorlauf = if ($warn.Count) { ($warn | Measure-Object -Maximum).Maximum } else { 0 }
        $beginn = $zt.AddMinutes(-$vorlauf); $schluessel = "plan|$n"
        if ($jetzt -lt $beginn -or $jetzt -gt $zt.AddMinutes(30)) { continue }
        if ($BackupStand[$schluessel] -and $BackupStand[$schluessel].Date -eq $jetzt.Date) { continue }
        $BackupStand[$schluessel] = $jetzt; Save-BackupStand
        if (-not (Get-ServerProzess $i.Exe) -or $v.phase) { Write-Log "Neustartplan ${n}: Server läuft nicht oder ist beschäftigt, übersprungen"; continue }
        $rest = [math]::Max(0, [math]::Ceiling(($zt - $jetzt).TotalMinutes))
        if ($sp.PerformUpdate) { $txt = Request-EigenesUpdate $n $rest "Neustartplan $($sp.AdvancedShutdownTime)" }
        else { $txt = Request-EigenerStopp $n $rest "Neustartplan $($sp.AdvancedShutdownTime)"; if ($sp.RestartAfterShutdown) { $v.danachStart = $true } }
        if ($sp.DestroyWildDinoAfterShutdown) { $v.planNeustart = $true }
        Write-Log "Neustartplan $n ($($sp.AdvancedShutdownTime)): $txt"
    }
}
# Root-Server gerade erst hochgefahren? Dann gelten fehlende Server als "Autostart" statt "Absturz".
$BootStart = ((Get-Date) - (Get-CimInstance Win32_OperatingSystem).LastBootUpTime).TotalMinutes -lt 20
$script:LetzterAutoStart = $null
function Invoke-ManagerAufsicht { }
function Invoke-EigeneVerwaltung {
    if (-not (Test-Modul "ark")) { return }
    foreach ($name in @($Verwaltet.Keys)) {
        $v = $Verwaltet[$name]
        try {
            $i = Get-ServerInfo $name; if (-not $i) { continue }
            $proz = Get-ServerProzess $i.Exe
            switch ($v.phase) {
                "stoppt" {
                    if (-not $proz) { $v.phase = ""; Write-Log "Eigenstopp: $name ist aus"; break }
                    $rest = [math]::Ceiling(($v.stoppZeit - (Get-Date)).TotalMinutes)
                    if ($rest -gt 0) {
                        if ($v.letzteWarnung -ne $rest -and (@(30,15,10,5,4,3,2,1) -contains $rest)) {
                            $v.letzteWarnung = $rest
                            try { [void](Invoke-Rcon -Port $i.RconPort -Password $i.RconPw -Command "ServerChat Server stoppt in $rest Minute(n).") } catch {}
                        }
                    } else {
                        try { [void](Invoke-Rcon -Port $i.RconPort -Password $i.RconPw -Command "SaveWorld" -TimeoutMs 30000) } catch { Write-Log "Eigenstopp: SaveWorld $name fehlgeschlagen: $($_.Exception.Message)" }
                        Start-Sleep -Seconds 5
                        try { [void](Invoke-Rcon -Port $i.RconPort -Password $i.RconPw -Command "DoExit" -TimeoutMs 10000) } catch {}
                        $v.phase = "beendet"; $v.stoppZeit = Get-Date
                    }
                }
                "beendet" {
                    if (-not $proz) { $v.phase = ""; Write-Log "Eigenstopp: $name sauber beendet" }
                    elseif (((Get-Date) - $v.stoppZeit).TotalSeconds -gt 180) { Stop-Process -Id $proz.ProcessId -Force; $v.phase = ""; Write-Log "Eigenstopp: $name nach 3 min hart beendet" }
                }
                "startet" {
                    if (-not $proz) { $v.phase = "" }   # gleich unten als Absturz behandeln
                    elseif (((Get-Date) - $v.startZeit).TotalMinutes -gt 1) {
                        try { [void](Invoke-Rcon -Port $i.RconPort -Password $i.RconPw -Command "GetChat"); $v.phase = ""; $v.letzteAntwort = Get-Date; Write-Log "Eigenstart: $name ist bereit (RCON antwortet)" } catch {
                            if (((Get-Date) - $v.startZeit).TotalMinutes -gt [math]::Max(10, [int]$i.Profil.ServerStartupTimeoutMinutes)) { $v.phase = ""; $v.meldung = "RCON antwortet nach dem Start nicht"; Write-Log "Eigenstart: $name antwortet nach dem Start nicht per RCON" } }
                    }
                }
            }
            # Neustart: nach dem Stopp wieder starten
            if ($v.danachStart -and -not $v.phase -and -not $proz) { $v.danachStart = $false; [void](Start-EigenerServer $name "Neustart") }
            # CPU-Zuweisung halten: ARK setzt sie beim Hochfahren selbst zurueck -> alle 10 s pruefen und nachziehen
            if ($proz -and $v.kerne) {
                $soll = ConvertTo-KernMaske $v.kerne
                $gp = Get-Process -Id $proz.ProcessId -ErrorAction SilentlyContinue
                if ($gp -and [long]$gp.ProcessorAffinity -ne $soll) { $gp.ProcessorAffinity = [IntPtr]$soll }
            }
            # Haenger-Erkennung (wie "Zombie Detection" im Manager): Prozess laeuft, antwortet aber nicht mehr per RCON
            if ($proz -and -not $v.phase -and $v.soll -eq "an" -and $i.Profil.ZombieDetectionEnabled -ne $false -and -not (Test-Wartung "ark:$name")) {
                if (-not $v.letzteAntwort) { $v.letzteAntwort = Get-Date }
                if (-not $v.letztePruefung -or ((Get-Date) - $v.letztePruefung).TotalSeconds -ge 30) {
                    $v.letztePruefung = Get-Date
                    try { [void](Invoke-Rcon -Port $i.RconPort -Password $i.RconPw -Command "GetChat" -TimeoutMs 5000); $v.letzteAntwort = Get-Date; if ($v.meldung -like "Haenger*") { $v.meldung = "" } }
                    catch {
                        $still = ((Get-Date) - $v.letzteAntwort).TotalMinutes; $grenzeMin = if ([int]$v.haenger -gt 0) { [int]$v.haenger } else { 5 }
                        if ($still -ge $grenzeMin) {
                            Write-Log "Haenger: $name antwortet seit $([int]$still) min nicht per RCON -> beende und starte neu"
                            $v.meldung = "Haenger erkannt um $((Get-Date).ToString('HH:mm')), neu gestartet"
                            Stop-Process -Id $proz.ProcessId -Force -ErrorAction SilentlyContinue; try { Wait-Process -Id $proz.ProcessId -Timeout 30 -ErrorAction Stop } catch {}; $proz = $null; $v.letzteAntwort = $null
                        }
                    }
                }
            }
            # Absturzerkennung / Autostart: soll laufen, laeuft aber nicht -> neu starten (hoechstens 3x in 30 min).
            # Gestaffelt: zwischen zwei automatischen Starts liegen mindestens StartAbstandSekunden (Standard 60),
            # damit nach einem Neustart des Root-Servers nicht alle Server gleichzeitig hochfahren.
            if ($v.soll -eq "an" -and -not $v.phase -and -not $proz -and -not (Test-Wartung "ark:$name")) {
                $abstand = if ([int]$K.StartAbstandSekunden -gt 0) { [int]$K.StartAbstandSekunden } else { 60 }
                if ($script:LetzterAutoStart -and ((Get-Date) - $script:LetzterAutoStart).TotalSeconds -lt $abstand) { if (-not $v.meldung) { $v.meldung = "wartet auf Autostart (gestaffelt)" }; continue }
                $grund = if (-not $v.einmalGesehen -and $BootStart) { "Autostart nach Root-Neustart" } else { "Absturz" }
                if ($grund -eq "Autostart nach Root-Neustart" -and -not $i.Profil.AutoStartServer -and -not $v.wiederanlauf) {
                    # Autostart fuer diesen Server ausgeschaltet -> nach dem Root-Neustart aus lassen
                    $v.einmalGesehen = $true; $v.soll = "aus"; Save-Verwaltung; Write-Log "Autostart: $name bleibt aus (Autostart ist ausgeschaltet)"; continue
                }
                $grenze = (Get-Date).AddMinutes(-30); [void]$v.neustarts.RemoveAll([Predicate[datetime]]{ param($d) $d -lt $grenze })
                if ($grund -eq "Absturz" -and $v.neustarts.Count -ge 3) {
                    if ($v.meldung -notlike "Abgestuerzt*") { $v.meldung = "Abgestuerzt, 3 Neustarts in 30 min gescheitert - bitte pruefen"; Write-Log "Absturz: $name - keine weiteren Neustarts" }
                } else {
                    if ($grund -eq "Absturz") { $v.neustarts.Add((Get-Date)) }
                    Write-Log "${grund}: $name laeuft nicht, starte"
                    $script:LetzterAutoStart = Get-Date; $v.einmalGesehen = $true
                    if ($v.meldung -eq "wartet auf Autostart (gestaffelt)") { $v.meldung = "" }
                    try { if ((Start-EigenerServer $name $grund) -eq "laeuft schon") { $script:LetzterAutoStart = $null; if ($grund -eq "Absturz") { $v.neustarts.RemoveAt($v.neustarts.Count - 1) } } } catch { $v.meldung = $_.Exception.Message; Write-Log "$grund $name fehlgeschlagen: $($_.Exception.Message)" }
                }
            }
            if ($proz) { $v.einmalGesehen = $true }
        } catch { Write-Log "Verwaltung $name Fehler: $($_.Exception.Message)" }
    }
}
function Get-VerwaltungsStatus {
    $aus = @{}
    foreach ($n in $Verwaltet.Keys) { $v = $Verwaltet[$n]
        $fort = $null
        if ($script:UpdateLauf -and $script:UpdateLauf.name -eq $n) {
            $zl = Get-Content -LiteralPath $script:UpdateLauf.datei -Tail 30 -ErrorAction SilentlyContinue | Where-Object { $_ -match "progress: [\d.]+" -or $_ -match "^\[\s*\d+%\]|Downloading|Verifying|Installing" } | Select-Object -Last 1
            if ($zl -match "Update state \(0x[0-9a-f]+\) ([a-z ]+), progress: ([\d.]+) \((\d+) / (\d+)\)") {
                $art = @{ "downloading" = "lädt herunter"; "verifying update" = "prüft Dateien"; "verifying install" = "prüft Installation"; "committing" = "installiert"; "preallocating" = "reserviert Platz"; "reconfiguring" = "bereitet vor" }[$Matches[1].Trim()]
                $fort = "{0} {1:N1} % ({2:N1} von {3:N1} GB)" -f $(if ($art) { $art } else { $Matches[1].Trim() }), [double]$Matches[2], ([double]$Matches[3] / 1GB), ([double]$Matches[4] / 1GB)
            } elseif ($zl) { $fort = "$zl".Trim() }
        }
        $aus[$n] = @{ letztesWeltBackup = $(if ($BackupStand["welt|$n"]) { $BackupStand["welt|$n"].ToString("s") }); letztesConfigBackup = $(if ($BackupStand["config|$n"]) { $BackupStand["config|$n"].ToString("s") }); backupLaeuft = [bool]($script:BackupJob -and $script:BackupJob.name -eq $n); fortschritt = $fort; updateWartet = [bool]$v.updateWartet; inSchlange = ($UpdateSchlange -contains $n); updateLaeuft = [bool]($script:UpdateLauf -and $script:UpdateLauf.name -eq $n); steamBuild = $SteamInfo.build; steamGeprueft = $(if ($SteamInfo.zeit) { $SteamInfo.zeit.ToString("s") } else { $null }); soll = $v.soll; haenger = [int]$v.haenger; letzteAntwort = $(if ($v.letzteAntwort) { $v.letzteAntwort.ToString("s") } else { $null }); kerne = [string]$v.kerne; threads = [Environment]::ProcessorCount; phase = $v.phase; meldung = $v.meldung; wartung = (Test-Wartung "ark:$n")
            stoppIn = if ($v.phase -eq "stoppt") { [math]::Max(0, [math]::Ceiling(($v.stoppZeit - (Get-Date)).TotalMinutes)) } else { $null } } }
    $aus
}

# ---------- Root-Auslastung ----------
$System = $null
$SysVerlauf = New-Object System.Collections.Generic.List[object]   # [Zeit, CPU %, RAM %] der letzten 30 min
function Update-System {
    $cpu = [int](Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'").PercentProcessorTime
    $os  = Get-CimInstance Win32_OperatingSystem
    $ramGes = [double]$os.TotalVisibleMemorySize * 1KB; $ramFrei = [double]$os.FreePhysicalMemory * 1KB
    $netz = 0; try { $netz = (Get-CimInstance Win32_PerfFormattedData_Tcpip_NetworkInterface | Measure-Object BytesTotalPersec -Sum).Sum } catch {}
    $platten = @(Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" | Sort-Object DeviceID | ForEach-Object {
        [ordered]@{ lw = $_.DeviceID; name = $_.VolumeName; gesamtGB = [math]::Round($_.Size / 1GB); freiGB = [math]::Round($_.FreeSpace / 1GB, 1) } })
    $ark = @(Get-Process -Name ArkAscendedServer -ErrorAction SilentlyContinue)
    $script:System = [ordered]@{
        zeit = (Get-Date).ToString("s"); cpu = $cpu; kerne = [Environment]::ProcessorCount
        ramGesamtGB = [math]::Round($ramGes / 1GB, 1); ramBelegtGB = [math]::Round(($ramGes - $ramFrei) / 1GB, 1)
        ramProzent = [math]::Round(($ramGes - $ramFrei) / $ramGes * 100)
        arkRamGB = [math]::Round(($ark | Measure-Object WorkingSet64 -Sum).Sum / 1GB, 1); arkProzesse = $ark.Count
        netzMbit = [math]::Round($netz * 8 / 1MB, 1)
        laufzeitSeit = $os.LastBootUpTime.ToString("s"); platten = $platten; verlauf = $null
    }
    $SysVerlauf.Add(@((Get-Date).ToString("s"), $cpu, $script:System.ramProzent))
    while ($SysVerlauf.Count -gt 180) { $SysVerlauf.RemoveAt(0) }
}

$ManagerStatus = @{}   # frueher Status aus dem ASA Manager, bleibt leer
$ErlaubteAktionen = @("start","stop","saveworld","update","destroy","kill","restart","updatecheck","validate","backup","configbackup")
function Update-ManagerStatus { }

function Close-Session($server, $id, $info) {
    $min = [math]::Round(($info.Zuletzt - $info.Seit).TotalMinutes)
    $zeile = "{0};{1};{2};{3:yyyy-MM-dd HH:mm};{4:yyyy-MM-dd HH:mm};{5}" -f $server, ($info.Name -replace ';', ','), $id, $info.Seit, $info.Zuletzt, $min
    Add-Content -LiteralPath $SessionDatei -Value $zeile -Encoding UTF8
}

function Invoke-Abfrage {
    if (-not (Test-Modul "ark")) { return }
    $jetzt = Get-Date
    $procs = @(Get-Process -Name ArkAscendedServer -ErrorAction SilentlyContinue)
    Update-ManagerStatus
    $zeilen = @()
    foreach ($s in Get-ServerDefinitionen) {
        $proc = $procs | Where-Object { $_.Path -and $_.Path.StartsWith($s.Pfad + "\", [StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1
        $st = [ordered]@{
            name = $s.Name; map = $s.Map; sitzung = $s.Sitzung; port = $s.Port; max = $s.Max
            online = [bool]$proc; rcon = $false; spieler = @(); anzahl = 0; cpu = $null; ramGB = $null; seit = $null; fehler = $null
            manager = $ManagerStatus[$s.Name]
            version = (Get-ArkVersionCache $s.Pfad); build = (Get-Build $s.Pfad); steamBuild = $SteamInfo.build; updateStatus = $null
        }
        if ($st.build -and $SteamInfo.build) { $st.updateStatus = if ([string]$st.build -ne [string]$SteamInfo.build) { "update" } else { "aktuell" } }
        if ($proc -and $st.updateStatus -eq "aktuell") { $mf = Join-Path $s.Pfad "steamapps\appmanifest_2430930.acf"; if ((Test-Path -LiteralPath $mf) -and (Get-Item -LiteralPath $mf).LastWriteTime -gt $proc.StartTime) { $st.updateStatus = "neustart" } }
        if ($proc) {
            $st.seit = $proc.StartTime.ToString("s")
            $st.ramGB = [math]::Round($proc.WorkingSet64 / 1GB, 1)
            $alt = $CpuAlt[$proc.Id]
            if ($alt) {
                $dt = ($jetzt - $alt[0]).TotalSeconds
                if ($dt -gt 0) { $st.cpu = [math]::Round((($proc.TotalProcessorTime - $alt[1]).TotalSeconds / $dt / [Environment]::ProcessorCount) * 100, 1) }
            }
            $CpuAlt[$proc.Id] = @($jetzt, $proc.TotalProcessorTime)
            if ($s.RconPort -and $s.RconPw) {
                try {
                    $liste = @(ConvertFrom-ListPlayers (Invoke-Rcon -Port $s.RconPort -Password $s.RconPw -Command "ListPlayers"))
                    $st.rcon = $true
                    $st.spieler = @($liste | ForEach-Object { @{ name = $_.Name; id = $_.Id } })
                } catch { $st.fehler = $_.Exception.Message }
            }
        }
        # Sessions pflegen (nur wenn RCON geantwortet hat oder Server aus ist)
        if (-not $Online.ContainsKey($s.Name)) { $Online[$s.Name] = @{} }
        $alt = $Online[$s.Name]
        if ($st.rcon -or -not $st.online) {
            $ids = @($st.spieler | ForEach-Object { $_.id })
            foreach ($id in @($alt.Keys)) { if ($ids -notcontains $id) { Request-ProfilBackup $s.Name $id $alt[$id].Name "disconnect"; Close-Session $s.Name $id $alt[$id]; $alt.Remove($id) } }
            foreach ($p in $st.spieler) {
                if ($alt.ContainsKey($p.id)) { $alt[$p.id].Zuletzt = $jetzt; $alt[$p.id].Name = $p.name }
                else { $alt[$p.id] = @{ Name = $p.name; Seit = $jetzt; Zuletzt = $jetzt }; Request-ProfilBackup $s.Name $p.id $p.name "connect" }
                if (-not $Spieler.ContainsKey($p.id)) { $Spieler[$p.id] = @{ Namen = @(); Erst = $jetzt; Zuletzt = $jetzt; Minuten = 0; Server = $s.Name } }
                $e = $Spieler[$p.id]
                if ($e.Namen -notcontains $p.name) { $e.Namen = @($e.Namen) + $p.name }
                $e.Minuten += [double]$K.AbfrageSekunden / 60; $e.Zuletzt = $jetzt; $e.Server = $s.Name
            }
        }
        $st.spieler = @($st.spieler | ForEach-Object { @{ name = $_.name; id = $_.id; seit = $alt[$_.id].Seit.ToString("s") } })
        $st.anzahl = $st.spieler.Count
        if ($Verwaltet[$s.Name]) { $st.soll = [string]$Verwaltet[$s.Name].soll }; $st.wartung = Test-Wartung "ark:$($s.Name)"   # fuer die Apps: geplant aus oder an
        $Status[$s.Name] = $st
        $zeilen += "{0:yyyy-MM-dd HH:mm};{1};{2};{3}" -f $jetzt, $s.Name, $st.anzahl, [int]$st.online
    }
    # Spielerzahl-Verlauf nur einmal pro Minute schreiben (Sitzungen werden bei jeder Abfrage gepflegt)
    $minute = $jetzt.ToString("yyyy-MM-dd HH:mm")
    if ($minute -ne $script:LetzteMinute) {
        $script:LetzteMinute = $minute
        $tag = Join-Path $Daten ("zaehlung\{0:yyyy-MM-dd}.csv" -f $jetzt)
        Add-Content -LiteralPath $tag -Value $zeilen -Encoding UTF8
    }
    # Spieler speichern
    $aus = [ordered]@{}
    foreach ($id in $Spieler.Keys) { $e = $Spieler[$id]; $aus[$id] = [ordered]@{ Namen = @($e.Namen); Erst = $e.Erst.ToString("s"); Zuletzt = $e.Zuletzt.ToString("s"); Minuten = [math]::Round($e.Minuten, 1); Server = $e.Server } }
    ($aus | ConvertTo-Json -Depth 4 -Compress) | Set-Content -LiteralPath $SpielerDatei -Encoding UTF8
    # laufende Sessions merken (falls der Monitor hart beendet wird)
    $off = @(); foreach ($srv in $Online.Keys) { foreach ($id in $Online[$srv].Keys) { $i = $Online[$srv][$id]; $off += @{ s = $srv; id = $id; n = $i.Name; a = $i.Seit.ToString("s"); z = $i.Zuletzt.ToString("s") } } }
    (ConvertTo-Json -InputObject $off -Compress) | Set-Content -LiteralPath (Join-Path $Daten "online.json") -Encoding UTF8
}

function Remove-AlteDaten {
    $grenze = (Get-Date).AddDays(-[int]$K.VerlaufTage)
    Get-ChildItem (Join-Path $Daten "zaehlung") -File | Where-Object { $_.LastWriteTime -lt $grenze } | Remove-Item -Force -ErrorAction SilentlyContinue
}

function Get-Verlauf([double]$stunden) {
    $ab = (Get-Date).AddHours(-$stunden)
    $reihen = @{}
    $tage = [math]::Ceiling($stunden / 24) + 1
    for ($i = $tage; $i -ge 0; $i--) {
        $f = Join-Path $Daten ("zaehlung\{0:yyyy-MM-dd}.csv" -f (Get-Date).AddDays(-$i))
        if (-not (Test-Path $f)) { continue }
        foreach ($z in [IO.File]::ReadAllLines($f)) {
            $t = $z.Split(';'); if ($t.Count -lt 3) { continue }
            $zeit = [datetime]::ParseExact($t[0], "yyyy-MM-dd HH:mm", $null)
            if ($zeit -lt $ab) { continue }
            if (-not $reihen.ContainsKey($t[1])) { $reihen[$t[1]] = New-Object System.Collections.Generic.List[object] }
            $reihen[$t[1]].Add(@($zeit.ToString("s"), [int]$t[2]))
        }
    }
    # auf max. ~400 Punkte pro Server verdichten (Maximum je Intervall)
    $aus = [ordered]@{}
    foreach ($n in ($reihen.Keys | Sort-Object)) {
        $r = $reihen[$n]; $schritt = [math]::Max(1, [math]::Ceiling($r.Count / 400))
        $pkt = @(); for ($i = 0; $i -lt $r.Count; $i += $schritt) {
            $max = 0; for ($j = $i; $j -lt [math]::Min($i + $schritt, $r.Count); $j++) { if ($r[$j][1] -gt $max) { $max = $r[$j][1] } }
            $pkt += , @($r[$i][0], $max)
        }
        $aus[$n] = $pkt
    }
    $aus
}

function Get-SpielerListe {
    $liste = foreach ($id in $Spieler.Keys) {
        $e = $Spieler[$id]
        $on = $null; foreach ($srv in $Online.Keys) { if ($Online[$srv].ContainsKey($id)) { $on = $srv } }
        [ordered]@{ id = $id; name = @($e.Namen)[-1]; namen = @($e.Namen); erst = $e.Erst.ToString("s"); zuletzt = $e.Zuletzt.ToString("s")
                    stunden = [math]::Round($e.Minuten / 60, 1); server = $e.Server; online = $on }
    }
    , @($liste | Sort-Object { $_.zuletzt } -Descending)
}

function Get-Sessions($id) {
    $erg = @()
    foreach ($z in [IO.File]::ReadAllLines($SessionDatei) | Select-Object -Skip 1) {
        $t = $z.Split(';'); if ($t.Count -ge 6 -and $t[2] -eq $id) { $erg += [ordered]@{ server = $t[0]; name = $t[1]; beginn = $t[3]; ende = $t[4]; minuten = [int]$t[5] } }
    }
    foreach ($srv in $Online.Keys) { if ($Online[$srv].ContainsKey($id)) { $i = $Online[$srv][$id]; $erg += [ordered]@{ server = $srv; name = $i.Name; beginn = $i.Seit.ToString("yyyy-MM-dd HH:mm"); ende = "online"; minuten = [int]((Get-Date) - $i.Seit).TotalMinutes } } }
    , @($erg | Select-Object -Last 200)
}

# ---------- Web ----------
function Send-Antwort($ctx, $code, $typ, $inhalt) {
    $bytes = if ($inhalt -is [byte[]]) { $inhalt } else { [Text.Encoding]::UTF8.GetBytes([string]$inhalt) }
    $r = $ctx.Response
    $r.StatusCode = $code; $r.ContentType = $typ
    $r.AddHeader("Cache-Control", "no-store")
    $r.AddHeader("X-Content-Type-Options", "nosniff")
    $r.ContentLength64 = $bytes.Length
    $r.OutputStream.Write($bytes, 0, $bytes.Length); $r.OutputStream.Close()
}
function Send-Json($ctx, $obj) {
    $j = if ($null -eq $obj) { "[]" } elseif ($obj -is [array] -and $obj.Count -eq 0) { "[]" } else { ConvertTo-Json -InputObject $obj -Depth 6 -Compress }
    Send-Antwort $ctx 200 "application/json; charset=utf-8" $j
}

# ---------- Benutzer, Rechte, Sitzungen ----------
# Rechte: spieler (Spielerliste/IDs), nachricht (Chat senden), steuern (Start/Stopp/...), admin (Benutzer verwalten)
# Jeder freigeschaltete Benutzer darf die Uebersicht, den Verlauf und die Root-Auslastung sehen.
$SpielRechte = @("ark", "minecraft", "palworld", "fs25", "7d2d", "subnautica", "valheim", "enshrouded", "satisfactory", "pz", "vrising", "conan", "rust")   # ein Recht pro Spiel-Bereich
$AlleRechte = @("spieler", "nachricht", "steuern", "servermanager", "admin") + $SpielRechte
# Module: welche Spiele der Manager ueberhaupt bedient (config.json "Module"; fehlt der Eintrag, sind alle an)
function Test-Modul($id) { if ($null -eq $K.Module) { return $true }; @($K.Module) -contains $id }
function Save-Konfig { [IO.File]::WriteAllText($KonfigDatei, (ConvertTo-Json -InputObject $K -Depth 6), (New-Object Text.UTF8Encoding $false)) }   # servermanager = Server-Einstellungen, Verwaltung durch den Monitor, CPU-Kerne
$BenutzerDatei = Join-Path $Daten "benutzer.json"
$Benutzer = @{}
$Sitzungen = @{}        # SHA256(Token) -> @{ Name; Ablauf }  (in daten\sitzungen.json, damit ein Neustart niemanden abmeldet)
$SitzungsDatei = Join-Path $Daten "sitzungen.json"
function Save-Sitzungen {
    $aus = @{}; foreach ($k in @($Sitzungen.Keys)) { $s = $Sitzungen[$k]; if ($s.Ablauf -gt (Get-Date)) { $aus[$k] = @{ Name = $s.Name; Ablauf = $s.Ablauf.ToString("o") } } }
    (ConvertTo-Json -InputObject $aus -Compress) | Set-Content -LiteralPath $SitzungsDatei -Encoding UTF8
}
if (Test-Path -LiteralPath $SitzungsDatei) { try { (Get-Content -LiteralPath $SitzungsDatei -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object {
    $ab = [datetime]::Parse($_.Value.Ablauf, $null, [Globalization.DateTimeStyles]::RoundtripKind); if ($ab -gt (Get-Date)) { $Sitzungen[$_.Name] = @{ Name = $_.Value.Name; Ablauf = $ab } } } } catch {} }
$Fehlversuche = @{}     # IP -> @{ Anzahl; Bis }
function Save-Benutzer {
    $aus = [ordered]@{}; foreach ($n in ($Benutzer.Keys | Sort-Object)) { $aus[$n] = $Benutzer[$n] }
    (ConvertTo-Json -InputObject $aus -Depth 5) | Set-Content -LiteralPath $BenutzerDatei -Encoding UTF8
}
function New-Zufall($bytes) { $b = New-Object byte[] $bytes; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); $b }
function Get-PwHash($pw, $salzB64) {
    $kdf = New-Object Security.Cryptography.Rfc2898DeriveBytes($pw, [Convert]::FromBase64String($salzB64), 100000, [Security.Cryptography.HashAlgorithmName]::SHA256)
    [Convert]::ToBase64String($kdf.GetBytes(32))
}
function Set-Passwort($eintrag, $pw) {
    $eintrag.salz = [Convert]::ToBase64String((New-Zufall 16)); $eintrag.hash = Get-PwHash $pw $eintrag.salz; $eintrag.altHash = $null
}
function Test-Passwort($eintrag, $pw) {
    if ($eintrag.altHash) { return (Get-Hash $pw) -eq $eintrag.altHash }
    if (-not $eintrag.hash) { return $false }
    (Get-PwHash $pw $eintrag.salz) -eq $eintrag.hash
}
if (Test-Path $BenutzerDatei) {
    (Get-Content -LiteralPath $BenutzerDatei -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object {
        $v = $_.Value
        $Benutzer[$_.Name] = [ordered]@{ hash = $v.hash; salz = $v.salz; altHash = $v.altHash; rechte = @($v.rechte | Where-Object { $_ }); aktiv = [bool]$v.aktiv
                                         erstellt = $v.erstellt; letzterLogin = $v.letzterLogin; startPw = $v.startPw; sprache = $v.sprache; totp = $v.totp; totpNeu = $v.totpNeu; totpZaehler = $v.totpZaehler } }
} else {
    # bisherigen Admin aus config.json uebernehmen (Passwort bleibt gleich, wird beim ersten Login neu verschluesselt)
    $Benutzer[$K.Benutzer] = [ordered]@{ hash = $null; salz = $null; altHash = $K.PasswortHash; rechte = @($AlleRechte); aktiv = $true; erstellt = (Get-Date).ToString("s"); letzterLogin = $null }
    Save-Benutzer
}
# Umstellung auf Spiel-Rechte (27.11.2026): wer noch kein Spiel-Recht hat, behaelt ARK
$geaendert0 = $false
foreach ($n0 in @($Benutzer.Keys)) { $e0 = $Benutzer[$n0]; if (-not @($e0.rechte | Where-Object { $SpielRechte -contains ([string]$_ -replace ":.*$", "") }).Count -and $e0.rechte -notcontains "admin") { $e0.rechte = @($e0.rechte) + "ark"; $geaendert0 = $true } }
if ($geaendert0) { Save-Benutzer }
# Dashboard-Layout pro Benutzer
$DashboardDatei = Join-Path $Daten "dashboards.json"
$Dashboards = @{}; if (Test-Path -LiteralPath $DashboardDatei) { try { (Get-Content -LiteralPath $DashboardDatei -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $Dashboards[$_.Name] = $_.Value } } catch {} }
function Get-Recht($name, $recht) { $b = $Benutzer[$name]; $b -and $b.aktiv -and ($b.rechte -contains $recht -or $b.rechte -contains "admin") }
# Rechte pro Spiel in drei Stufen: "spiel:ansehen" (1), "spiel:steuern" (2), "spiel" = verwalten (3, alles). Admin = ueberall 3.
$RechtStufen = @{ ansehen = 1; steuern = 2 }
function Get-SpielStufe($name, $spiel) {
    $b = $Benutzer[$name]; if (-not ($b -and $b.aktiv)) { return 0 }
    if ($b.rechte -contains "admin" -or $b.rechte -contains $spiel) { return 3 }
    $st = 0; foreach ($x in $b.rechte) { if ($x -like "${spiel}:*") { $w = $RechtStufen[$x.Substring($spiel.Length + 1)]; if ($w -gt $st) { $st = $w } } }; $st
}
function Test-RechtGueltig($r) { $AlleRechte -contains $r -or ([string]$r -match '^([\w]+):(ansehen|steuern)$' -and $SpielRechte -contains $Matches[1]) }
# Allgemeine Rechte-Schalter auf die Stufe eines bestimmten Spiels setzen (sobald klar ist, um welches Spiel es geht)
function Set-DarfSpiel($darf, $spiel) {
    if ($darf.admin) { return }
    $st = [int]$darf["stufe:$spiel"]
    $darf.spieler = $st -ge 1; $darf.nachricht = $st -ge 2; $darf.steuern = $st -ge 2; $darf.servermanager = $st -ge 3
}

function Get-Angemeldet($ctx) {
    $c = $ctx.Request.Cookies["arkmon"]
    if (-not $c) { return $null }
    $hk = Get-Hash $c.Value; $s = $Sitzungen[$hk]
    if (-not $s -or $s.Ablauf -lt (Get-Date)) { if ($s) { $Sitzungen.Remove($hk) }; return $null }
    $b = $Benutzer[$s.Name]
    if (-not $b -or -not $b.aktiv) { $Sitzungen.Remove($hk); return $null }
    $s.Name
}
# Body einmal lesen und merken (Aktionsprotokoll und Routen brauchen ihn beide)
function Read-Body($ctx) {
    if ($script:BodyCtx -ne $ctx) { $script:BodyCtx = $ctx; $script:BodyText = (New-Object IO.StreamReader($ctx.Request.InputStream, [Text.Encoding]::UTF8)).ReadToEnd() }
    if ($script:BodyText) { $script:BodyText | ConvertFrom-Json } else { $null }
}
function Send-Text($ctx, $code, $text) { Send-Antwort $ctx $code "text/plain; charset=utf-8" $text }

# ---------- Hinter einem Reverse-Proxy (z. B. IIS ARR mit HTTPS) ----------
# Kommt eine Anfrage von 127.0.0.1/::1, ist es der Proxy. Dann zaehlt die echte Adresse aus X-Forwarded-For:
# von rechts der erste Eintrag, der keine private/interne Adresse ist (links angehaengte Eintraege kann der Besucher faelschen).
function Test-InterneIp($ip) {
    $a = $null; if (-not [Net.IPAddress]::TryParse($ip, [ref]$a)) { return $true }
    if ([Net.IPAddress]::IsLoopback($a)) { return $true }
    if ($a.IsIPv4MappedToIPv6) { $a = $a.MapToIPv4() }
    if ($a.AddressFamily -eq "InterNetworkV6") { return $a.IsIPv6LinkLocal -or $a.IsIPv6SiteLocal -or (($a.GetAddressBytes()[0] -band 0xFE) -eq 0xFC) }
    $b = $a.GetAddressBytes()
    ($b[0] -eq 10) -or ($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31) -or ($b[0] -eq 192 -and $b[1] -eq 168) -or ($b[0] -eq 100 -and $b[1] -ge 64 -and $b[1] -le 127) -or ($b[0] -eq 169 -and $b[1] -eq 254)
}
function Test-ViaProxy($ctx) { [Net.IPAddress]::IsLoopback($ctx.Request.RemoteEndPoint.Address) -and $ctx.Request.Headers["X-Forwarded-For"] }
# Der VPS maskiert die Besucher (alle kommen als 10.66.0.1 an), und X-Forwarded-For kann der Besucher faelschen.
# Deshalb: ueber den Proxy keine IP-Sperre (sonst koennte ein Angreifer alle Externen aussperren), nur pro Benutzername.
# Die IP-Sperre gilt nur fuer direkte Zugriffe (LAN, VPN, lokal).
function Get-ClientIp($ctx) {
    $ip = [string]$ctx.Request.RemoteEndPoint.Address
    if (-not (Test-ViaProxy $ctx)) { return $ip }
    "Proxy/" + (([string]$ctx.Request.Headers["X-Forwarded-For"]) -replace '\s', '')
}
function Get-SperrIp($ctx) { if (Test-ViaProxy $ctx) { $null } else { [string]$ctx.Request.RemoteEndPoint.Address } }
function Get-CookieZusatz($ctx) {
    if ((Test-ViaProxy $ctx) -and ([string]$ctx.Request.Headers["X-Forwarded-Proto"]).Trim().ToLower() -eq "https") { "; Secure" } else { "" }
}
$FehlNamen = @{}        # Benutzername -> @{ Anzahl; Bis }
# Registrierung: "aus" (Standard) oder "code" (nur mit Einladungscode aus config.json -> Einladungscode)
$RegModus = if ([string]$K.Registrierung) { ([string]$K.Registrierung).ToLower() } else { "aus" }
if ($RegModus -eq "code" -and -not [string]$K.Einladungscode) { $RegModus = "aus" }
function Add-Fehlversuch($tabelle, $schluessel) {
    $f = $tabelle[$schluessel]
    if (-not $f -or $f.Bis -lt (Get-Date)) { $f = @{ Anzahl = 0; Bis = (Get-Date).AddMinutes(15) }; $tabelle[$schluessel] = $f }
    $f.Anzahl++
}
function Test-Gesperrt($tabelle, $schluessel, $grenze) { $f = $tabelle[$schluessel]; $f -and $f.Bis -gt (Get-Date) -and $f.Anzahl -ge $grenze }

function Invoke-Oeffentlich($ctx, $pfad) {
    # Anfragen, die ohne Anmeldung erlaubt sind. Gibt $true zurueck, wenn beantwortet.
    $ip = Get-ClientIp $ctx; $sperrIp = Get-SperrIp $ctx
    # Logos/Favicon (auch ohne Anmeldung, fuer die Login-Seite)
    if ($pfad -eq "/favicon.ico") { $pfad = "/bilder/favicon.ico" }
    if ($pfad -match '^/bilder/([a-z0-9_]+)\.(png|ico)$') {
        $f = Join-Path $Basis "bilder\$($Matches[1]).$($Matches[2])"
        if (Test-Path -LiteralPath $f) { $ctx.Response.AddHeader("Cache-Control", "max-age=86400"); Send-Antwort $ctx 200 $(if ($Matches[2] -eq "png") { "image/png" } else { "image/x-icon" }) ([IO.File]::ReadAllBytes($f)) }
        else { Send-Text $ctx 404 "Nicht gefunden" }
        return $true
    }
    if (Invoke-StatusOeffentlich $ctx $pfad) { return $true }
    switch ($pfad) {
        "/login" { Send-Antwort $ctx 200 "text/html; charset=utf-8" ([IO.File]::ReadAllBytes((Join-Path $Basis "login.html"))); return $true }
        "/i18n.js" { Send-Antwort $ctx 200 "application/javascript; charset=utf-8" ([IO.File]::ReadAllBytes((Join-Path $Basis "i18n.js"))); return $true }
        "/api/anmeldeinfo" { Send-Json $ctx @{ registrierung = $(if (Test-Pro) { $RegModus } else { "aus" }) }; return $true }
        # Fuer die iPhone/iPad-App: Version der Schnittstelle und welche Funktionen dieses Backend kann.
        # Neue App-Funktionen hier eintragen, damit die App sie bei aelteren Backends ausblendet.
        "/api/info" { $proBis = $null; if ($K.Lizenz -and $K.Lizenz.geprueft -and -not $K.ProFreigabe) { try { $proBis = if ([string]$K.Lizenz.typ -eq "signiert") { if ([string]$K.Lizenz.bis -eq "unbegrenzt") { $null } else { ([datetime]::ParseExact([string]$K.Lizenz.bis, "yyyy-MM-dd", $null)).ToString("s") } } else { ([datetime]$K.Lizenz.geprueft).AddDays(14).ToString("s") } } catch {} }
            Send-Json $ctx @{ produkt = "Nightwish Servermanager"; version = (Get-ManagerVersion); api = 1; pro = [bool](Test-Pro); proBis = $proBis; edition = $(if (Get-Command Invoke-LizenzApi -ErrorAction SilentlyContinue) { "pro" } else { "free" }); funktionen = @("status", "steuerung", "spiele", "backups", "einstellungen", "mods", "dateien", "benutzer", "verlauf", "arkspieler", "arkbefehl", "zweifaktor", "geplant", "statusseite", "ports", "aktionen", "wartung", "wochenbericht", "spielverlauf", "managerupdate", "api"); spiele = @($SpielRechte) }; return $true }
        "/api/login" {
            $b = Read-Body $ctx; $name = ([string]$b.name).Trim(); $nameKey = $name.ToLower()
            if (($sperrIp -and (Test-Gesperrt $Fehlversuche $sperrIp 5)) -or (Test-Gesperrt $FehlNamen $nameKey 10)) {
                Write-Log "Login gesperrt: '$name' von $ip"; Send-Text $ctx 429 "Zu viele Fehlversuche. Bitte in 15 Minuten erneut versuchen."; return $true }
            $e = $Benutzer[$name]
            if (-not $e -or -not (Test-Passwort $e ([string]$b.passwort))) {
                if ($sperrIp) { Add-Fehlversuch $Fehlversuche $sperrIp }; if ($name) { Add-Fehlversuch $FehlNamen $nameKey }
                Write-Log "Login fehlgeschlagen: '$name' von $ip"; Add-Aktion $ctx $name "/api/login (fehlgeschlagen)"
                Start-Sleep -Milliseconds 400; Send-Text $ctx 401 "Benutzername oder Passwort falsch."; return $true }
            if (-not $e.aktiv) { Send-Text $ctx 403 "Dein Konto ist noch nicht freigeschaltet. Bitte warte, bis ein Admin es freigibt."; return $true }
            if ($e.totp) {   # Zwei-Faktor-Anmeldung: erst Passwort, dann Code
                if (-not ([string]$b.code).Trim()) { Send-Json $ctx @{ zweiFaktor = $true }; return $true }
                if (-not (Test-ZweiFaktor $e ([string]$b.code))) {
                    if ($sperrIp) { Add-Fehlversuch $Fehlversuche $sperrIp }; Add-Fehlversuch $FehlNamen $nameKey
                    Write-Log "Login: falscher 2FA-Code fuer '$name' von $ip"; Add-Aktion $ctx $name "/api/login (2FA-Code falsch)"
                    Start-Sleep -Milliseconds 400; Send-Text $ctx 401 "Der Code stimmt nicht."; return $true } }
            if ($e.altHash) { Set-Passwort $e ([string]$b.passwort) }
            if ($sperrIp) { $Fehlversuche.Remove($sperrIp) }; $FehlNamen.Remove($nameKey)
            $tok = -join ((New-Zufall 32) | ForEach-Object { $_.ToString("x2") })
            $Sitzungen[(Get-Hash $tok)] = @{ Name = $name; Ablauf = (Get-Date).AddDays(7) }; Save-Sitzungen
            $e.letzterLogin = (Get-Date).ToString("s"); Save-Benutzer
            $ctx.Response.AddHeader("Set-Cookie", "arkmon=$tok; Path=/; HttpOnly; SameSite=Strict; Max-Age=604800$(Get-CookieZusatz $ctx)")
            Write-Log "Login: $name von $ip"; Add-Aktion $ctx $name "/api/login"
            Send-Json $ctx @{ ok = $true }; return $true }
        "/api/registrieren" {
            if (-not (Test-Pro)) { Send-Text $ctx 403 "Die Registrierung gibt es in der Pro-Version."; return $true }
            if ($RegModus -eq "aus") { Send-Text $ctx 403 "Die Registrierung ist zurzeit geschlossen. Frag einen Admin nach einem Konto."; return $true }
            if (Test-Gesperrt $Fehlversuche $(if ($sperrIp) { $sperrIp } else { "proxy-reg" }) 5) { Send-Text $ctx 429 "Zu viele Fehlversuche. Bitte in 15 Minuten erneut versuchen."; return $true }
            $b = Read-Body $ctx; $name = ([string]$b.name).Trim(); $pw = [string]$b.passwort
            if ([string]$b.code -cne [string]$K.Einladungscode) {
                Add-Fehlversuch $Fehlversuche $(if ($sperrIp) { $sperrIp } else { "proxy-reg" }); Write-Log "Registrierung mit falschem Einladungscode von $ip"
                Start-Sleep -Milliseconds 400; Send-Text $ctx 403 "Der Einladungscode stimmt nicht."; return $true }
            if ($name -notmatch '^[A-Za-z0-9_.\-]{3,24}$') { Send-Text $ctx 400 "Name: 3 bis 24 Zeichen, nur Buchstaben, Zahlen, _ . -"; return $true }
            if ($pw.Length -lt 8) { Send-Text $ctx 400 "Das Passwort muss mindestens 8 Zeichen haben."; return $true }
            if (@($Benutzer.Keys | Where-Object { $_ -eq $name }).Count) { Send-Text $ctx 409 "Diesen Namen gibt es schon."; return $true }
            if (@($Benutzer.Values | Where-Object { -not $_.aktiv }).Count -ge 10) { Send-Text $ctx 429 "Zu viele offene Anfragen. Bitte spaeter erneut versuchen."; return $true }
            $e = [ordered]@{ hash = $null; salz = $null; altHash = $null; rechte = @(); aktiv = $false; erstellt = (Get-Date).ToString("s"); letzterLogin = $null }
            Set-Passwort $e $pw; $Benutzer[$name] = $e; Save-Benutzer
            Write-Log "Registrierung: $name von $ip (wartet auf Freischaltung)"
            Send-Json $ctx @{ meldung = "Konto angelegt. Ein Admin muss es noch freischalten." }; return $true }
    }
    $false
}

function Invoke-Anfrage($ctx) {
    $pfad = $ctx.Request.Url.AbsolutePath.TrimEnd('/')
    $q = $ctx.Request.QueryString
    # Schutz gegen fremde Webseiten, die im Browser heimlich Befehle abschicken (CSRF):
    # eigene Kopfzeile erzwingt beim Browser eine Vorab-Pruefung, die wir nie erlauben.
    # Ausnahme: die durchgereichte FS25-Weboberflaeche (/fs25web/) schickt normale Formulare; das Login-Cookie ist SameSite=Strict.
    # Ebenso Anfragen mit API-Schluessel (Authorization: Bearer nwk_... / X-Api-Key): die Kopfzeile kann eine fremde Seite nicht setzen.
    if ($ctx.Request.HttpMethod -eq "POST" -and $ctx.Request.Headers["X-ARK-Monitor"] -ne "1" -and $ctx.Request.Url.AbsolutePath -notlike "/fs25web/*" -and -not (Get-ApiToken $ctx)) { Send-Text $ctx 403 "Verboten"; return }
    $script:BodyCtx = $null; $script:BodyText = $null; $script:ApiAktiv = $null
    if ($ctx.Request.HttpMethod -eq "POST" -and ([string]$ctx.Request.ContentType) -like "application/json*") { [void](Read-Body $ctx) }   # fuer das Aktionsprotokoll merken
    if (Invoke-Oeffentlich $ctx $pfad) { return }
    $ich = Get-Angemeldet $ctx
    if (-not $ich) { $ich = Get-ApiAngemeldet $ctx }   # API-Schluessel (andere Apps, Skripte)
    if (-not $ich) {
        if ($pfad -like "/api/*") { Send-Text $ctx 401 "Anmeldung erforderlich" }
        else { $ctx.Response.Redirect("/login"); $ctx.Response.Close() }
        return
    }
    if ($script:ApiAktiv) {   # mit API-Schluessel: nur die Schnittstelle, keine Konto-Einstellungen
        if ($pfad -notlike "/api/*") { Send-Text $ctx 404 "Nicht gefunden"; return }
        if ($pfad -match '^/api/(apischluessel|passwort|2fa|logout|benutzer)$') { Send-Text $ctx 403 "Mit einem API-Schlüssel nicht erlaubt"; return }
        if ($script:ApiAktiv.nurLesen -and $ctx.Request.HttpMethod -ne "GET") { if ($pfad -like "/api/v1*") { Send-ApiFehler $ctx 403 "This API key is read-only" } else { Send-Text $ctx 403 "Dieser API-Schlüssel darf nur lesen" }; return }
    }
    $darf = @{}; foreach ($r in $AlleRechte) { $darf[$r] = [bool](Get-Recht $ich $r) }
    foreach ($m in $SpielRechte) { if (-not (Test-Modul $m)) { $darf[$m] = $false } }
    # Rechte-Modell: nur noch Spiele + Admin. Wer ein Spiel darf, darf darin alles (Spieler, Nachrichten, Steuern, Verwalten).
    # Root-Neustart, Benutzer sowie Server anlegen/umziehen/entfernen bleiben Admins vorbehalten.
    # Stufe je Spiel (1 ansehen, 2 steuern, 3 verwalten); allgemeine Schalter = hoechste Stufe, bei Spiel-Anfragen wird auf das Spiel eingeengt (Set-DarfSpiel)
    $maxStufe = 0
    foreach ($g in $SpielRechte) {
        $st = if ($ich -like "fern:*") { 3 } else { Get-SpielStufe $ich $g }; if (-not (Test-Modul $g)) { $st = 0 }
        $darf["stufe:$g"] = $st; $darf[$g] = $st -ge 1; if ($st -gt $maxStufe) { $maxStufe = $st }
    }
    if ($darf.admin) { $maxStufe = 3 }
    $darf.spieler = $maxStufe -ge 1; $darf.nachricht = $maxStufe -ge 2; $darf.steuern = $maxStufe -ge 2; $darf.servermanager = $maxStufe -ge 3
    # Pro-Funktionen: ohne gueltige Lizenz gesperrt (in der Free-Version fehlen sie ganz)
    if ($pfad -match '^/api/(discord|discordbot|rootneustart|modsuche|benutzer|extern|rechner|fernzugang)$|^/api/spiel/modsuche$|^/api/fern/' -and -not (Test-Pro)) { Send-Text $ctx 402 "Diese Funktion gibt es in der Pro-Version."; return }
    if ($ctx.Request.HttpMethod -eq "POST") { Add-Aktion $ctx $(if ($script:ApiAktiv) { "$ich (API: $($script:ApiAktiv.name))" } else { $ich }) $pfad }
    if (Invoke-FunktionenApi $ctx $pfad $ich $darf) { return }
    if ($pfad -like "/api/spiel/*") { Invoke-SpielApi $ctx $pfad $ich $darf $q; return }
    if ($ctx.Request.Url.AbsolutePath -like "/fs25web*") { Set-DarfSpiel $darf "fs25"; if (-not ($darf.fs25 -and $darf.servermanager)) { Send-Text $ctx 403 "Dafür brauchst du die Rechte FS25 und Verwalten"; return }; Invoke-FsProxy $ctx $ich; return }
    switch -Regex ($pfad) {
        '^/api/ich$' { Send-Json $ctx @{ name = $ich; version = (Get-ManagerVersion); rechte = @($AlleRechte | Where-Object { $darf[$_] }); stufen = $($h0 = @{}; foreach ($g in $SpielRechte) { $h0[$g] = $darf["stufe:$g"] }; $h0); aus = @($SpielRechte | Where-Object { -not (Test-Modul $_) }); pro = [bool](Test-Pro); edition = $(if (Get-Command Invoke-LizenzApi -ErrorAction SilentlyContinue) { "pro" } else { "free" }); proLink = [string](Get-KonfigWert "ProLink" ""); pfade = @{ server = $ServerBasis; ark = $ArkBasis }; sprache = $(if ($Benutzer[$ich].sprache) { $Benutzer[$ich].sprache } else { Get-KonfigWert "StandardSprache" "en" }) }; return }
        '^/api/managerupdate$' {
            if (-not $darf.admin) { Send-Text $ctx 403 "Nur für Admins"; return }
            if ($ctx.Request.HttpMethod -eq "GET") { $neu = [string]$ctx.Request.QueryString["neu"] -eq "1"
                Send-Json $ctx @{ info = (Get-ManagerUpdate -Neu:$neu); status = (Get-ManagerUpdateStatus) }; return }
            $b = Read-Body $ctx
            if ([string]$b.aktion -ne "installieren") { Send-Text $ctx 400 "Unbekannte Aktion"; return }
            try { Send-Json $ctx @{ meldung = (Start-ManagerUpdate $ich) } } catch { Send-Text $ctx 400 $_.Exception.Message }; return }
        '^/api/sprache$' { $b = Read-Body $ctx; $sp = [string]$b.sprache; if ($sp -notin "de", "en") { Send-Text $ctx 400 "de oder en"; return }
            $e = $Benutzer[$ich]; if ($e -is [hashtable] -or $e -is [Collections.Specialized.OrderedDictionary]) { $e["sprache"] = $sp } else { $e | Add-Member -NotePropertyName sprache -NotePropertyValue $sp -Force }; Save-Benutzer; Send-Json $ctx @{ ok = $true }; return }
        '^/api/module$' {
            if ($ctx.Request.HttpMethod -eq "GET") { Send-Json $ctx @{ alle = $SpielRechte; an = @($SpielRechte | Where-Object { Test-Modul $_ }) }; return }
            if (-not $darf.admin) { Send-Text $ctx 403 "Nur für Admins"; return }
            $b = Read-Body $ctx; $an = @(@($b.an) | Where-Object { $SpielRechte -contains [string]$_ } | ForEach-Object { [string]$_ })
            if ($K.PSObject.Properties["Module"]) { $K.Module = $an } else { $K | Add-Member -NotePropertyName Module -NotePropertyValue $an }
            Save-Konfig; Write-Log "Module geaendert von ${ich}: an = $($an -join ', ')"; Send-Json $ctx @{ meldung = "Gespeichert" }; return }
        '^/api/logout$' {
            $c = $ctx.Request.Cookies["arkmon"]; if ($c) { $Sitzungen.Remove((Get-Hash $c.Value)); Save-Sitzungen }
            $ctx.Response.AddHeader("Set-Cookie", "arkmon=; Path=/; HttpOnly; SameSite=Strict; Max-Age=0$(Get-CookieZusatz $ctx)")
            Send-Json $ctx @{ ok = $true }; return }
        '^/api/passwort$' {
            $b = Read-Body $ctx; $e = $Benutzer[$ich]
            if (-not (Test-Passwort $e ([string]$b.alt))) { Send-Text $ctx 400 "Das alte Passwort stimmt nicht."; return }
            if (([string]$b.neu).Length -lt 8) { Send-Text $ctx 400 "Das neue Passwort muss mindestens 8 Zeichen haben."; return }
            Set-Passwort $e ([string]$b.neu); $e.startPw = $null; Save-Benutzer; Write-Log "Passwort geaendert: $ich"
            Send-Json $ctx @{ meldung = "Passwort geaendert." }; return }
        '^/api/umzug$' {
            if (-not ($darf.admin -and $darf.ark)) { Send-Text $ctx 403 "Nur für Admins"; return }
            $b = Read-Body $ctx; $name = [string]$b.server; $i = Get-ServerInfo $name; if (-not $i) { Send-Text $ctx 404 "Server nicht gefunden"; return }
            if (Get-ServerProzess $i.Exe) { Send-Text $ctx 409 "Bitte den Server zuerst stoppen"; return }
            try { if ($Verwaltet[$name]) { $Verwaltet[$name].soll = "aus"; Save-Verwaltung }; Send-Json $ctx @{ meldung = (Start-ServerUmzug "ark:$name" $name $i.Pfad ([string]$b.ziel) ([bool]$b.loeschen) $ich) } } catch { Send-Text $ctx 400 $_.Exception.Message }
            return }
        '^/api/serverentfernen$' {
            if (-not ($darf.admin -and $darf.ark)) { Send-Text $ctx 403 "Nur für Admins"; return }
            $b = Read-Body $ctx; $name = [string]$b.server; $i = Get-ServerInfo $name; if (-not $i) { Send-Text $ctx 404 "Server nicht gefunden"; return }
            if (Get-ServerProzess $i.Exe) { Send-Text $ctx 409 "Bitte den Server zuerst stoppen"; return }
            $eig = @(if (Test-Path -LiteralPath $EigeneServerDatei) { Get-Content -LiteralPath $EigeneServerDatei -Raw | ConvertFrom-Json } else { @() })
            if (@($eig | Where-Object { $_.Name -eq $name }).Count) { $eig = @($eig | Where-Object { $_.Name -ne $name }); (ConvertTo-Json -InputObject @($eig) -Depth 5) | Set-Content -LiteralPath $EigeneServerDatei -Encoding UTF8 }
            else { $weg = Join-Path $Daten "entfernte_server.json"; $wl = @(if (Test-Path -LiteralPath $weg) { Get-Content -LiteralPath $weg -Raw | ConvertFrom-Json } else { @() }); if ($wl -notcontains $name) { $wl += $name }; (ConvertTo-Json -InputObject @($wl)) | Set-Content -LiteralPath $weg -Encoding UTF8 }
            if ($Verwaltet.ContainsKey($name)) { $Verwaltet.Remove($name); Save-Verwaltung }
            Write-Log "ARK-Server entfernt: $name ($($i.Pfad)) von $ich - Dateien bleiben liegen"
            Send-Json $ctx @{ meldung = "$name ist aus dem Servermanager entfernt. Die Dateien in $($i.Pfad) sind unverändert." }; return }
        '^/api/dashboard$' {
            if ($ctx.Request.HttpMethod -eq "GET") { Send-Json $ctx @{ layout = $Dashboards[$ich] }; return }
            $b = Read-Body $ctx; $kacheln = @($b.kacheln | Select-Object -First 60)
            foreach ($k0 in $kacheln) { if ([string]$k0.typ -notmatch '^[a-z0-9_-]{2,30}$') { Send-Text $ctx 400 "Ungültige Kachel"; return } }
            $Dashboards[$ich] = @{ kacheln = $kacheln }
            $aus = @{}; foreach ($k1 in $Dashboards.Keys) { $aus[$k1] = $Dashboards[$k1] }
            (ConvertTo-Json -InputObject $aus -Depth 6 -Compress) | Set-Content -LiteralPath $DashboardDatei -Encoding UTF8
            Send-Json $ctx @{ ok = $true }; return }
        '^/api/arkspieler$' {
            # ARK-Spieler eines Servers: lesen (Recht spieler), kicken/bannen/entbannen per RCON (zusaetzlich Recht steuern). Fuer die App.
            if (-not ($darf.ark -and $darf.spieler)) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            if ($ctx.Request.HttpMethod -ne "POST") {
                $srv = [string]$q["server"]; if (-not $Status[$srv]) { Send-Text $ctx 404 "Server nicht gefunden"; return }
                Send-Json $ctx @{ online = @($Status[$srv].spieler) }; return }
            if (-not $darf.steuern) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            $b = Read-Body $ctx; $srv = [string]$b.server; $uid = [string]$b.userId
            $s = Get-ServerDefinitionen | Where-Object { $_.Name -eq $srv } | Select-Object -First 1
            if (-not $s) { Send-Text $ctx 404 "Server nicht gefunden"; return }
            if ($uid -notmatch '^[A-Za-z0-9_\-]{3,64}$') { Send-Text $ctx 400 "Ungültige Spieler-ID"; return }
            $cmd = switch ([string]$b.aktion) { "kick" { "KickPlayer $uid" } "ban" { "BanPlayer $uid" } "unban" { "UnbanPlayer $uid" } default { $null } }
            if (-not $cmd) { Send-Text $ctx 400 "Unbekannte Aktion"; return }
            try { $a = [string](Invoke-Rcon -Port $s.RconPort -Password $s.RconPw -Command $cmd -TimeoutMs 10000); Write-Log "ARK-Spieler $srv von ${ich}: $cmd"; Send-Json $ctx @{ meldung = $(if ($a.Trim()) { $a.Trim() } else { "erledigt" }) } }
            catch { Send-Text $ctx 400 "Geht nur, wenn der Server läuft ($($_.Exception.Message))" }
            return }
        '^/api/arkbefehl$' {
            # Beliebiger RCON-Befehl an einen ARK-Server (wie /api/spiel/befehl bei den anderen Spielen). Fuer die App.
            if (-not ($darf.ark -and $darf.servermanager -and $darf.steuern)) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            if ($ctx.Request.HttpMethod -ne "POST") { Send-Text $ctx 405 "POST erwartet"; return }
            $b = Read-Body $ctx; $srv = [string]$b.server; $cmd = ([string]$b.befehl).Trim().TrimStart('/')
            $s = Get-ServerDefinitionen | Where-Object { $_.Name -eq $srv } | Select-Object -First 1
            if (-not $s) { Send-Text $ctx 404 "Server nicht gefunden"; return }
            if (-not $cmd -or $cmd.Length -gt 500 -or $cmd -match '[\r\n]') { Send-Text $ctx 400 "Befehl fehlt oder ist ungültig"; return }
            Write-Log "ARK-Befehl $srv von ${ich}: $cmd"
            try { $a = [string](Invoke-Rcon -Port $s.RconPort -Password $s.RconPw -Command $cmd -TimeoutMs 15000); Send-Json $ctx @{ antwort = $a.Trim() } }
            catch { Send-Text $ctx 400 "Befehl nicht gesendet: $($_.Exception.Message)" }
            return }
        '^/api/(status|steuerung|serverdaten|alle|verwaltung|serverlog|gamelog|modsuche|mods|profil|backups|ini|neuerserver|serverimport|verlauf|spieler|sessions|nachricht)$' { if (-not $darf.ark) { Send-Text $ctx 403 "Keine Berechtigung für ARK"; return }; Set-DarfSpiel $darf "ark" }
        '^/api/(spieler|sessions)$' { if (-not $darf.spieler) { Send-Text $ctx 403 "Keine Berechtigung"; return } }
        '^/api/nachricht$' { if (-not $darf.nachricht) { Send-Text $ctx 403 "Keine Berechtigung"; return } }
        '^/api/steuerung$' { if (-not $darf.steuern) { Send-Text $ctx 403 "Keine Berechtigung"; return } }
        '^/api/serverdaten$' { if (-not $darf.servermanager) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            $vs = Get-VerwaltungsStatus
            Send-Json $ctx (@(Get-ServerEinstellungen | ForEach-Object { $_.verwaltung = $vs[$_.name]; $_ })); return }
        '^/api/gamelog$' {
            # Game-Log des Servers (servergamelog): Chat, Beitritte, Stammes-Logs. Enthaelt Spielernamen -> Recht "spieler".
            if (-not $darf.spieler) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            $srv = [string]$q["server"]; $pp = (Get-ServerListe) | Where-Object { $_.Name -eq $srv } | Select-Object -First 1
            if (-not $pp) { Send-Text $ctx 400 "Unbekannter Server"; return }
            $lf = Get-ChildItem -LiteralPath (Join-Path $pp.ServerPath "ShooterGame\Saved\Logs") -Filter "ServerGame.*.log" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
            if (-not $lf) { Send-Json $ctx @{ datei = $null; zeilen = @("Kein Game-Log gefunden. Ist im Profil 'servergamelog' an?") }; return }
            $z = @(Get-Content -LiteralPath $lf.FullName -Tail 300 -ErrorAction SilentlyContinue | ForEach-Object { "$_" })
            Send-Json $ctx @{ datei = $lf.Name; stand = $lf.LastWriteTime.ToString("s"); zeilen = [string[]]$z }; return }
        '^/api/serverlog$' {
            if (-not $darf.servermanager) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            $srv = [string]$q["server"]; $art = [string]$q["art"]
            $pp = (Get-ServerListe) | Where-Object { $_.Name -eq $srv } | Select-Object -First 1
            if (-not $pp) { Send-Text $ctx 400 "Unbekannter Server"; return }
            $zeilen = @()
            switch ($art) {
                "server" { $f = Join-Path $pp.ServerPath "ShooterGame\Saved\Logs\ShooterGame.log"; if (Test-Path -LiteralPath $f) { $zeilen = @(Get-Content -LiteralPath $f -Tail 300 -ErrorAction SilentlyContinue) } }
                "steamcmd" {
                    $f = Join-Path $Daten "update_$($srv -replace '[^A-Za-z0-9]', '_').txt"
                    $zeilen = if (Test-Path -LiteralPath $f) { @("SteamCMD-Ausgabe vom $((Get-Item -LiteralPath $f).LastWriteTime.ToString('dd.MM.yyyy HH:mm')):", "") + @(Get-Content -LiteralPath $f -Tail 200 -ErrorAction SilentlyContinue) } else { @("Für diesen Server gab es noch kein Update über den Monitor.") } }
                "absturz" {
                    $c = Get-ChildItem -LiteralPath (Join-Path $pp.ServerPath "ShooterGame\Saved\Crashes") -Directory -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
                    if ($c) { $lf = Get-ChildItem -LiteralPath $c.FullName -Filter *.log -ErrorAction SilentlyContinue | Select-Object -First 1
                        $zeilen = @("Absturz vom $($c.LastWriteTime.ToString('dd.MM.yyyy HH:mm')) ($($c.Name))", "") + $(if ($lf) { @(Get-Content -LiteralPath $lf.FullName -Tail 200) } else { @("(keine Logdatei im Absturzordner)") }) }
                    else { $zeilen = @("Keine Absturzberichte vorhanden.") } }
                default { $zeilen = @(Get-Content -LiteralPath $LogDatei -Tail 2000 -ErrorAction SilentlyContinue | Where-Object { $_ -match [regex]::Escape($srv) } | Select-Object -Last 200) }
            }
            # Get-Content liefert Strings mit Zusatzinfos (PSPath usw.) -> ConvertTo-Json wuerde riesig und langsam; deshalb in reine Strings wandeln
            Send-Json $ctx @{ zeilen = [string[]]@($zeilen | ForEach-Object { "$_" }) }; return }
        '^/api/profil$' {
            if (-not $darf.servermanager) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            $b = Read-Body $ctx; $srv = [string]$b.server
            if (-not $Verwaltet.ContainsKey($srv)) { Send-Text $ctx 400 "Bearbeiten geht nur bei Servern, die der Monitor verwaltet. Beim Manager-Server bitte im Manager ändern."; return }
            $pp = (Get-ServerListe) | Where-Object { $_.Name -eq $srv } | Select-Object -First 1
            Copy-ProfilZumMonitor $srv $pp.ServerPath
            $datei = Join-Path (Join-Path $ProfilBasis $srv) "serverProfil.json"; $sp = Get-Content -LiteralPath $datei -Raw | ConvertFrom-Json
            $geaendert = @()
            foreach ($e in $b.werte.PSObject.Properties) {
                $k0 = $e.Name; $prop = $sp.PSObject.Properties[$k0]
                if (-not $prop -or $k0 -match 'discord') { Send-Text $ctx 400 "Unbekanntes Feld: $k0"; return }
                $alt = $prop.Value
                $neu = if ($alt -is [bool]) { [bool]$e.Value } elseif ($alt -is [int] -or $alt -is [long]) { [int]$e.Value } elseif ($alt -is [double]) { [double]$e.Value } elseif ($null -eq $alt -or $alt -is [string]) { [string]$e.Value } else { Send-Text $ctx 400 "Feld $k0 kann man hier nicht ändern"; return }
                if ("$alt" -ne "$neu") { $prop.Value = $neu; $geaendert += "$k0=$neu" }
            }
            if ($geaendert.Count) { Save-JsonDatei $datei $sp; Write-Log "Profil $srv geaendert von ${ich}: $($geaendert -join '; ')" }
            Send-Json $ctx @{ meldung = if ($geaendert.Count) { "$($geaendert.Count) Einstellung(en) gespeichert. Gilt beim nächsten Start." } else { "Keine Änderungen" } }; return }
        '^/api/mods$' {
            if (-not $darf.servermanager) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            $b = Read-Body $ctx; $srv = [string]$b.server; $id = [string]$b.id
            if (-not $Verwaltet.ContainsKey($srv) -and [string]$b.aktion -ne "sync") { Send-Text $ctx 400 "Mods ändern geht nur bei Servern, die der Monitor verwaltet. Beim Manager-Server bitte im Manager ändern."; return }
            $pp = (Get-ServerListe) | Where-Object { $_.Name -eq $srv } | Select-Object -First 1
            if ($Verwaltet.ContainsKey($srv)) { Copy-ProfilZumMonitor $srv $pp.ServerPath }
            $datei = Join-Path (Get-ProfilOrdner $srv $pp.ServerPath) "modInfos.json"
            $liste = New-Object System.Collections.ArrayList; if (Test-Path -LiteralPath $datei) { foreach ($m in @((Get-Content -LiteralPath $datei -Raw | ConvertFrom-Json))) { if ($m) { [void]$liste.Add($m) } } }
            $idx = -1; for ($i = 0; $i -lt $liste.Count; $i++) { if ([string]$liste[$i].ProjectId -eq $id) { $idx = $i } }
            switch ([string]$b.aktion) {
                "hinzufuegen" {
                    if ($idx -ge 0) { $liste[$idx].IsSelected = $true; break }
                    if ($id -notmatch '^\d{3,9}$') { Send-Text $ctx 400 "Ungültige Mod-ID"; return }
                    try { $m = (Invoke-RestMethod "https://api.curseforge.com/v1/mods/$id" -Headers @{ "x-api-key" = [string]$K.CurseForgeKey } -TimeoutSec 15).data } catch { Send-Text $ctx 404 "Mod $id nicht gefunden"; return }
                    if ([int]$m.gameId -ne 83374) { Send-Text $ctx 400 "Mod $id ist keine ARK: Survival Ascended Mod"; return }
                    [void]$liste.Add([pscustomobject][ordered]@{ IsSelected = $true; IsPassiveMod = $false; IsDevMod = $false; ShowModId = $true; IsRecentMod = $false; IsFeatured = $false
                        ModName = [string]$m.name; ProjectId = [string]$m.id; DownloadUrl = $null; Summary = $m.summary; ImageUrl = $m.logo.thumbnailUrl; Url = $m.links.websiteUrl
                        AuthorName = (@($m.authors | ForEach-Object name) -join ", "); AuthorId = $null; AuthorUrl = $null; Authors = @(); GameId = 83374; FileId = $m.mainFileId; FileName = $null
                        Rating = $null; DownloadCount = [long]$m.downloadCount; FormattedDownloadCount = ""; LastUpdated = ([datetime]$m.dateModified).ToString("s"); FormattedLastUpdated = ""; LastUpdatedColor = $null }) }
                "aktiv" { if ($idx -lt 0) { Send-Text $ctx 404 "Mod nicht in der Liste"; return }; $liste[$idx].IsSelected = [bool]$b.aktiv }
                "entfernen" { if ($idx -lt 0) { Send-Text $ctx 404 "Mod nicht in der Liste"; return }; $liste.RemoveAt($idx) }
                "hoch" { if ($idx -gt 0) { $x = $liste[$idx]; $liste.RemoveAt($idx); $liste.Insert($idx - 1, $x) } }
                "oben" { if ($idx -gt 0) { $x = $liste[$idx]; $liste.RemoveAt($idx); $liste.Insert(0, $x) } }
                "unten" { if ($idx -ge 0) { $x = $liste[$idx]; $liste.RemoveAt($idx); [void]$liste.Add($x) } }
                "passiv" { if ($idx -lt 0) { Send-Text $ctx 404 "Mod nicht in der Liste"; return }; $liste[$idx].IsPassiveMod = [bool]$b.wert }
                "dev" { if ($idx -lt 0) { Send-Text $ctx 404 "Mod nicht in der Liste"; return }; $liste[$idx].IsDevMod = [bool]$b.wert }
                "alleaktiv" { foreach ($m in $liste) { $m.IsSelected = [bool]$b.wert } }
                "manuell" {
                    # Format wie im Manager: ModName,ModID,URL;ModName,ModID,URL
                    $neuZahl = 0
                    foreach ($teil in ([string]$b.text -split ';')) {
                        $f0 = @($teil -split ',' | ForEach-Object { $_.Trim() }); $mid = @($f0 | Where-Object { $_ -match '^\d{3,9}$' } | Select-Object -First 1)
                        if (-not $mid) { continue }; $mid = [string]$mid[0]
                        if (@($liste | Where-Object { [string]$_.ProjectId -eq $mid }).Count) { continue }
                        $mname = if ($f0[0] -and $f0[0] -ne $mid) { $f0[0] } else { "Mod $mid" }; $murl = @($f0 | Where-Object { $_ -like "http*" } | Select-Object -First 1)
                        [void]$liste.Add([pscustomobject][ordered]@{ IsSelected = $true; IsPassiveMod = $false; IsDevMod = $false; ShowModId = $true; IsRecentMod = $false; IsFeatured = $false
                            ModName = $mname; ProjectId = $mid; DownloadUrl = $(if ($murl) { [string]$murl[0] }); Summary = $null; ImageUrl = $null; Url = $null; AuthorName = ""; AuthorId = $null; AuthorUrl = $null; Authors = @()
                            GameId = 83374; FileId = $null; FileName = $null; Rating = $null; DownloadCount = 0; FormattedDownloadCount = ""; LastUpdated = $null; FormattedLastUpdated = ""; LastUpdatedColor = $null }); $neuZahl++
                    }
                    if (-not $neuZahl) { Send-Text $ctx 400 "Keine neuen Mods gefunden (Format: ModName,ModID,URL;...)"; return }
                }
                "daten" {
                    # Namen, Autor, Datum und Download-Link von CurseForge aktualisieren (eine Sammelanfrage)
                    $ids = @($liste | ForEach-Object { [int]$_.ProjectId }); if (-not $ids.Count) { break }
                    try { $cf = (Invoke-RestMethod "https://api.curseforge.com/v1/mods" -Method Post -Headers @{ "x-api-key" = [string]$K.CurseForgeKey } -ContentType "application/json" -Body (ConvertTo-Json @{ modIds = $ids } -Compress) -TimeoutSec 30).data }
                    catch { Send-Text $ctx 502 "CurseForge: $($_.Exception.Message)"; return }
                    foreach ($m in $liste) { $d = $cf | Where-Object { [string]$_.id -eq [string]$m.ProjectId } | Select-Object -First 1; if (-not $d) { continue }
                        $m.ModName = [string]$d.name; $m.AuthorName = (@($d.authors | ForEach-Object name) -join ", "); $m.LastUpdated = ([datetime]$d.dateModified).ToString("s"); $m.FileId = $d.mainFileId
                        $slug = [string]$d.slug; if ($slug -and $d.mainFileId) { $m.DownloadUrl = "https://www.curseforge.com/ark-survival-ascended/mods/$slug/download/$($d.mainFileId)" } }
                }
                "sync" {
                    # Mod-Liste dieses Servers auf andere (vom Monitor verwaltete) Server uebertragen
                    $ziele = @($b.ziele | ForEach-Object { [string]$_ } | Where-Object { $_ -ne $srv })
                    $fehler = @($ziele | Where-Object { -not $Verwaltet.ContainsKey($_) }); if ($fehler.Count) { Send-Text $ctx 400 "Nur auf Server, die der Monitor verwaltet: $($fehler -join ', ') geht nicht"; return }
                    foreach ($z in $ziele) { $zp = (Get-ServerListe) | Where-Object { $_.Name -eq $z } | Select-Object -First 1; Copy-ProfilZumMonitor $z $zp.ServerPath
                        Save-JsonDatei (Join-Path (Join-Path $ProfilBasis $z) "modInfos.json") @($liste.ToArray()) }
                    Write-Log "Mods von $srv uebertragen auf $($ziele -join ', ') (von $ich)"
                    Send-Json $ctx @{ meldung = "Mod-Liste von $srv auf $($ziele -join ', ') übertragen. Gilt beim nächsten Start." }; return
                }
                "runter" { if ($idx -ge 0 -and $idx -lt $liste.Count - 1) { $x = $liste[$idx]; $liste.RemoveAt($idx); $liste.Insert($idx + 1, $x) } }
                default { Send-Text $ctx 400 "Unbekannte Aktion"; return }
            }
            Save-JsonDatei $datei @($liste.ToArray()); Write-Log "Mods $srv geaendert von ${ich}: $($b.aktion) $id"
            Send-Json $ctx @{ meldung = "Mods gespeichert. Gilt beim nächsten Start." }; return }
        '^/api/serverimport$' {
            if (-not $darf.admin) { Send-Text $ctx 403 "Nur für Admins"; return }
            if ($ctx.Request.HttpMethod -eq "GET") {
                try { Send-Json $ctx @{ server = @(Find-ArkImport ([string]$q["pfad"]).Trim()) } } catch { Send-Text $ctx 400 $_.Exception.Message }; return }
            $b = Read-Body $ctx; $erg = @()
            foreach ($s in @($b.server)) { try { $erg += Import-ArkServer $s.name $s.pfad $ich } catch { $erg += "Fehler: $($_.Exception.Message)" } }
            Send-Json $ctx @{ ergebnis = $erg }; return }
        '^/api/neuerserver$' {
            if (-not $darf.admin) { Send-Text $ctx 403 "Nur für Admins"; return }
            $liste = @(Get-ServerListe); $alleProfile = @($liste | ForEach-Object { $pf = Join-Path (Get-ProfilOrdner $_.Name $_.ServerPath) "serverProfil.json"; if (Test-Path -LiteralPath $pf) { Get-Content -LiteralPath $pf -Raw | ConvertFrom-Json } })
            $belegt = @($alleProfile | ForEach-Object { [int]$_.ServerPort; [int]$_.RCONPort })
            if ($ctx.Request.HttpMethod -eq "GET") {   # Vorschlag fuer das Formular
                $port = (7800..7940 | Where-Object { $_ % 10 -eq 0 -and $belegt -notcontains $_ -and $belegt -notcontains (27000 + $_ - 7800) } | Select-Object -First 1)
                Send-Json $ctx @{ port = $port; rcon = $(if ($port) { 27000 + $port - 7800 }); basis = $(if ($liste.Count) { Split-Path ($liste | Select-Object -First 1).ServerPath } else { $ArkBasis }); vorlagen = @(@("(Standard)") + @($liste | ForEach-Object Name | Sort-Object)) }; return
            }
            $b = Read-Body $ctx; $name = ([string]$b.name).Trim(); $vorlage = [string]$b.vorlage; $map = [string]$b.map
            if ($name -notmatch '^[A-Za-z0-9 _\-]{2,30}$') { Send-Text $ctx 400 "Name: 2 bis 30 Zeichen, Buchstaben, Zahlen, Leerzeichen, _ und -"; return }
            if (@($liste | ForEach-Object Name) -contains $name) { Send-Text $ctx 409 "Einen Server mit diesem Namen gibt es schon"; return }
            $port = [int]$b.port; $rcon = [int]$b.rcon
            if ($port -lt 1024 -or $port -gt 65000 -or $rcon -lt 1024 -or $rcon -gt 65000) { Send-Text $ctx 400 "Ports ungültig"; return }
            if ($belegt -contains $port -or $belegt -contains $rcon) { Send-Text $ctx 409 "Port $port oder RCON-Port $rcon ist schon belegt"; return }
            $pfad = [string]$b.pfad; if (-not $pfad) { Send-Text $ctx 400 "Pfad fehlt"; return }
            if ((Test-Path -LiteralPath $pfad) -and @(Get-ChildItem -LiteralPath $pfad -Force -ErrorAction SilentlyContinue).Count) { Send-Text $ctx 409 "Der Ordner $pfad existiert schon und ist nicht leer"; return }
            $StdVorlage = Join-Path $Basis "vorlagen\ark"
            if ($vorlage -eq "(Standard)" -or -not $vorlage) { $vp = $null; $vOrdner = $StdVorlage }
            else { $vp = $liste | Where-Object { $_.Name -eq $vorlage } | Select-Object -First 1; if (-not $vp) { Send-Text $ctx 400 "Vorlage-Server fehlt"; return }; $vOrdner = Get-ProfilOrdner $vp.Name $vp.ServerPath }
            try {
                New-Item -ItemType Directory -Force -Path (Join-Path $pfad "Profile"), (Join-Path $pfad "ShooterGame\Saved\Config\WindowsServer") | Out-Null
                # SteamCMD wie beim Manager in den Serverordner kopieren (zentrale Kopie wird beim ersten Mal geladen)
                Confirm-SteamCmd
                $scQuelle = Split-Path $SteamCmdPfad
                $null = & robocopy $scQuelle (Join-Path $pfad "steamcmd") /E /XF *.old /XD steamapps /NFL /NDL /NJH /NJS /NP
                # Profil von der Vorlage, angepasst
                $sp = Get-Content -LiteralPath (Join-Path $vOrdner "serverProfil.json") -Raw | ConvertFrom-Json
                $mapDatei = if ($map -eq "BobsMissions") { "BobsMissions_WP.ark" } elseif ($map -like "*_WP") { "$map.ark" } else { "${map}_WP.ark" }
                $sp.MapFolder = $map; $sp.MapFile = $mapDatei; $sp.ServerPort = "$port"; $sp.RCONPort = "$rcon"
                if ($b.maxSpieler) { $sp.MaxPlayers = "$([int]$b.maxSpieler)" }
                $sp.BackupPath = if ([string]$sp.BackupPath) { Join-Path (Split-Path ([string]$sp.BackupPath)) $name } else { Join-Path (Join-Path $BackupBasis "ARK") $name }
                $sp.ServerVersion = ""; $sp.AutoStartServer = $false
                $json = ConvertTo-Json -InputObject $sp -Depth 8
                New-Item -ItemType Directory -Force -Path (Join-Path $ProfilBasis $name) | Out-Null
                $json | Set-Content -LiteralPath (Join-Path (Join-Path $ProfilBasis $name) "serverProfil.json") -Encoding UTF8
                $modQ = Join-Path $vOrdner "modInfos.json"; $modsText = if ($b.modsUebernehmen -and (Test-Path -LiteralPath $modQ)) { Get-Content -LiteralPath $modQ -Raw } else { "[]" }
                foreach ($z in @(Join-Path (Join-Path $ProfilBasis $name) "modInfos.json")) { $modsText | Set-Content -LiteralPath $z -Encoding UTF8 }
                # INI von der Vorlage, Sitzungsname und Ports anpassen
                $vIni = if ($vp) { Join-Path $vp.ServerPath "ShooterGame\Saved\Config\WindowsServer" } else { $StdVorlage }; $zIni = Join-Path $pfad "ShooterGame\Saved\Config\WindowsServer"
                foreach ($f in "GameUserSettings.ini", "Game.ini") { if (Test-Path -LiteralPath (Join-Path $vIni $f)) { Copy-Item -LiteralPath (Join-Path $vIni $f) -Destination $zIni -Force; Set-ItemProperty -LiteralPath (Join-Path $zIni $f) -Name IsReadOnly -Value $false } }
                $gus = Join-Path $zIni "GameUserSettings.ini"
                if (Test-Path -LiteralPath $gus) {
                    $sitzung = if ([string]$b.sitzung) { [string]$b.sitzung } else { "Nightwish $name" }
                    $ini = (Get-Content -LiteralPath $gus) | ForEach-Object { if ($_ -match '^SessionName=') { "SessionName=$sitzung" } elseif ($_ -match '^Port=') { "Port=$port" } elseif ($_ -match '^RCONPort=') { "RCONPort=$rcon" } elseif ($_ -match '^ServerAdminPassword=\s*$') { "ServerAdminPassword=" + (-join ((New-Zufall 18) | ForEach-Object { "abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789"[$_ % 55] })) } else { $_ } }
                    $ini | Set-Content -LiteralPath $gus -Encoding UTF8
                }
                # in die eigene Serverliste + vom Monitor verwaltet
                $eigene = @(); if (Test-Path -LiteralPath $EigeneServerDatei) { $eigene = @((Get-Content -LiteralPath $EigeneServerDatei -Raw | ConvertFrom-Json) | Where-Object { $_ }) }
                $eigene += [pscustomobject]@{ Name = $name; ServerPath = $pfad; IsSelected = $false }
                (ConvertTo-Json -InputObject @($eigene) -Depth 3) | Set-Content -LiteralPath $EigeneServerDatei -Encoding UTF8
                $Verwaltet[$name] = @{ soll = "aus"; phase = ""; neustarts = (New-Object System.Collections.Generic.List[datetime]); meldung = "Wird installiert (SteamCMD lädt rund 12 GB)" }; Save-Verwaltung
                Write-Log "Neuer Server $name angelegt von ${ich}: $pfad, Map $map, Port $port, RCON $rcon, Vorlage $vorlage"
                [void](Request-EigenesUpdate $name 0 "Neuinstallation")
                Send-Json $ctx @{ meldung = "Server $name angelegt. SteamCMD installiert ihn jetzt (rund 12 GB). Den Fortschritt siehst du beim Server unter Server Controls und im SteamCMD-Log." }
            } catch { Write-Log "Neuer Server $name fehlgeschlagen: $($_.Exception.Message)"; Send-Text $ctx 500 "Fehler beim Anlegen: $($_.Exception.Message)" }
            return }
        '^/api/backups$' {
            # Backups auflisten (GET), wiederherstellen oder loeschen (POST) - wie "World Backup Management" / "Restore Configuration Backups" im Manager
            if (-not $darf.servermanager) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            $b = if ($ctx.Request.HttpMethod -eq "POST") { Read-Body $ctx } else { $null }
            $srv = if ($b) { [string]$b.server } else { [string]$q["server"] }; $art = if ($b) { [string]$b.art } else { [string]$q["art"] }
            $pp = (Get-ServerListe) | Where-Object { $_.Name -eq $srv } | Select-Object -First 1
            if (-not $pp -or @("welt", "config", "profil") -notcontains $art) { Send-Text $ctx 400 "Unbekannter Server oder Art"; return }
            $i = Get-ServerInfo $srv; $sp = $i.Profil
            if ($art -eq "welt") {
                $ordner = if ([string]$sp.BackupPath) { [string]$sp.BackupPath } else { Join-Path $pp.ServerPath "Backups" }
                $mapName = [IO.Path]::GetFileNameWithoutExtension([string]$sp.MapFile); $muster = "${mapName}_*.zip"
                $ziel = Join-Path $pp.ServerPath "ShooterGame\Saved\SavedArks\$($sp.MapFolder)"
            } elseif ($art -eq "profil") {
                $ordner = Get-ProfilBackupOrdner $i; $muster = "*.zip"
                $ziel = Join-Path $pp.ServerPath "ShooterGame\Saved\SavedArks\$($sp.MapFolder)"
            } else {
                $ordner = if ([string]$sp.ConfigBackupFolder) { [string]$sp.ConfigBackupFolder } else { Join-Path $pp.ServerPath "ConfigBackups" }
                $muster = "*.zip"; $ziel = Join-Path $pp.ServerPath "ShooterGame\Saved\Config\WindowsServer"
            }
            $dateien = @(Get-ChildItem -LiteralPath $ordner -Filter $muster -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
            if (-not $b) {
                Send-Json $ctx @{ ordner = $ordner; ziel = $ziel; liste = @($dateien | Select-Object -First 500 | ForEach-Object {
                    $e = @{ name = $_.Name; zeit = $_.LastWriteTime.ToString("s"); mb = [math]::Round($_.Length / 1MB, 2) }
                    if ($art -eq "profil" -and $_.BaseName -match '^(connect|disconnect)-(\d{14})-(.+)-([0-9a-f]{32})$') { $e.status = $Matches[1]; $e.spieler = $Matches[3]; $e.id = $Matches[4] }
                    $e }) }; return
            }
            $datei = [string]$b.datei; $f = $dateien | Where-Object { $_.Name -eq $datei } | Select-Object -First 1
            if (-not $f) { Send-Text $ctx 404 "Backup nicht gefunden"; return }
            switch ([string]$b.aktion) {
                "loeschen" { Remove-Item -LiteralPath $f.FullName -Force; Write-Log "Backup geloescht: $srv $art $datei (von $ich)"; Send-Json $ctx @{ meldung = "$datei gelöscht" }; return }
                "wiederherstellen" {
                    if ($art -ne "config" -and (Get-ServerProzess $i.Exe)) { Send-Text $ctx 409 "Bitte den Server zuerst stoppen. Ein Welt-Backup kann nur bei gestopptem Server zurückgespielt werden."; return }
                    if ($Verwaltet.ContainsKey($srv) -and $Verwaltet[$srv].phase) { Send-Text $ctx 409 "Der Server startet, stoppt oder wird gerade aktualisiert"; return }
                    Add-Type -AssemblyName System.IO.Compression.FileSystem
                    # Sicherung des aktuellen Stands, damit man das Zurueckspielen rueckgaengig machen kann
                    $stamp = (Get-Date).ToString("yyyy-MM-dd_HH-mm-ss")
                    $sicher = if ($art -ne "config") { Join-Path (Split-Path $ziel) "_vor_Wiederherstellung_$stamp\$($sp.MapFolder)" } else { Join-Path $ziel "_vor_Wiederherstellung_$stamp" }
                    New-Item -ItemType Directory -Force -Path $sicher | Out-Null
                    Get-ChildItem -LiteralPath $ziel -File -ErrorAction SilentlyContinue | Where-Object { ($art -eq "welt") -or ($art -eq "config" -and $_.Extension -eq ".ini") -or ($art -eq "profil" -and $_.Extension -in ".arkprofile", ".profilebak") } | Copy-Item -Destination $sicher -Force
                    $zip = [IO.Compression.ZipFile]::OpenRead($f.FullName); $n = 0
                    try {
                        foreach ($e in $zip.Entries) {
                            if (-not $e.Name -or $e.FullName -match '\.\.') { continue }
                            if ($art -eq "config" -and $e.Name -notlike "*.ini") { continue }
                            if ($art -eq "profil" -and $e.Name -notlike "*.arkprofile") { continue }
                            $zf = Join-Path $ziel $e.Name; $nurLesen = (Test-Path -LiteralPath $zf) -and (Get-Item -LiteralPath $zf).IsReadOnly
                            if ($nurLesen) { Set-ItemProperty -LiteralPath $zf -Name IsReadOnly -Value $false }   # INIs sind teils schreibgeschuetzt
                            [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $zf, $true); $n++
                            if ($nurLesen) { Set-ItemProperty -LiteralPath $zf -Name IsReadOnly -Value $true }
                        }
                    } finally { $zip.Dispose() }
                    Write-Log "Backup wiederhergestellt: $srv $art $datei ($n Dateien, vorheriger Stand in $sicher) von $ich"
                    Send-Json $ctx @{ meldung = "$datei zurückgespielt ($n Dateien). Der vorherige Stand liegt in $sicher." }; return }
                default { Send-Text $ctx 400 "Unbekannte Aktion"; return }
            } }
        '^/api/ini$' {
            # INI-Editor (GameUserSettings.ini / Game.ini). Speichern nur bei gestopptem Server, weil ARK die GameUserSettings.ini beim Beenden ueberschreibt.
            if (-not $darf.servermanager) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            $b = if ($ctx.Request.HttpMethod -eq "POST") { Read-Body $ctx } else { $null }
            $srv = if ($b) { [string]$b.server } else { [string]$q["server"] }; $art = if ($b) { [string]$b.datei } else { [string]$q["datei"] }
            $pp = (Get-ServerListe) | Where-Object { $_.Name -eq $srv } | Select-Object -First 1
            $name = @{ gus = "GameUserSettings.ini"; game = "Game.ini" }[$art]
            if (-not $pp -or -not $name) { Send-Text $ctx 400 "Unbekannter Server oder Datei"; return }
            $ordner = Join-Path $pp.ServerPath "ShooterGame\Saved\Config\WindowsServer"; $f = Join-Path $ordner $name
            $i = Get-ServerInfo $srv; $laeuft = [bool]($i -and (Get-ServerProzess $i.Exe))
            if (-not $b) {
                $text = if (Test-Path -LiteralPath $f) { [IO.File]::ReadAllText($f) } else { "" }
                Send-Json $ctx @{ text = $text; pfad = $f; laeuft = $laeuft; schreibgeschuetzt = [bool]((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).IsReadOnly); verwaltet = $Verwaltet.ContainsKey($srv) }; return
            }
            if ($laeuft) { Send-Text $ctx 409 "Bitte den Server zuerst stoppen. ARK überschreibt die INI-Dateien beim Beenden."; return }
            $neu = [string]$b.text; if ($neu.Length -lt 10) { Send-Text $ctx 400 "Der Inhalt ist leer"; return }
            New-Item -ItemType Directory -Force -Path $ordner | Out-Null
            $bom = $false; $nurLesen = $false
            if (Test-Path -LiteralPath $f) {
                $kopf = [IO.File]::ReadAllBytes($f) | Select-Object -First 3; $bom = ($kopf.Count -eq 3 -and $kopf[0] -eq 239 -and $kopf[1] -eq 187 -and $kopf[2] -eq 191)
                $nurLesen = (Get-Item -LiteralPath $f).IsReadOnly
                $verlauf = Join-Path $ordner "_ini_verlauf"; New-Item -ItemType Directory -Force -Path $verlauf | Out-Null
                Copy-Item -LiteralPath $f -Destination (Join-Path $verlauf ("{0}_{1:yyyy-MM-dd_HH-mm-ss}.ini" -f [IO.Path]::GetFileNameWithoutExtension($name), (Get-Date))) -Force
                Get-ChildItem -LiteralPath $verlauf -Filter "$([IO.Path]::GetFileNameWithoutExtension($name))_*.ini" | Sort-Object LastWriteTime -Descending | Select-Object -Skip 30 | Remove-Item -Force
                if ($nurLesen) { Set-ItemProperty -LiteralPath $f -Name IsReadOnly -Value $false }
            }
            $neu = ($neu -replace "`r?`n", "`r`n")
            [IO.File]::WriteAllText($f, $neu, (New-Object Text.UTF8Encoding $bom))
            if ($nurLesen) { Set-ItemProperty -LiteralPath $f -Name IsReadOnly -Value $true }
            Write-Log "INI geaendert: $srv $name von $ich ($($neu.Length) Zeichen)"
            Send-Json $ctx @{ meldung = "$name gespeichert. Die alte Fassung liegt in _ini_verlauf. Gilt beim nächsten Start." }; return }
        '^/api/alle$' {
            if (-not $darf.steuern) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            $b = Read-Body $ctx; $aktion = [string]$b.aktion
            if (@("start", "stop", "update", "saveworld") -notcontains $aktion) { Send-Text $ctx 400 "Unbekannte Aktion"; return }
            Write-Log "Steuerung alle: $aktion (von $ich, $(Get-ClientIp $ctx))"
            $erg = @()
            foreach ($pp in ((Get-ServerListe) | Sort-Object Name)) {
                $n = $pp.Name; if ($K.Auslassen -contains $n -and -not $Verwaltet.ContainsKey($n)) { continue }
                try {
                    if ($Verwaltet.ContainsKey($n)) {
                        $erg += "${n}: " + $(switch ($aktion) { "start" { Start-EigenerServer $n "alle starten, von $ich" } "stop" { Request-EigenerStopp $n 5 "alle stoppen, von $ich" }
                            "saveworld" { $i = Get-ServerInfo $n; [void](Invoke-Rcon -Port $i.RconPort -Password $i.RconPw -Command "SaveWorld" -TimeoutMs 30000); "gespeichert" } "update" { Request-EigenesUpdate $n 10 "alle updaten, von $ich" } default { "?" } })
                    }
                } catch { $erg += "${n}: Fehler - $($_.Exception.Message)" }
            }
            Send-Json $ctx @{ ergebnis = $erg }; return }
        '^/api/verwaltung$' {
            if (-not $darf.servermanager) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            $b = Read-Body $ctx; $srv = [string]$b.server
            if (@((Get-ServerListe) | ForEach-Object Name) -notcontains $srv) { Send-Text $ctx 400 "Unbekannter Server"; return }
            if ($null -ne $b.haenger) {
                if (-not $Verwaltet.ContainsKey($srv)) { Send-Text $ctx 400 "Erst 'Vom Monitor verwaltet' einschalten"; return }
                $hm = [int]$b.haenger; if ($hm -lt 2 -or $hm -gt 60) { Send-Text $ctx 400 "Hänger-Zeit: 2 bis 60 Minuten"; return }
                $Verwaltet[$srv].haenger = $hm; Save-Verwaltung; Write-Log "Haenger-Zeit $srv = $hm min (von $ich)"
                Send-Json $ctx @{ meldung = "Hänger-Erkennung: Neustart nach $hm Minuten ohne Antwort" }; return
            }
            if ($null -ne $b.kerne) {   # nur CPU-Kerne aendern
                if (-not $Verwaltet.ContainsKey($srv)) { Send-Text $ctx 400 "Erst 'Vom Monitor verwaltet' einschalten"; return }
                try { [void](ConvertTo-KernMaske ([string]$b.kerne)) } catch { Send-Text $ctx 400 $_.Exception.Message; return }
                $Verwaltet[$srv].kerne = ([string]$b.kerne).Trim(); Save-Verwaltung
                $pr = Get-ServerProzess (Get-ServerInfo $srv).Exe
                if ($pr) { try { Set-ServerKerne $srv $pr.ProcessId } catch { Send-Text $ctx 500 "Gespeichert, aber nicht anwendbar: $($_.Exception.Message)"; return } }
                Write-Log "CPU-Kerne $srv = '$($Verwaltet[$srv].kerne)' (von $ich)"
                $zusatz = if ($pr) { " und sofort angewendet" } else { "" }
                Send-Json $ctx @{ meldung = "CPU-Kerne gespeichert$zusatz" }; return
            }
            if ($false) {
                if (-not $Verwaltet.ContainsKey($srv)) {
                    $laeuft = [bool](Get-ServerProzess (Get-ServerInfo $srv).Exe)
                    $Verwaltet[$srv] = @{ soll = $(if ($laeuft) { "an" } else { "aus" }); phase = ""; neustarts = (New-Object System.Collections.Generic.List[datetime]); meldung = "" }
                    $pp0 = (Get-ServerListe) | Where-Object { $_.Name -eq $srv } | Select-Object -First 1
                    $eigeneListe = @(if (Test-Path -LiteralPath $EigeneServerDatei) { (Get-Content -LiteralPath $EigeneServerDatei -Raw | ConvertFrom-Json) | ForEach-Object Name })
                    Copy-ProfilZumMonitor $srv $pp0.ServerPath -neu:($eigeneListe -notcontains $srv) }
            } else {
                if ($Verwaltet.ContainsKey($srv) -and $Verwaltet[$srv].phase) { Send-Text $ctx 400 "Server startet oder stoppt gerade, bitte kurz warten"; return }
                $Verwaltet.Remove($srv)
            }
            Save-Verwaltung; Write-Log "Verwaltung: $srv vom Monitor verwaltet = $([bool]$b.an) (von $ich)"
            Send-Json $ctx @{ ok = $true }; return }
    }
    switch -Regex ($pfad) {
        '^/api/system$' { if (-not $System) { Update-System }; $System.verlauf = $SysVerlauf.ToArray(); Send-Json $ctx $System; return }
        '^/api/steuerung$' {
            if ($ctx.Request.HttpMethod -ne "POST") { Send-Antwort $ctx 405 "text/plain" "POST erwartet"; return }
            $body = Read-Body $ctx
            $aktion = ([string]$body.aktion).ToLower(); $srv = [string]$body.server
            if ($ErlaubteAktionen -notcontains $aktion) { Send-Antwort $ctx 400 "text/plain; charset=utf-8" "Unbekannte Aktion"; return }
            if (@((Get-ServerListe) | ForEach-Object Name) -notcontains $srv) { Send-Antwort $ctx 400 "text/plain; charset=utf-8" "Unbekannter Server"; return }
            Write-Log "Steuerung: $aktion $srv (von $ich, $(Get-ClientIp $ctx))"
            if ($Verwaltet.ContainsKey($srv)) {   # vom Monitor verwaltet -> nicht an den Manager geben
                try {
                    $i = Get-ServerInfo $srv
                    $text = switch ($aktion) {
                        "start" { Start-EigenerServer $srv "von $ich" }
                        "stop" { $min = if ($null -ne $body.minuten) { [math]::Max(0, [math]::Min(30, [int]$body.minuten)) } else { 5 }; Request-EigenerStopp $srv $min "von $ich" }
                        "saveworld" { [void](Invoke-Rcon -Port $i.RconPort -Password $i.RconPw -Command "SaveWorld" -TimeoutMs 30000); "Welt gespeichert" }
                        "destroy" { [void](Invoke-Rcon -Port $i.RconPort -Password $i.RconPw -Command "DestroyWildDinos" -TimeoutMs 30000); "Wilddinos gelöscht" }
                        "kill" { $pr = Get-ServerProzess $i.Exe; $Verwaltet[$srv].soll = "aus"; $Verwaltet[$srv].phase = ""; Save-Verwaltung
                            if ($pr) { Stop-Process -Id $pr.ProcessId -Force; Write-Log "Kill: $srv (von $ich)"; "hart beendet (ohne Speichern)" } else { "lief nicht" } }
                        "restart" { $min = if ($null -ne $body.minuten) { [math]::Max(0, [math]::Min(30, [int]$body.minuten)) } else { 5 }
                            $txt = Request-EigenerStopp $srv $min "Neustart von $ich"
                            if ($txt -eq "war schon aus") { Start-EigenerServer $srv "Neustart von $ich" } else { $Verwaltet[$srv].danachStart = $true; "Neustart: $txt" } }
                        "update" { $min = if ($null -ne $body.minuten) { [math]::Max(0, [math]::Min(30, [int]$body.minuten)) } else { 10 }; Request-EigenesUpdate $srv $min "von $ich" }
                        "updatecheck" { Start-VersionsPruefung; "Versionsprüfung bei Steam gestartet" }
                        "backup" { Request-Backup "welt" $srv "von $ich" }
                        "configbackup" { Request-Backup "config" $srv "von $ich" }
                        "validate" { $min = if ($null -ne $body.minuten) { [math]::Max(0, [math]::Min(30, [int]$body.minuten)) } else { 10 }; (Request-EigenesUpdate $srv $min "Dateiprüfung von $ich" -pruefen) -replace "^Update", "Dateiprüfung" }
                        default { throw "Unbekannte Aktion" }
                    }
                    Send-Json $ctx @{ meldung = "Monitor: $text" }
                } catch { Write-Log "Steuerung (Monitor) fehlgeschlagen: $($_.Exception.Message)"; Send-Text $ctx 400 "Monitor: $($_.Exception.Message)" }
                return
            }
            Send-Text $ctx 400 "Server wird nicht verwaltet"; return }
        '^$|^/index\.html$' { Send-Antwort $ctx 200 "text/html; charset=utf-8" ([IO.File]::ReadAllBytes((Join-Path $Basis "index.html"))); return }
        '^/api/status$' {
            $liste = @($Status.Keys | Sort-Object | ForEach-Object { $Status[$_] })
            if (-not $darf.spieler) {   # ohne Spieler-Recht nur Namen, keine IDs
                $liste = @($liste | ForEach-Object { $c = [ordered]@{}; foreach ($feld in $_.Keys) { $c[$feld] = $_[$feld] }
                    $c.spieler = @($_.spieler | ForEach-Object { @{ name = $_.name; seit = $_.seit } }); $c }) }
            Send-Json $ctx ([ordered]@{ zeit = (Get-Date).ToString("s"); abfrage = $K.AbfrageSekunden; server = $liste }); return }
        '^/api/verlauf$' {
            $h = 24; if ($q["stunden"]) { $h = [math]::Min(24 * 90, [math]::Max(1, [double]$q["stunden"])) }
            Send-Json $ctx (Get-Verlauf $h); return }
        '^/api/spieler$' { Send-Json $ctx (Get-SpielerListe); return }
        '^/api/sessions$' { Send-Json $ctx (Get-Sessions ([string]$q["id"])); return }
        '^/api/nachricht$' {
            if ($ctx.Request.HttpMethod -ne "POST") { Send-Antwort $ctx 405 "text/plain" "POST erwartet"; return }
            $body = Read-Body $ctx
            $text = ([string]$body.text).Trim() -replace '[\r\n]+', ' '
            if (-not $text -or $text.Length -gt 300) { Send-Antwort $ctx 400 "text/plain; charset=utf-8" "Nachricht leer oder zu lang"; return }
            $erg = @()
            foreach ($s in Get-ServerDefinitionen) {
                if ($body.server -ne "alle" -and $body.server -ne $s.Name) { continue }
                if (-not $Status[$s.Name] -or -not $Status[$s.Name].online) { continue }
                try { [void](Invoke-Rcon -Port $s.RconPort -Password $s.RconPw -Command "ServerChat $text"); $erg += "$($s.Name): gesendet" }
                catch { $erg += "$($s.Name): Fehler - $($_.Exception.Message)" }
            }
            Write-Log "Nachricht an $($body.server) von ${ich}: $text"
            Send-Json $ctx @{ ergebnis = $erg }; return }
        default { Send-Antwort $ctx 404 "text/plain; charset=utf-8" "Nicht gefunden" }
    }
}

# ---------- weitere Spiele (Minecraft, ...) ----------
. (Join-Path $Basis "spiele.ps1")
. (Join-Path $Basis "werkzeuge.ps1")
. (Join-Path $Basis "steamspiele.ps1")
. (Join-Path $Basis "funktionen.ps1")

# ---------- Hauptschleife ----------
# Nach einem Neustart des Root-Servers sind VPN-/LAN-Adressen oft noch nicht da -> Start scheitert.
# Deshalb: bis zu 10 Minuten warten, bis alle Adressen da sind; danach nur mit den vorhandenen starten.
$listener = $null
for ($versuch = 1; -not $listener; $versuch++) {
    $vorhanden = @(Get-NetIPAddress -ErrorAction SilentlyContinue | ForEach-Object { [string]$_.IPAddress })
    $fehlen = @(@($K.ZusatzAdressen) | Where-Object { $_ -and $vorhanden -notcontains $_ })
    if ($fehlen.Count -and $versuch -le 40) {
        if ($versuch -eq 1) { Write-Log "Warte auf Netzwerkadressen: $($fehlen -join ', ')" }
        Start-Sleep -Seconds 15; continue
    }
    $l = New-Object System.Net.HttpListener
    $l.Prefixes.Add("http://localhost:$($K.Port)/")
    $l.Prefixes.Add("http://127.0.0.1:$($K.Port)/")
    # zusaetzlich ueber VPN / Heimnetz (IPs aus config.json -> ZusatzAdressen)
    foreach ($ip in @($K.ZusatzAdressen)) { if ($ip -and $vorhanden -contains $ip) { $l.Prefixes.Add("http://$($ip):$($K.Port)/") } }
    try { $l.Start(); $listener = $l }
    catch {
        Write-Log "Start fehlgeschlagen (Versuch $versuch): $($_.Exception.Message)"
        try { $l.Close() } catch {}
        if ($versuch -ge 60) { throw }
        Start-Sleep -Seconds 15
    }
}
if ($fehlen.Count) { Write-Log "Achtung: ohne $($fehlen -join ', ') gestartet (Adresse nicht vorhanden)" }
Write-Log "Monitor gestartet auf Port $($K.Port)"
$naechste = Get-Date; $aufraeumen = Get-Date; $sysNaechste = Get-Date; $verwNaechste = (Get-Date).AddSeconds(20)
$aufgabe = $listener.GetContextAsync()
try {
    while ($listener.IsListening) {
        if ((Get-Date) -ge $naechste) {
            try { Invoke-Abfrage } catch { Write-Log "Abfrage-Fehler: $($_.Exception.Message)" }
            $naechste = (Get-Date).AddSeconds([int]$K.AbfrageSekunden)
        }
        if ((Get-Date) -ge $sysNaechste) {
            try { Update-System } catch { Write-Log "System-Werte-Fehler: $($_.Exception.Message)" }
            $sysNaechste = (Get-Date).AddSeconds(10)
        }
        if ((Get-Date) -ge $verwNaechste) { Invoke-EigeneVerwaltung; try { Invoke-Updates } catch { Write-Log "Update-Fehler: $($_.Exception.Message)" }; try { Invoke-Backups } catch { Write-Log "Backup-Fehler: $($_.Exception.Message)" }; try { Invoke-Neustartplan } catch { Write-Log "Neustartplan-Fehler: $($_.Exception.Message)" }; try { Invoke-SpielAufsicht } catch { Write-Log "Spiel-Aufsicht-Fehler: $($_.Exception.Message)" }; try { Invoke-ManagerAufsicht } catch { Write-Log "Aufsicht-Fehler: $($_.Exception.Message)" }; try { Invoke-FunktionenAufsicht } catch { Write-Log "Funktionen-Aufsicht-Fehler: $($_.Exception.Message)" }; $verwNaechste = (Get-Date).AddSeconds(10) }
        if ((Get-Date) -ge $aufraeumen) { Remove-AlteDaten; $aufraeumen = (Get-Date).AddHours(12) }
        if ($aufgabe.Wait(500)) {
            $ctx = $aufgabe.Result
            $aufgabe = $listener.GetContextAsync()
            try { Invoke-Anfrage $ctx } catch {
                Write-Log "Web-Fehler $($ctx.Request.Url.AbsolutePath): $($_.Exception.Message)"
                try { Send-Antwort $ctx 500 "text/plain; charset=utf-8" "Interner Fehler" } catch {}
            }
        }
    }
} finally {
    # offene Sessions sauber abschliessen
    foreach ($srv in $Online.Keys) { foreach ($id in $Online[$srv].Keys) { Close-Session $srv $id $Online[$srv][$id] } }
    $listener.Stop()
    Write-Log "Monitor beendet"
}

