# Startet den Nitrox-Server (Subnautica) ohne Launcher und reicht Befehle an seine Konsole weiter.
# Wird per Aufgabe "Nightwish Nitrox" als konfigurierter Windows-Benutzer gestartet (Spielstaende liegen in %APPDATA%\Nitrox).
# Der Servermanager schreibt Befehle zeilenweise in %APPDATA%\Nitrox\nightwish_befehle.txt.
param([string]$Exe, [string]$Save, [string]$Spiel = "", [string]$Befehle = "nightwish_befehle.txt")
if (-not $Spiel) {   # Subnautica in den Steam-Bibliotheken suchen
    $vdf = Join-Path ${env:ProgramFiles(x86)} "Steam\steamapps\libraryfolders.vdf"; $libs = @((Join-Path ${env:ProgramFiles(x86)} "Steam"))
    if (Test-Path -LiteralPath $vdf) { $libs += @([regex]::Matches((Get-Content -LiteralPath $vdf -Raw), '"path"\s+"([^"]+)"') | ForEach-Object { $_.Groups[1].Value -replace '\\\\', '\' }) }
    foreach ($l in $libs) { $p = Join-Path $l "steamapps\common\Subnautica"; if (Test-Path -LiteralPath $p) { $Spiel = $p; break } }
}
$env:SUBNAUTICA_INSTALLATION_PATH = $Spiel
$befehle = Join-Path $env:APPDATA "Nitrox\$Befehle"
if (Test-Path -LiteralPath $befehle) { Remove-Item -LiteralPath $befehle -Force }
$psi = New-Object Diagnostics.ProcessStartInfo
$psi.FileName = $Exe; $psi.Arguments = "--save `"$Save`""; $psi.WorkingDirectory = Split-Path $Exe
$psi.EnvironmentVariables["SUBNAUTICA_INSTALLATION_PATH"] = $Spiel; $psi.UseShellExecute = $false; $psi.RedirectStandardInput = $true; $psi.CreateNoWindow = $true
$p = [Diagnostics.Process]::Start($psi)
# Erste Zeile schluckt das BOM, das .NET beim ersten Schreiben voranstellt
$p.StandardInput.WriteLine(""); $p.StandardInput.Flush()
while (-not $p.HasExited) {
    if (Test-Path -LiteralPath $befehle) {
        try { $zeilen = @(Get-Content -LiteralPath $befehle -ErrorAction Stop); Remove-Item -LiteralPath $befehle -Force
            foreach ($z in $zeilen) { if ($z.Trim()) { $p.StandardInput.WriteLine($z.Trim()); $p.StandardInput.Flush() } } } catch {}
    }
    Start-Sleep -Milliseconds 500
}
