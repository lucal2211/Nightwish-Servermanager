<#
  Nightwish Servermanager – installer
  ===================================
  Sets up the server manager on a Windows machine:
    - copies the files to -Ziel (default: C:\Nightwish Servermanager)
    - creates config.json and the first admin account (an update keeps configuration and data)
    - downloads NO game servers and, by default, not even SteamCMD: both happen only when you create a server
      in the manager (-MitSteamCmd downloads SteamCMD right away)
    - registers the scheduled task "Nightwish Servermanager" (starts with Windows, account SYSTEM)
    - optional: firewall rule for the web interface, desktop shortcut

  Usage (PowerShell as administrator):
    powershell -ExecutionPolicy Bypass -File .\install.ps1
    powershell -ExecutionPolicy Bypass -File .\install.ps1 -Ziel "D:\Servermanager" -Port 8090
    powershell -ExecutionPolicy Bypass -File .\install.ps1 -Entfernen      # remove task (files are kept)
#>
param(
    [string]$Ziel = "C:\Nightwish Servermanager",
    [int]$Port = 8090,
    [string]$AdminName = "",
    [string]$BackupOrdner = "",
    [string]$ServerOrdner = "",
    [string]$WindowsBenutzer = $env:USERNAME,
    [string]$AufgabenName = "Nightwish Servermanager",
    [switch]$KeineFirewall,
    [switch]$KeineVerknuepfung,
    [switch]$MitSteamCmd,              # SteamCMD gleich jetzt laden (sonst automatisch beim ersten Steam-Server)
    [switch]$OhneSteamCmd,             # veraltet, ist jetzt Standard
    [switch]$Entfernen,
    [string]$AdminPasswortDatei = "",   # fuer die Setup.exe: Passwort steht in dieser Datei (wird sofort geloescht)
    [switch]$Unbeaufsichtigt,           # keine Rueckfragen (Setup.exe)
    [switch]$Firewall                   # bei -Unbeaufsichtigt: Firewall-Regel anlegen
)
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
if ($Unbeaufsichtigt) { try { Start-Transcript -Path (Join-Path $Ziel "install.log") -Force | Out-Null } catch {} }
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Schritt($t) { Write-Host ""; Write-Host "==> $t" -ForegroundColor Cyan }
function Hinweis($t) { Write-Host "    $t" -ForegroundColor Gray }

# ---------- Voraussetzungen ----------
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { throw "Please run PowerShell as administrator." }
if ($PSVersionTable.PSVersion.Major -ne 5) { Write-Warning "Tested with Windows PowerShell 5.1. This version: $($PSVersionTable.PSVersion)" }

$MonitorZiel = Join-Path $Ziel "Monitor"
$Quelle = Join-Path $PSScriptRoot "Monitor"

# ---------- Entfernen ----------
if ($Entfernen) {
    if (Get-ScheduledTask -TaskName $AufgabenName -ErrorAction SilentlyContinue) { Stop-ScheduledTask -TaskName $AufgabenName -ErrorAction SilentlyContinue; Unregister-ScheduledTask -TaskName $AufgabenName -Confirm:$false }
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like "*$MonitorZiel\monitor.ps1*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
    Get-NetFirewallRule -DisplayName "Nightwish Servermanager (Web)" -ErrorAction SilentlyContinue | Remove-NetFirewallRule
    Write-Host "Task '$AufgabenName' and firewall rule removed. The files in $Ziel and your game servers are unchanged." -ForegroundColor Green
    return
}
if (-not (Test-Path -LiteralPath (Join-Path $Quelle "monitor.ps1"))) { throw "Folder 'Monitor' next to install.ps1 not found. Please download the whole repository." }

Write-Host "Nightwish Servermanager – installing to $Ziel" -ForegroundColor Yellow

# ---------- laufende Instanz anhalten (bei Update) ----------
$update = Test-Path -LiteralPath (Join-Path $MonitorZiel "config.json")
if (Get-ScheduledTask -TaskName $AufgabenName -ErrorAction SilentlyContinue) { Stop-ScheduledTask -TaskName $AufgabenName -ErrorAction SilentlyContinue }
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like "*$MonitorZiel\monitor.ps1*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }

# ---------- Dateien kopieren ----------
Schritt "Copying files"
New-Item -ItemType Directory -Force -Path $MonitorZiel | Out-Null
if ([IO.Path]::GetFullPath($Quelle).TrimEnd('\') -ne [IO.Path]::GetFullPath($MonitorZiel).TrimEnd('\')) {
    $null = & robocopy $Quelle $MonitorZiel /E /XF config.json /XD daten /NFL /NDL /NJH /NJS /NP
    if ($LASTEXITCODE -ge 8) { throw "Copy failed (robocopy $LASTEXITCODE)" }
} else { Hinweis "Files are already in place (Setup.exe)." }
Get-ChildItem -LiteralPath $MonitorZiel -Recurse -File | Unblock-File
Hinweis "Program files in $MonitorZiel"

# ---------- Konfiguration ----------
Schritt "Configuration"
$konfig = Join-Path $MonitorZiel "config.json"
if ($update) {
    Hinweis "Existing config.json is kept (update)."
} else {
    if (-not $AdminName) { $AdminName = Read-Host "Name of the first admin account [admin]"; if (-not $AdminName) { $AdminName = "admin" } }
    if ($AdminName -notmatch '^[A-Za-z0-9_.\-]{3,24}$') { throw "Admin name: 3 to 24 characters, letters, digits, _ . - only" }
    if ($AdminPasswortDatei) { $p1 = [IO.File]::ReadAllText($AdminPasswortDatei).Trim(); Remove-Item -LiteralPath $AdminPasswortDatei -Force; $p2 = $p1; if ($p1.Length -lt 8) { throw "Password too short" } }
    else { do {
        $s1 = Read-Host "Password for $AdminName (at least 8 characters)" -AsSecureString
        $s2 = Read-Host "Repeat password" -AsSecureString
        $p1 = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s1))
        $p2 = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s2))
        if ($p1 -ne $p2) { Write-Warning "The passwords do not match." } elseif ($p1.Length -lt 8) { Write-Warning "At least 8 characters." }
    } while ($p1 -ne $p2 -or $p1.Length -lt 8) }
    $sha = [Security.Cryptography.SHA256]::Create(); $hash = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($p1)) | ForEach-Object { $_.ToString("x2") }); $p1 = $null; $p2 = $null
    if (-not $BackupOrdner) { $BackupOrdner = Join-Path $Ziel "Backups" }
    if (-not $ServerOrdner) { $ServerOrdner = Join-Path $Ziel "Server" }
    $profilPfad = (Get-CimInstance Win32_UserProfile | Where-Object { $_.LocalPath -like "*\$WindowsBenutzer" } | Select-Object -First 1).LocalPath
    if (-not $profilPfad) { $profilPfad = Join-Path (Split-Path $env:PUBLIC -Parent) $WindowsBenutzer }
    $asa = Join-Path $profilPfad "AppData\Roaming\ASADedicatedManager\profils.json"
    $k = [ordered]@{
        Port = $Port; AbfrageSekunden = 15; VerlaufTage = 90
        Benutzer = $AdminName; PasswortHash = $hash
        Registrierung = "aus"; Einladungscode = ""
        ZusatzAdressen = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notlike "127.*" -and $_.IPAddress -notlike "169.254.*" -and $_.PrefixOrigin -ne "WellKnown" } | ForEach-Object { $_.IPAddress })   # Adressen, auf denen die Weboberflaeche lauscht
        Module = @("ark", "minecraft", "palworld", "fs25", "7d2d", "subnautica", "valheim", "enshrouded", "satisfactory", "pz", "vrising", "conan", "rust")
        WindowsBenutzer = $WindowsBenutzer; WindowsProfil = $profilPfad
        BackupOrdner = $BackupOrdner; ServerOrdner = $ServerOrdner; ArkOrdner = (Join-Path $ServerOrdner "ARK")
        SteamCmd = (Join-Path $Ziel "steamcmd\steamcmd.exe"); OeffentlicheIP = ""; CurseForgeKey = ""
        ProfileListe = $(if (Test-Path -LiteralPath $asa) { $asa } else { "" }); Auslassen = @()
    }
    [IO.File]::WriteAllText($konfig, (ConvertTo-Json -InputObject $k -Depth 5), (New-Object Text.UTF8Encoding $false))
    New-Item -ItemType Directory -Force -Path $BackupOrdner, $ServerOrdner | Out-Null
    Hinweis "config.json created (admin: $AdminName, port $Port)"
    Hinweis "Backups: $BackupOrdner · new servers: $ServerOrdner"
    if (Test-Path -LiteralPath $asa) { Hinweis "ASA Dedicated Manager found: its ARK servers are taken over ($asa)." }
}

# ---------- SteamCMD ----------
if ($MitSteamCmd -and -not $OhneSteamCmd) {
    Schritt "SteamCMD"
    $sc = Join-Path $Ziel "steamcmd\steamcmd.exe"
    if (Test-Path -LiteralPath $sc) { Hinweis "SteamCMD is already present." }
    else {
        New-Item -ItemType Directory -Force -Path (Split-Path $sc) | Out-Null
        $zip = Join-Path $env:TEMP "steamcmd.zip"
        Invoke-WebRequest "https://steamcdn-a.akamaihd.net/client/installer/steamcmd.zip" -OutFile $zip -UseBasicParsing
        Expand-Archive -LiteralPath $zip -DestinationPath (Split-Path $sc) -Force; Remove-Item -LiteralPath $zip -Force
        Hinweis "SteamCMD downloaded, first run (updates itself)…"
        $null = & $sc +quit
        Hinweis "SteamCMD ready: $sc"
    }
}

# ---------- Firewall ----------
if (-not $KeineFirewall) {
    Schritt "Firewall"
    $frage = if ($Unbeaufsichtigt) { if ($Firewall) { "j" } else { "n" } } else { Read-Host "Allow the web interface (TCP $Port) on the local network? [Y/n]" }
    if ($frage -notmatch '^[nN]') {
        Get-NetFirewallRule -DisplayName "Nightwish Servermanager (Web)" -ErrorAction SilentlyContinue | Remove-NetFirewallRule
        New-NetFirewallRule -DisplayName "Nightwish Servermanager (Web)" -Direction Inbound -Action Allow -Protocol TCP -LocalPort $Port -RemoteAddress LocalSubnet -Profile Any | Out-Null
        Hinweis "Rule created (local subnet only). Remote access is up to you (e.g. reverse proxy, VPN)."
    } else { Hinweis "Skipped. The web interface is then only reachable on this machine (http://localhost:$Port)." }
}

# ---------- Aufgabe ----------
Schritt "Autostart task"
$skript = Join-Path $MonitorZiel "monitor.ps1"
if (Get-ScheduledTask -TaskName $AufgabenName -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $AufgabenName -Confirm:$false }
$aktion = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$skript`"" -WorkingDirectory $MonitorZiel
$ausl = New-ScheduledTaskTrigger -AtStartup
$konto = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest
$einst = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName $AufgabenName -Action $aktion -Trigger $ausl -Principal $konto -Settings $einst -Description "Nightwish Servermanager (web interface and server supervision)" | Out-Null
Start-ScheduledTask -TaskName $AufgabenName
Hinweis "Task '$AufgabenName' is running (account SYSTEM, starts with Windows)."

# ---------- Verknuepfung ----------
if (-not $KeineVerknuepfung) {
    Schritt "Shortcut"
    $edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
    $lnk = Join-Path ([Environment]::GetFolderPath("CommonDesktopDirectory")) "Nightwish Servermanager.lnk"
    $ws = New-Object -ComObject WScript.Shell; $sc0 = $ws.CreateShortcut($lnk)
    if ($edge) { $sc0.TargetPath = $edge; $sc0.Arguments = "--app=http://localhost:$Port/ --user-data-dir=`"$(Join-Path $MonitorZiel 'app_profil')`"" } else { $sc0.TargetPath = "http://localhost:$Port/" }
    $ico = Join-Path $MonitorZiel "bilder\favicon.ico"; if (Test-Path $ico) { $sc0.IconLocation = $ico }
    $sc0.Save(); Hinweis "Desktop shortcut created."
}

# ---------- fertig ----------
Start-Sleep -Seconds 5
$ok = $false; for ($i = 0; $i -lt 20 -and -not $ok; $i++) { try { $ok = (Invoke-WebRequest "http://localhost:$Port/login" -UseBasicParsing -TimeoutSec 3).StatusCode -eq 200 } catch { Start-Sleep -Seconds 2 } }
Write-Host ""
if ($ok) { Write-Host "Done! Open http://localhost:$Port/ and sign in." -ForegroundColor Green }
else { Write-Warning "The web interface is not responding yet. Log: $(Join-Path $MonitorZiel 'monitor.log')" }
Write-Host ""
Write-Host "Notes on the games:" -ForegroundColor Yellow
Write-Host "  No game server was downloaded. Servers (and SteamCMD) are only downloaded when you create one under 'New server'."
Write-Host "  Minecraft: choose loader and version when creating a server; Java is downloaded automatically if needed."
Write-Host "  Farming Simulator 25: download the dedicated server with your own license from Giants and install it first:"
Write-Host "      https://eshop.giants-software.com/downloads.php" -ForegroundColor Cyan
Write-Host "      FS25 needs a signed-in Windows session of user '$WindowsBenutzer' (e.g. via RDP)."
Write-Host "  Subnautica (Nitrox): download and extract Nitrox; Subnautica must be installed via Steam:"
Write-Host "      https://nitrox.rux.gg/download" -ForegroundColor Cyan
Write-Host "  Turn off games you do not need as admin under Settings > Modules."
if ($Unbeaufsichtigt) { try { Stop-Transcript | Out-Null } catch {} }
