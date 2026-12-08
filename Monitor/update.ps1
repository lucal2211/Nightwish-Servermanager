# Nightwish Servermanager – Selbst-Update
# Wird vom Servermanager (Einstellungen > Servermanager-Update) als eigener Prozess gestartet:
# laedt das Setup von GitHub, prueft die SHA-256 und installiert es still. Das Setup haelt den Manager an,
# ersetzt die Programmdateien (config.json und daten\ bleiben unveraendert) und startet ihn wieder.
param(
    [Parameter(Mandatory)][string]$Url,
    [string]$Sha256 = "",
    [Parameter(Mandatory)][string]$Ordner,
    [string]$Version = "",
    [string]$Von = "",
    [switch]$NurPruefen     # nur laden und Pruefsumme pruefen, nichts installieren (zum Testen)
)
$ErrorActionPreference = "Stop"
$statusDatei = Join-Path $Ordner "status.json"
$logDatei = Join-Path $Ordner "update.log"
function Set-Status([string]$phase, [string]$meldung) {
    $o = [ordered]@{ phase = $phase; version = $Version; meldung = $meldung; von = $Von; zeit = (Get-Date).ToString("s") }
    [IO.File]::WriteAllText($statusDatei, ($o | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
    Add-Content -LiteralPath $logDatei -Value "$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss')) [$phase] $meldung" -Encoding UTF8
}
try {
    if ($Url -notmatch '^https://github\.com/[\w.\-]+/[\w.\-]+/releases/download/') { throw "Unerwartete Download-Adresse: $Url" }
    New-Item -ItemType Directory -Force -Path $Ordner | Out-Null
    Get-ChildItem -LiteralPath $Ordner -Filter "*.exe" -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    $setup = Join-Path $Ordner ("Setup-" + ($Version -replace '[^\d.]', '') + ".exe")
    Set-Status "laden" "Lade Version $Version herunter"
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $ProgressPreference = "SilentlyContinue"
    Invoke-WebRequest $Url -OutFile $setup -UseBasicParsing -TimeoutSec 600 -Headers @{ "User-Agent" = "Nightwish-Servermanager" }
    $hash = (Get-FileHash -LiteralPath $setup -Algorithm SHA256).Hash
    if ($Sha256) {
        if ($hash -ne $Sha256.ToUpper()) { Remove-Item -LiteralPath $setup -Force; throw "Prüfsumme stimmt nicht (erwartet $Sha256, erhalten $hash). Das Update wurde nicht installiert." }
    } else { Add-Content -LiteralPath $logDatei -Value "GitHub hat keine Prüfsumme geliefert, SHA-256 der Datei: $hash" -Encoding UTF8 }
    if ($NurPruefen) { Set-Status "geprueft" "Setup $Version geladen, SHA-256 $hash"; exit 0 }
    Set-Status "installieren" "Installiere Version $Version, der Servermanager startet gleich neu"
    $p = Start-Process -FilePath $setup -ArgumentList "/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/SP-", "/LANG=de", "/LOG=`"$(Join-Path $Ordner 'setup.log')`"" -PassThru -Wait
    if ($p.ExitCode -ne 0) { throw "Setup ist mit Code $($p.ExitCode) beendet worden, Details in $(Join-Path $Ordner 'setup.log')" }
    # Sicherheitshalber: laeuft die Aufgabe wieder?
    Start-Sleep -Seconds 5
    $t = Get-ScheduledTask -TaskName "Nightwish Servermanager" -ErrorAction SilentlyContinue
    if ($t -and $t.State -ne "Running") { Start-ScheduledTask -TaskName "Nightwish Servermanager" }
    Set-Status "fertig" "Version $Version installiert"
    Remove-Item -LiteralPath $setup -Force -ErrorAction SilentlyContinue
} catch {
    Set-Status "fehler" $_.Exception.Message
    $t = Get-ScheduledTask -TaskName "Nightwish Servermanager" -ErrorAction SilentlyContinue
    if ($t -and $t.State -ne "Running") { try { Start-ScheduledTask -TaskName "Nightwish Servermanager" } catch {} }
    exit 1
}
