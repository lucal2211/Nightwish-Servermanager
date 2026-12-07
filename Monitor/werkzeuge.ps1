# Nightwish Servermanager - Werkzeuge fuer die Spiel-Manager (ausser ARK):
# Dateien, Uploads, Server anlegen/entfernen, Minecraft-Installation, Mods je Spiel, Logs, Root-Neustart.
# Wird nach spiele.ps1 per Dot-Source geladen.

$UploadOrdner = Join-Path $Daten "uploads"; New-Item -ItemType Directory -Force -Path $UploadOrdner | Out-Null
$JavaOrdner = Join-Path $Werkzeuge "Java"
$UA = @{ "User-Agent" = "NightwishServermanager/1.0 (Windows)" }
Add-Type -AssemblyName Microsoft.VisualBasic
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

# ---------- Pfade ----------
function Get-SpielWurzeln($s) {
    $w = [ordered]@{ server = [string]$s.pfad }
    if ($s.datenPfad) { $w["daten"] = [string]$s.datenPfad }
    $w
}
function Resolve-SpielPfad($s, $wurzel, $rel) {
    $ws = Get-SpielWurzeln $s; if (-not $wurzel) { $wurzel = "server" }
    if (-not $ws.Contains($wurzel)) { throw "Unbekannter Bereich" }
    $root = [IO.Path]::GetFullPath($ws[$wurzel]).TrimEnd('\')
    $rel = ([string]$rel) -replace '/', '\'; $rel = $rel.TrimStart('\')
    $voll = if ($rel) { [IO.Path]::GetFullPath((Join-Path $root $rel)) } else { $root }
    $voll = $voll.TrimEnd('\')
    if ($voll -ne $root -and -not $voll.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase)) { throw "Pfad liegt außerhalb des Servers" }
    $voll
}
function Get-RelPfad($root, $voll) { $r = $voll.Substring([IO.Path]::GetFullPath($root).TrimEnd('\').Length).TrimStart('\'); $r -replace '\\', '/' }
function Remove-InPapierkorb($p) {
    if (Test-Path -LiteralPath $p -PathType Container) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($p, 'OnlyErrorDialogs', 'SendToRecycleBin') }
    elseif (Test-Path -LiteralPath $p) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($p, 'OnlyErrorDialogs', 'SendToRecycleBin') }
}
$TextEndungen = @(".txt", ".json", ".json5", ".jsonc", ".toml", ".properties", ".cfg", ".conf", ".config", ".ini", ".xml", ".yml", ".yaml", ".lua", ".log", ".md", ".csv", ".mcmeta", ".snbt", ".js", ".bat", ".cmd", ".ps1", ".sh", ".lang", ".env", ".html", ".css", ".list", ".dat_old.txt")
function Test-TextDatei($f) {
    if ($TextEndungen -contains $f.Extension.ToLower()) { return $true }
    if ($f.Length -gt 1MB -or $f.Extension) { return $false }
    try { $fs = [IO.File]::OpenRead($f.FullName); try { $b = New-Object byte[] ([math]::Min(4096, $f.Length)); $n = $fs.Read($b, 0, $b.Length) } finally { $fs.Dispose() }; -not ($b[0..([math]::Max(0, $n - 1))] -contains 0) } catch { $false }
}
function Get-SichererName($n) { ($n -replace '[\\/:*?"<>|]', '_').Trim().TrimStart('.') }

# ---------- Dateien-Reiter ----------
function Invoke-SpielDateien($ctx, $s, $b, $q, $post, $ich) {
    $ws = Get-SpielWurzeln $s
    if (-not $post) {
        $wurzel = if ($q["wurzel"]) { [string]$q["wurzel"] } else { "server" }; $p = Resolve-SpielPfad $s $wurzel ([string]$q["pfad"])
        if ($q["lesen"]) {
            $f = Get-Item -LiteralPath $p -ErrorAction Stop; if ($f.PSIsContainer) { throw "Das ist ein Ordner" }
            if ($f.Length -gt 3MB) { throw "Die Datei ist zu groß zum Bearbeiten ($([math]::Round($f.Length / 1MB, 1)) MB). Bitte herunterladen." }
            if (-not (Test-TextDatei $f)) { throw "Keine Textdatei. Bitte herunterladen." }
            $fs = New-Object IO.FileStream($p, "Open", "Read", "ReadWrite"); try { $sr = New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8, $true); $txt = $sr.ReadToEnd() } finally { $fs.Dispose() }
            Send-Json $ctx @{ inhalt = $txt; groesse = $f.Length; stand = $f.LastWriteTime.ToString("s"); nurLesen = [bool]($f.IsReadOnly) }; return
        }
        if (-not (Test-Path -LiteralPath $p -PathType Container)) { throw "Ordner nicht gefunden" }
        $root = $ws[$wurzel]
        $liste = @(Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue | Sort-Object @{ e = { -not $_.PSIsContainer } }, Name | ForEach-Object {
            [ordered]@{ name = $_.Name; ordner = $_.PSIsContainer; groesse = $(if ($_.PSIsContainer) { $null } else { $_.Length }); stand = $_.LastWriteTime.ToString("s")
                text = $(if ($_.PSIsContainer) { $false } else { Test-TextDatei $_ }); zip = ($_.Extension -eq ".zip") } })
        Send-Json $ctx @{ wurzeln = @($ws.Keys | ForEach-Object { @{ id = $_; pfad = $ws[$_] } }); wurzel = $wurzel; pfad = (Get-RelPfad $root $p); voll = $p; eintraege = $liste }; return
    }
    $wurzel = if ($b.wurzel) { [string]$b.wurzel } else { "server" }
    switch ([string]$b.aktion) {
        "speichern" {
            $p = Resolve-SpielPfad $s $wurzel ([string]$b.pfad); $inhalt = [string]$b.inhalt; $bom = $false; $crlf = $false
            if (Test-Path -LiteralPath $p) {
                $alt = [IO.File]::ReadAllBytes($p); $bom = ($alt.Length -ge 3 -and $alt[0] -eq 0xEF -and $alt[1] -eq 0xBB -and $alt[2] -eq 0xBF); $crlf = ([Text.Encoding]::UTF8.GetString($alt) -match "`r`n")
                $vd = Join-Path $Daten "dateiverlauf\$($s.id)"; New-Item -ItemType Directory -Force -Path $vd | Out-Null
                [IO.File]::WriteAllBytes((Join-Path $vd ("{0:yyyyMMdd-HHmmss}_{1}" -f (Get-Date), (Split-Path $p -Leaf))), $alt)
                Get-ChildItem -LiteralPath $vd -File | Sort-Object LastWriteTime -Descending | Select-Object -Skip 100 | Remove-Item -Force -ErrorAction SilentlyContinue
                $ro = (Get-Item -LiteralPath $p).IsReadOnly; if ($ro) { (Get-Item -LiteralPath $p).IsReadOnly = $false }
            }
            $inhalt = $inhalt -replace "`r`n", "`n"; if ($crlf) { $inhalt = $inhalt -replace "`n", "`r`n" }
            [IO.File]::WriteAllText($p, $inhalt, (New-Object Text.UTF8Encoding $bom))
            if ($ro) { (Get-Item -LiteralPath $p).IsReadOnly = $true }
            Write-Log "Datei gespeichert: $($s.name) $wurzel/$($b.pfad) (von $ich)"; Send-Json $ctx @{ meldung = "Gespeichert. Die vorherige Fassung liegt im Dateiverlauf." }; return }
        "neuerordner" { $p = Resolve-SpielPfad $s $wurzel (([string]$b.pfad) + "/" + (Get-SichererName ([string]$b.name))); New-Item -ItemType Directory -Force -Path $p | Out-Null; Send-Json $ctx @{ meldung = "Ordner angelegt" }; return }
        "neuedatei" { $p = Resolve-SpielPfad $s $wurzel (([string]$b.pfad) + "/" + (Get-SichererName ([string]$b.name))); if (Test-Path -LiteralPath $p) { throw "Gibt es schon" }; [IO.File]::WriteAllText($p, ""); Send-Json $ctx @{ meldung = "Datei angelegt" }; return }
        "umbenennen" { $p = Resolve-SpielPfad $s $wurzel ([string]$b.pfad); $neu = Get-SichererName ([string]$b.neu); if (-not $neu) { throw "Name fehlt" }
            [void](Resolve-SpielPfad $s $wurzel ((Split-Path ([string]$b.pfad) -Parent) + "/" + $neu)); Rename-Item -LiteralPath $p -NewName $neu; Write-Log "Datei umbenannt: $($s.name) $($b.pfad) -> $neu (von $ich)"; Send-Json $ctx @{ meldung = "Umbenannt" }; return }
        "loeschen" { $n = 0; foreach ($rp in @($b.pfade)) { $p = Resolve-SpielPfad $s $wurzel ([string]$rp); if ($p -eq (Resolve-SpielPfad $s $wurzel "")) { throw "Den Hauptordner lösche ich nicht" }; Remove-InPapierkorb $p; $n++ }
            Write-Log "Dateien in den Papierkorb: $($s.name) $(@($b.pfade) -join ', ') (von $ich)"; Send-Json $ctx @{ meldung = "$n Eintrag/Einträge in den Papierkorb verschoben" }; return }
        "entpacken" { $p = Resolve-SpielPfad $s $wurzel ([string]$b.pfad); $ziel = Split-Path $p -Parent; $n = Expand-SicheresZip $p $ziel
            Write-Log "ZIP entpackt: $($s.name) $($b.pfad) ($n Dateien, von $ich)"; Send-Json $ctx @{ meldung = "$n Dateien entpackt" }; return }
    }
    throw "Unbekannte Aktion"
}
function Expand-SicheresZip($zipPfad, $ziel) {
    $zip = [IO.Compression.ZipFile]::OpenRead($zipPfad); $n = 0; $basis = [IO.Path]::GetFullPath($ziel).TrimEnd('\')
    try { foreach ($e in $zip.Entries) { if (-not $e.Name) { continue }
            $z = [IO.Path]::GetFullPath((Join-Path $basis ($e.FullName -replace '/', '\'))); if (-not $z.StartsWith($basis + '\', [StringComparison]::OrdinalIgnoreCase)) { continue }
            New-Item -ItemType Directory -Force -Path (Split-Path $z) | Out-Null; [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $z, $true); $n++ } } finally { $zip.Dispose() }
    $n
}
function Send-SpielDatei($ctx, $s, $q) {
    $p = Resolve-SpielPfad $s ([string]$q["wurzel"]) ([string]$q["pfad"]); $f = Get-Item -LiteralPath $p
    if ($f.PSIsContainer) { throw "Ordner können nicht heruntergeladen werden" }
    $r = $ctx.Response; $r.ContentType = "application/octet-stream"; $r.AddHeader("Content-Disposition", "attachment; filename*=UTF-8''" + [uri]::EscapeDataString($f.Name)); $r.ContentLength64 = $f.Length
    $fs = New-Object IO.FileStream($p, "Open", "Read", "ReadWrite"); try { $fs.CopyTo($r.OutputStream) } finally { $fs.Dispose(); $r.Close() }
}
# Upload in Stuecken (je bis 8 MB, wegen Proxy-Grenze): ?teil=0..n&ende=1, Rohdaten im Body
function Invoke-SpielHochladen($ctx, $s, $q, $ich) {
    $name = Get-SichererName ([string]$q["name"]); if (-not $name) { throw "Dateiname fehlt" }
    $zweck = [string]$q["zweck"]; $teil = [int]$q["teil"]
    $tmp = Join-Path $UploadOrdner "$($s.id)_$($ich)_$name.part"
    $fs = New-Object IO.FileStream($tmp, $(if ($teil -eq 0) { "Create" } else { "Append" }), "Write"); try { $ctx.Request.InputStream.CopyTo($fs) } finally { $fs.Dispose() }
    if ((Get-Item -LiteralPath $tmp).Length -gt 4GB) { Remove-Item -LiteralPath $tmp -Force; throw "Datei zu groß" }
    if (-not $q["ende"]) { Send-Json $ctx @{ ok = $true }; return }
    switch ($zweck) {
        "mod" { $erg = Add-SpielMod $s $tmp $name $ich; Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue; Send-Json $ctx @{ meldung = $erg }; return }
        "mcinstall" { $ziel = Join-Path $UploadOrdner "mcinstall_$($ich)_$name"; Move-Item -LiteralPath $tmp -Destination $ziel -Force; Send-Json $ctx @{ datei = (Split-Path $ziel -Leaf); meldung = "hochgeladen" }; return }
        default { $zielOrdner = Resolve-SpielPfad $s ([string]$q["wurzel"]) ([string]$q["pfad"]); $ziel = Join-Path $zielOrdner $name
            [void](Resolve-SpielPfad $s ([string]$q["wurzel"]) ((([string]$q["pfad"]) + "/" + $name))); Move-Item -LiteralPath $tmp -Destination $ziel -Force
            Write-Log "Upload: $($s.name) $($q['pfad'])/$name ($([math]::Round((Get-Item -LiteralPath $ziel).Length / 1MB, 1)) MB, von $ich)"; Send-Json $ctx @{ meldung = "$name hochgeladen" }; return }
    }
}

# ---------- Logs + Startbefehl ----------
function Get-SpielLogArten($s) {
    $a = [ordered]@{ konsole = "Server-Konsole (aktuell)"; vorher = "Server-Konsole (letzter Lauf)"; servermanager = "Servermanager-Log zu diesem Server" }
    if ($s.spiel -in "palworld", "7d2d") { $a["update"] = "SteamCMD-Update" }
    if ($s.spiel -eq "minecraft") { $a["absturz"] = "Absturzbericht (crash-reports)"; $a["update"] = "Installation" }
    $a
}
function Get-SpielLogZeilen($s, $art) {
    $l = Get-SpielLauf $s.id; $lese = { param($f, $n) if ($f -and (Test-Path -LiteralPath $f)) { @(Get-Content -LiteralPath $f -Tail $n -ErrorAction SilentlyContinue | ForEach-Object { "$_" }) } else { @("Keine Datei vorhanden.") } }
    switch ($art) {
        "konsole" { return (& $lese (Get-SpielKonsoleDatei $s) 1000) }
        "vorher" { $f = switch ($s.spiel) { "minecraft" { Get-ChildItem -LiteralPath (Join-Path $s.pfad "logs") -Filter "*.log.gz" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1 | ForEach-Object { $_.FullName } }
                "subnautica" { Get-ChildItem -LiteralPath (Join-Path $s.datenPfad "logs") -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "server*" } | Sort-Object LastWriteTime -Descending | Select-Object -Skip 1 -First 1 | ForEach-Object { $_.FullName } }
                "fs25" { Get-ChildItem -LiteralPath (Join-Path $s.datenPfad "dedicated_server\logs") -Filter "*.log" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -Skip 1 -First 1 | ForEach-Object { $_.FullName } }
                default { "$(Get-SpielKonsoleDatei $s).alt" } }
            if ($f -like "*.gz") { try { $fs = [IO.File]::OpenRead($f); $gz = New-Object IO.Compression.GZipStream($fs, "Decompress"); $sr = New-Object IO.StreamReader($gz); $t = $sr.ReadToEnd(); $sr.Dispose(); return @(($t -split "`r?`n") | Select-Object -Last 1000) } catch { return @("Konnte $f nicht lesen") } }
            return (& $lese $f 1000) }
        "servermanager" { $n = [regex]::Escape($s.name); return @(Get-Content -LiteralPath $LogDatei -Tail 20000 -ErrorAction SilentlyContinue | Where-Object { $_ -match $n } | Select-Object -Last 500 | ForEach-Object { "$_" }) }
        "update" { $f = if ($s.spiel -eq "minecraft") { Join-Path $Daten "install_$($s.id).log" } else { Join-Path $Daten "spiel_update_$($s.id).txt" }; return (& $lese $f 1000) }
        "absturz" { $f = Get-ChildItem -LiteralPath (Join-Path $s.pfad "crash-reports") -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
            if (-not $f) { return @("Keine Absturzberichte vorhanden.") }; return @("== $($f.Name) ==") + (& $lese $f.FullName 2000) }
    }
    @("Unbekannte Log-Art")
}
function Get-SpielStartAnzeige($s) {
    switch ($s.spiel) {
        "minecraft" { "`"$($s.java)`" -Dnightwish.id=$($s.id) $($s.startArgs)" }
        "7d2d" { "`"$(Join-Path $s.pfad "7DaysToDieServer.exe")`" -logfile `"$(Get-SpielKonsoleDatei $s)`" -quit -batchmode -nographics -configfile=serverconfig.xml -dedicated $($s.startArgs)" }
        "palworld" { "`"$(Join-Path $s.pfad "Pal\Binaries\Win64\PalServer-Win64-Shipping-Cmd.exe")`" Pal $($s.startArgs)" }
        "subnautica" { "Aufgabe `"$(Get-NxAufgabe $s)`": NitroxServer-Subnautica.exe --save `"$($s.saveName)`"" }
        "fs25" { "Aufgabe `"Nightwish FS25 Dedicated`" (dedicatedServer.exe), Spielstart über die Weboberfläche" }
    }
}
function Get-NxAufgabe($s) { if ($s.id -eq "sn1") { "Nightwish Nitrox" } else { "Nightwish Nitrox $($s.id)" } }

# Steam-Bibliotheken durchsuchen (fuer Spiele, die ein installiertes Spiel brauchen, z. B. Nitrox -> Subnautica)
function Find-SteamSpiel($ordnerName) {
    $vdf = Join-Path ${env:ProgramFiles(x86)} "Steam\steamapps\libraryfolders.vdf"; $libs = @((Join-Path ${env:ProgramFiles(x86)} "Steam"))
    if (Test-Path -LiteralPath $vdf) { $libs += @([regex]::Matches((Get-Content -LiteralPath $vdf -Raw), '"path"\s+"([^"]+)"') | ForEach-Object { $_.Groups[1].Value -replace '\\\\', '\' }) }
    foreach ($l in $libs | Select-Object -Unique) { $p = Join-Path $l "steamapps\common\$ordnerName"; if (Test-Path -LiteralPath $p) { return $p } }
    $null
}
# FS25: Aufgabe fuer die Weboberflaeche anlegen (laeuft in der angemeldeten Sitzung des Windows-Benutzers, weil das Spiel einen Desktop braucht)
function Register-FsAufgabe($s) {
    if (Get-ScheduledTask -TaskName "Nightwish FS25 Dedicated" -ErrorAction SilentlyContinue) { return }
    $exe = Join-Path $s.pfad "dedicatedServer.exe"
    $akt = New-ScheduledTaskAction -Execute $exe -WorkingDirectory $s.pfad
    $pr = New-ScheduledTaskPrincipal -UserId $WinBenutzer -LogonType Interactive -RunLevel Highest
    $set = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName "Nightwish FS25 Dedicated" -Action $akt -Principal $pr -Settings $set -Force | Out-Null
    Write-Log "Aufgabe 'Nightwish FS25 Dedicated' angelegt ($exe, Benutzer $WinBenutzer)"
}

# ---------- Server anlegen / entfernen ----------function New-SpielId($spiel) { $pre = @{ minecraft = "mc"; palworld = "pal"; fs25 = "fs"; "7d2d" = "7d"; subnautica = "sn" }[$spiel]; $i = 1; while (Get-SpielServer "$pre$i") { $i++ }; "$pre$i" }
function New-ZufallsText($n) { -join ((New-Zufall $n) | ForEach-Object { "abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789"[$_ % 55] }) }
function New-SpielServerEintrag($spiel, $name, $pfad) {
    $s = [pscustomobject][ordered]@{ id = (New-SpielId $spiel); spiel = $spiel; name = $name; pfad = $pfad; startArgs = ""; soll = "aus"; autostart = $false; neustartAn = $false; neustartZeit = "05:00"
        backupAn = $true; backupStunden = 6; backupBehalten = 20; backupVorNeustart = $false; kerne = ""; haenger = 10; backupOrdner = (Join-Path $BackupBasis ($name -replace '[^\w\-]', '_')) }
    $s
}
function Invoke-SpielServerApi($ctx, $b, $ich, $darf) {
    $spiel = [string]$b.spiel
    if (-not ($darf[$spiel] -and $darf.admin)) { Send-Text $ctx 403 "Nur für Admins"; return }
    switch ([string]$b.aktion) {
        "entfernen" {
            $s = Get-SpielServer ([string]$b.id); if (-not $s -or $s.spiel -ne $spiel) { throw "Server nicht gefunden" }
            if (Get-SpielProzess $s) { throw "Bitte den Server zuerst stoppen" }
            [void]$SpielServer.Remove($s); $SpielLauf.Remove($s.id); Save-Spiele
            Write-Log "Spiel-Server entfernt: $($s.name) ($($s.id), $($s.pfad)) von $ich - Dateien bleiben liegen"
            Send-Json $ctx @{ meldung = "$($s.name) ist aus dem Servermanager entfernt. Die Dateien in $($s.pfad) sind unverändert." }; return }
        "anlegen" {
            $name = ([string]$b.name).Trim(); if ($name -notmatch '^[\w .\-()]{2,40}$') { throw "Name: 2 bis 40 Zeichen (Buchstaben, Zahlen, Leerzeichen, . - ( ))" }
            if (@($SpielServer | Where-Object { $_.name -eq $name }).Count) { throw "Diesen Namen gibt es schon" }
            $pfad = ([string]$b.pfad).Trim().TrimEnd('\'); if ($pfad -notmatch '^[A-Za-z]:\\') { throw "Bitte einen vollständigen Ordner angeben, z. B. D:\Spieleserver\Name" }
            $vorhanden = [string]$b.art -eq "vorhanden"
            if ($vorhanden -and -not (Test-Path -LiteralPath $pfad)) { throw "Der Ordner $pfad existiert nicht" }
            if (-not $vorhanden -and (Test-Path -LiteralPath $pfad) -and @(Get-ChildItem -LiteralPath $pfad -Force | Select-Object -First 1).Count -and $spiel -ne "minecraft") { throw "Der Ordner $pfad ist nicht leer. Für einen bestehenden Server bitte 'Vorhandenen Server übernehmen' wählen." }
            $s = New-SpielServerEintrag $spiel $name $pfad
            switch ($spiel) {
                "minecraft" {
                    $port = [int]$b.port; if ($port -lt 1024) { $port = 25566 }
                    Set-Wert $s "java" ([string]$b.java); Set-Wert $s "port" $port
                    if ($vorhanden) { Set-Wert $s "startArgs" ([string]$b.startArgs) } else { New-Item -ItemType Directory -Force -Path $pfad | Out-Null }
                    [void]$SpielServer.Add($s); Save-Spiele
                    if (-not $vorhanden -and [string]$b.loader -ne "datei") { Start-McInstallation $s $b $ich }
                }
                "palworld" { $port = [int]$b.port; if ($port -lt 1024) { $port = 8221 }; Set-Wert $s "port" $port
                    if ($vorhanden) { Set-Wert $s "startArgs" "-port=$port -queryport=$($port + 19806) -useperfthreads -NoAsyncLoadingThread -UseMultithreadForDS"; [void]$SpielServer.Add($s); Save-Spiele }
                    else { New-Item -ItemType Directory -Force -Path $pfad | Out-Null; Set-Wert $s "neuEinrichten" $true; [void]$SpielServer.Add($s); Save-Spiele; [void](Start-SpielUpdate $s "Neuinstallation von $ich") } }
                "7d2d" { $port = [int]$b.port; if ($port -lt 1024) { $port = 26910 }; Set-Wert $s "port" $port
                    [void]$SpielServer.Add($s); Save-Spiele
                    if ($vorhanden) { Initialize-NeuerSpielServer $s } else { New-Item -ItemType Directory -Force -Path $pfad | Out-Null; Set-Wert $s "neuEinrichten" $true; Save-Spiele; [void](Start-SpielUpdate $s "Neuinstallation von $ich") } }
                "subnautica" {
                    $exe = Join-Path $pfad "NitroxServer-Subnautica.exe"; if (-not (Test-Path -LiteralPath $exe)) { throw "NitroxServer-Subnautica.exe nicht in $pfad gefunden. Nitrox bitte vorher herunterladen und entpacken." }
                    $save = ([string]$b.saveName).Trim(); if ($save -notmatch '^[\w .\-]{2,40}$') { throw "Name des Spielstands fehlt oder ist ungültig" }
                    if (@($SpielServer | Where-Object { $_.spiel -eq "subnautica" -and $_.saveName -eq $save }).Count) { throw "Dieser Spielstand wird schon von einem anderen Server benutzt" }
                    Set-Wert $s "datenPfad" (Join-Path $WinProfil "AppData\Roaming\Nitrox"); Set-Wert $s "saveName" $save
                    $bef = if ($s.id -eq "sn1") { "nightwish_befehle.txt" } else { "nightwish_befehle_$($s.id).txt" }; $spPfad = Find-SteamSpiel "Subnautica"; $spArg = if ($spPfad) { " -Spiel `"$spPfad`"" } else { "" }
                    $akt = New-ScheduledTaskAction -Execute "powershell.exe" -Argument ("-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $Basis 'nitrox_wrapper.ps1')`" -Exe `"$exe`" -Save `"$save`" -Befehle `"$bef`"" + $spArg)
                    $pr = New-ScheduledTaskPrincipal -UserId $WinBenutzer -LogonType S4U -RunLevel Highest
                    $set = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries
                    Register-ScheduledTask -TaskName (Get-NxAufgabe $s) -Action $akt -Principal $pr -Settings $set -Force | Out-Null
                    [void]$SpielServer.Add($s); Save-Spiele }
                "fs25" {
                    if (@($SpielServer | Where-Object { $_.spiel -eq "fs25" }).Count) { throw "Für FS25 gibt es pro Installation nur einen Dedicated Server, und der ist schon eingetragen." }
                    if (-not (Test-Path -LiteralPath (Join-Path $pfad "dedicatedServer.exe"))) { throw "dedicatedServer.exe nicht in $pfad gefunden. Den FS25 Dedicated Server bitte zuerst bei Giants herunterladen und installieren: https://eshop.giants-software.com/downloads.php" }
                    Set-Wert $s "datenPfad" (Join-Path $WinProfil "Documents\My Games\FarmingSimulator2025"); [void]$SpielServer.Add($s); Save-Spiele }
                default { throw "Unbekanntes Spiel" }
            }
            Write-Log "Spiel-Server angelegt: $name ($($s.id), $spiel, $pfad, $(if ($vorhanden) { 'vorhanden' } else { 'neu' })) von $ich"
            Send-Json $ctx @{ id = $s.id; meldung = $(if ($vorhanden) { "$name übernommen" } else { "$name angelegt, Installation läuft" }) }; return }
    }
    throw "Unbekannte Aktion"
}
# Nach der ersten SteamCMD-Installation: Ports, Namen, RCON/REST bzw. Telnet einrichten
function Initialize-NeuerSpielServer($s) {
    $port = [int]$s.port
    switch ($s.spiel) {
        "palworld" {
            $ini = Get-PalIni $s; New-Item -ItemType Directory -Force -Path (Split-Path $ini) | Out-Null
            $def = Join-Path $s.pfad "DefaultPalWorldSettings.ini"; if (-not (Test-Path -LiteralPath $ini) -and (Test-Path -LiteralPath $def)) { Copy-Item -LiteralPath $def -Destination $ini }
            Set-PalWerte $s ([ordered]@{ ServerName = "`"$($s.name)`""; AdminPassword = "`"$(New-ZufallsText 16)`""; RCONEnabled = "True"; RCONPort = [string]($port + 17365); RESTAPIEnabled = "True"; RESTAPIPort = [string]($port + 1); PublicPort = [string]$port })
            if ($OeffentlicheIP) { Set-PalWerte $s ([ordered]@{ PublicIP = "`"$OeffentlicheIP`"" }) }
            Set-Wert $s "startArgs" "-port=$port -queryport=$($port + 19806) -useperfthreads -NoAsyncLoadingThread -UseMultithreadForDS" }
        "7d2d" {
            $telnet = $port - 18800
            Set-7dWerte $s ([ordered]@{ ServerName = $s.name; ServerPort = [string]$port; TelnetEnabled = "true"; TelnetPort = [string]$telnet; TelnetPassword = ""; UserDataFolder = (Join-Path $s.pfad "UserData"); WebDashboardEnabled = "false"; GameName = ($s.name -replace '[^\w]', '') })
            if (-not $s.startArgs) { Set-Wert $s "startArgs" "" } }
    }
    $s.PSObject.Properties.Remove("neuEinrichten"); Save-Spiele; Write-Log "Spiel-Server eingerichtet: $($s.name) (Port $port)"
}

# ---------- Minecraft: Versionen + Installation ----------
$McCache = @{}
function Get-McVersionen($loader) {
    if ($McCache[$loader] -and ((Get-Date) - $McCache[$loader].zeit).TotalMinutes -lt 60) { return $McCache[$loader].daten }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $erg = switch ($loader) {
        "vanilla" { $m = Invoke-RestMethod "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json" -TimeoutSec 20; @($m.versions | Where-Object { $_.type -eq "release" } | Select-Object -First 60 | ForEach-Object { @{ mc = $_.id; loader = "" } }) }
        "paper" { $p = Invoke-RestMethod "https://fill.papermc.io/v3/projects/paper" -Headers $UA -TimeoutSec 20; @($p.versions.PSObject.Properties | ForEach-Object { $_.Value } | ForEach-Object { $_ } | Where-Object { $_ -notmatch '-(pre|rc)' } | ForEach-Object { @{ mc = $_; loader = "" } }) }
        "fabric" { $g = Invoke-RestMethod "https://meta.fabricmc.net/v2/versions/game" -TimeoutSec 20; $lo = @(Invoke-RestMethod "https://meta.fabricmc.net/v2/versions/loader" -TimeoutSec 20 | Where-Object stable)[0].version
            @($g | Where-Object stable | Select-Object -First 60 | ForEach-Object { @{ mc = $_.version; loader = $lo } }) }
        "forge" { $f = Invoke-RestMethod "https://files.minecraftforge.net/net/minecraftforge/forge/promotions_slim.json" -TimeoutSec 20; $v = [ordered]@{}
            foreach ($pr in $f.promos.PSObject.Properties) { $mc = $pr.Name -replace '-(latest|recommended)$', ''; if ($pr.Name -like "*-recommended" -or -not $v.Contains($mc)) { $v[$mc] = $pr.Value } }
            @($v.Keys | Sort-Object { [version](($_ -replace '^(\d+\.\d+)$', '$1.0') + ".0" -replace '^(\d+\.\d+\.\d+)\.0$', '$1') } -Descending | ForEach-Object { @{ mc = $_; loader = $v[$_] } }) }
        "neoforge" { $x = [xml](Invoke-WebRequest "https://maven.neoforged.net/releases/net/neoforged/neoforge/maven-metadata.xml" -UseBasicParsing -TimeoutSec 20).Content; $v = [ordered]@{}
            foreach ($ver in @($x.metadata.versioning.versions.version)) { if ($ver -match '(beta|alpha)') { continue }; $t = $ver.Split('.')
                $mc = if ($t.Count -ge 4) { if ($t[2] -eq "0") { "$($t[0]).$($t[1])" } else { "$($t[0]).$($t[1]).$($t[2])" } } else { if ($t[1] -eq "0") { "1.$($t[0])" } else { "1.$($t[0]).$($t[1])" } }
                $v[$mc] = $ver }
            @($v.Keys | Sort-Object { $t = $_.Split('.'); [int]$t[0] * 1000000 + [int]$t[1] * 1000 + $(if ($t.Count -gt 2) { [int]$t[2] } else { 0 }) } -Descending | ForEach-Object { @{ mc = $_; loader = $v[$_] } }) }
        default { throw "Unbekannter Loader" }
    }
    $McCache[$loader] = @{ zeit = Get-Date; daten = $erg }; $erg
}
function Get-JavaListe {
    $l = @(); foreach ($d in @(Get-ChildItem "C:\Program Files\Java", "C:\Program Files\Eclipse Adoptium", $JavaOrdner -Directory -ErrorAction SilentlyContinue)) {
        $exe = Join-Path $d.FullName "bin\java.exe"; if (-not (Test-Path -LiteralPath $exe)) { continue }
        $rel = Join-Path $d.FullName "release"; $ver = if (Test-Path -LiteralPath $rel) { ((Get-Content -LiteralPath $rel | Where-Object { $_ -like "JAVA_VERSION=*" }) -replace 'JAVA_VERSION=|"', '') } else { $d.Name }
        $haupt = [int](($ver -split '\.')[0]); if ($haupt -eq 1) { $haupt = [int](($ver -split '\.')[1]) }
        $l += @{ exe = $exe; version = [string]$ver; haupt = $haupt } }
    $l
}
function Get-McJavaBedarf($mc) { $t = @($mc.Split('.') | ForEach-Object { [int]($_ -replace '\D', '') }); if ($t[0] -ge 26) { return 25 }; $mi = $t[1]; $pa = if ($t.Count -gt 2) { $t[2] } else { 0 }
    if ($mi -gt 20 -or ($mi -eq 20 -and $pa -ge 5)) { 21 } elseif ($mi -ge 18) { 17 } elseif ($mi -eq 17) { 16 } else { 8 } }
$McInstallJobs = New-Object System.Collections.ArrayList
function Start-McInstallation($s, $b, $ich) {
    $l = Get-SpielLauf $s.id; if ($l.installJob) { throw "Es läuft schon eine Installation" }
    if (Get-SpielProzess $s) { throw "Bitte den Server zuerst stoppen" }
    $loader = [string]$b.loader; $mc = [string]$b.mcVersion; $lv = [string]$b.loaderVersion; $upload = $null
    if ($loader -eq "datei") { $upload = Join-Path $UploadOrdner (Split-Path ([string]$b.datei) -Leaf); if (-not (Test-Path -LiteralPath $upload)) { throw "Hochgeladene Datei nicht gefunden" } }
    elseif ($loader -notin "vanilla", "paper", "fabric", "forge", "neoforge" -or -not $mc) { throw "Bitte Loader und Version wählen" }
    $java = [string]$b.java; $javaHaupt = 0
    if ($java -like "auto*") { $javaHaupt = [int]($java -replace '\D', ''); $java = "" } elseif (-not (Test-Path -LiteralPath $java)) { throw "Java nicht gefunden: $java" }
    $logf = Join-Path $Daten "install_$($s.id).log"; "[$(Get-Date -f 'yyyy-MM-dd HH:mm:ss')] Installation $loader $mc $lv in $($s.pfad) (von $ich)" | Set-Content -LiteralPath $logf -Encoding UTF8
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript({ param($ziel, $loader, $mc, $lv, $java, $javaHaupt, $javaOrdner, $upload, $uploadArt, $logf)
        $ProgressPreference = "SilentlyContinue"; [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $ua = @{ "User-Agent" = "NightwishServermanager/1.0 (Windows)" }
        function L($t) { Add-Content -LiteralPath $logf -Value "[$(Get-Date -f 'HH:mm:ss')] $t" -Encoding UTF8 }
        function Hole($url, $datei) { L "Lade $url"; Invoke-WebRequest $url -OutFile $datei -UseBasicParsing -Headers $ua -TimeoutSec 600; L "  -> $([math]::Round((Get-Item $datei).Length / 1MB, 1)) MB" }
        try {
            if (-not $java) {
                $jz = Join-Path $javaOrdner "temurin-$javaHaupt"; $exe = Join-Path $jz "bin\java.exe"
                if (-not (Test-Path $exe)) { New-Item -ItemType Directory -Force -Path $javaOrdner | Out-Null; $zip = Join-Path $javaOrdner "temurin-$javaHaupt.zip"
                    Hole "https://api.adoptium.net/v3/binary/latest/$javaHaupt/ga/windows/x64/jdk/hotspot/normal/eclipse" $zip
                    $tmp = Join-Path $javaOrdner "tmp_$javaHaupt"; Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue; Expand-Archive $zip $tmp -Force
                    $inner = Get-ChildItem $tmp -Directory | Select-Object -First 1; Remove-Item $jz -Recurse -Force -ErrorAction SilentlyContinue; Move-Item $inner.FullName $jz; Remove-Item $tmp, $zip -Recurse -Force -ErrorAction SilentlyContinue; L "Java $javaHaupt installiert in $jz" }
                $java = $exe }
            Set-Location $ziel; $startArgs = $null
            $installer = { param($jar) L "Starte Installer $jar"; $out = & $java -jar $jar --installServer 2>&1 | ForEach-Object { "$_" }; $out | Select-Object -Last 40 | ForEach-Object { L "  $_" }; if ($LASTEXITCODE -ne 0) { throw "Installer beendet mit Code $LASTEXITCODE" } }
            switch ($loader) {
                "vanilla" { $m = Invoke-RestMethod "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"; $v = $m.versions | Where-Object { $_.id -eq $mc } | Select-Object -First 1; if (-not $v) { throw "Version $mc nicht gefunden" }
                    $d = Invoke-RestMethod $v.url; Hole $d.downloads.server.url (Join-Path $ziel "server.jar"); $startArgs = "@user_jvm_args.txt -jar server.jar nogui" }
                "paper" { $bd = Invoke-RestMethod "https://fill.papermc.io/v3/projects/paper/versions/$mc/builds/latest" -Headers $ua; Hole $bd.downloads.'server:default'.url (Join-Path $ziel "server.jar"); $startArgs = "@user_jvm_args.txt -jar server.jar nogui" }
                "fabric" { $inst = @(Invoke-RestMethod "https://meta.fabricmc.net/v2/versions/installer" | Where-Object stable)[0].version
                    Hole "https://meta.fabricmc.net/v2/versions/loader/$mc/$lv/$inst/server/jar" (Join-Path $ziel "server.jar"); $startArgs = "@user_jvm_args.txt -jar server.jar nogui" }
                "forge" { $jar = Join-Path $ziel "forge-installer.jar"; Hole "https://maven.minecraftforge.net/net/minecraftforge/forge/$mc-$lv/forge-$mc-$lv-installer.jar" $jar; & $installer $jar; Remove-Item $jar -Force -ErrorAction SilentlyContinue }
                "neoforge" { $jar = Join-Path $ziel "neoforge-installer.jar"; Hole "https://maven.neoforged.net/releases/net/neoforged/neoforge/$lv/neoforge-$lv-installer.jar" $jar; & $installer $jar; Remove-Item $jar -Force -ErrorAction SilentlyContinue }
                "datei" { if ($uploadArt -eq "installer") { & $installer $upload } else { Copy-Item $upload (Join-Path $ziel "server.jar") -Force; $startArgs = "@user_jvm_args.txt -jar server.jar nogui" } }
            }
            if (-not $startArgs) {
                $wa = Get-ChildItem (Join-Path $ziel "libraries") -Recurse -Filter "win_args.txt" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
                if ($wa) { $startArgs = "@user_jvm_args.txt @" + ($wa.FullName.Substring($ziel.Length + 1) -replace '\\', '/') + " nogui" }
                else { $j = Get-ChildItem $ziel -Filter "*.jar" -File | Where-Object { $_.Name -notmatch 'installer' } | Sort-Object LastWriteTime -Descending | Select-Object -First 1; if (-not $j) { throw "Nach dem Installer keine Start-Datei gefunden" }; $startArgs = "@user_jvm_args.txt -jar $($j.Name) nogui" }
            }
            L "Startparameter: $startArgs"; L "FERTIG"
            @{ ok = $true; startArgs = $startArgs; java = $java }
        } catch { L "FEHLER: $($_.Exception.Message)"; @{ ok = $false; fehler = $_.Exception.Message } } })
    [void]$ps.AddArgument($s.pfad).AddArgument($loader).AddArgument($mc).AddArgument($lv).AddArgument($java).AddArgument($javaHaupt).AddArgument($JavaOrdner).AddArgument($upload).AddArgument([string]$b.uploadArt).AddArgument($logf)
    $l.installJob = @{ ps = $ps; handle = $ps.BeginInvoke(); b = $b; ich = $ich }; $l.installStatus = "Installation läuft ($loader $mc)…"
    Set-Wert $s "loader" $(if ($loader -eq "datei") { "eigene Datei" } else { $loader }); Set-Wert $s "mcVersion" $mc; Save-Spiele
}
function Complete-McInstallation($s) {
    $l = Get-SpielLauf $s.id; $j = $l.installJob; if (-not $j -or -not $j.handle.IsCompleted) { return }
    $erg = try { @($j.ps.EndInvoke($j.handle))[-1] } catch { @{ ok = $false; fehler = $_.Exception.Message } }; $j.ps.Dispose(); $l.installJob = $null
    if (-not $erg.ok) { $l.installStatus = $null; $l.meldung = "Installation fehlgeschlagen: $($erg.fehler)"; Write-Log "MC-Installation $($s.name) FEHLGESCHLAGEN: $($erg.fehler)"; return }
    $b = $j.b; Set-Wert $s "startArgs" $erg.startArgs; Set-Wert $s "java" $erg.java
    $jvm = Join-Path $s.pfad "user_jvm_args.txt"; $xmx = if ([string]$b.ram -match '^\d+[MG]$') { [string]$b.ram } else { "4G" }
    $z = @(if (Test-Path -LiteralPath $jvm) { Get-Content -LiteralPath $jvm | Where-Object { $_ -notmatch '^-Xm[sx]' } } else { @("# JVM-Argumente (vom Nightwish Servermanager angelegt)") }); $z = @("-Xms1G", "-Xmx$xmx") + $z
    [IO.File]::WriteAllLines($jvm, [string[]]$z, (New-Object Text.UTF8Encoding $false))
    if ($b.eula) { [IO.File]::WriteAllText((Join-Path $s.pfad "eula.txt"), "# EULA akzeptiert ueber den Nightwish Servermanager am $(Get-Date -f 'yyyy-MM-dd') (https://aka.ms/MinecraftEULA)`neula=true`n") }
    $props = Get-McProps $s; $neu = [ordered]@{ "enable-rcon" = "true"; "broadcast-rcon-to-ops" = "false" }
    if (-not $props["rcon.password"]) { $neu["rcon.password"] = New-ZufallsText 20 }
    if (-not $props["rcon.port"] -or $props.Count -lt 3) { $neu["rcon.port"] = [string]([int]$s.port + 100) }
    if ($props.Count -lt 3) { $neu["server-port"] = [string]$s.port; $neu["motd"] = $s.name }
    Set-McProps $s $neu; Save-Spiele; $l.installStatus = $null; $l.meldung = ""
    Write-Log "MC-Installation $($s.name) fertig: $($erg.startArgs)"
}
function Get-McLoaderInfo($s) {
    $lo = [string]$s.loader; $mc = [string]$s.mcVersion
    if (-not $lo -and $s.startArgs -match 'neoforged/neoforge/(\d+)\.(\d+)\.') { $lo = "neoforge"; $mc = if ($Matches[2] -eq "0") { "1.$($Matches[1])" } else { "1.$($Matches[1]).$($Matches[2])" } }
    if (-not $lo -and $s.startArgs -match 'minecraftforge/forge/([\d.]+)-') { $lo = "forge"; $mc = $Matches[1] }
    @{ loader = $lo; mc = $mc }
}

# ---------- Mods je Spiel ----------
function Get-PalModOrte($s) {
    $w64 = Join-Path $s.pfad "Pal\Binaries\Win64"; $ue = if (Test-Path -LiteralPath (Join-Path $w64 "ue4ss")) { Join-Path $w64 "ue4ss" } else { $w64 }
    @{ pak = (Join-Path $s.pfad "Pal\Content\Paks\~mods"); logic = (Join-Path $s.pfad "Pal\Content\Paks\LogicMods"); lua = (Join-Path $ue "Mods"); ue4ss = $ue; w64 = $w64 }
}
function Get-SpielModListe($s) {
    switch ($s.spiel) {
        "minecraft" { $info = Get-McLoaderInfo $s
            $l = @(foreach ($o in "mods", "plugins") { Get-ChildItem -LiteralPath (Join-Path $s.pfad $o) -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '\.jar(\.disabled)?$' } | Sort-Object Name | ForEach-Object {
                @{ datei = $_.Name; ordner = $o; name = ($_.Name -replace '\.disabled$', ''); aktiv = ($_.Name -notmatch '\.disabled$'); mb = [math]::Round($_.Length / 1MB, 1); stand = $_.LastWriteTime.ToString("s") } } })
            return @{ mods = $l; loader = $info.loader; mc = $info.mc; pluginOrdner = ($info.loader -in "paper", "spigot") } }
        "palworld" { $o = Get-PalModOrte $s
            $paks = @(foreach ($k in @(@("pak", $o.pak), @("pak", "$($o.pak)_aus"), @("logic", $o.logic), @("logic", "$($o.logic)_aus"))) { Get-ChildItem -LiteralPath $k[1] -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in ".pak", ".utoc", ".ucas" -and $_.Extension -eq ".pak" } | ForEach-Object {
                @{ art = $k[0]; datei = $_.Name; name = $_.BaseName; aktiv = ($k[1] -notlike "*_aus"); mb = [math]::Round($_.Length / 1MB, 1); stand = $_.LastWriteTime.ToString("s") } } })
            $txt = Join-Path $o.lua "mods.txt"; $an = @{}; if (Test-Path -LiteralPath $txt) { foreach ($z in Get-Content -LiteralPath $txt) { if ($z -match '^\s*([^;:]+?)\s*:\s*([01])') { $an[$Matches[1]] = $Matches[2] -eq "1" } } }
            $lua = @(Get-ChildItem -LiteralPath $o.lua -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne "shared" } | ForEach-Object {
                $aktiv = if ($an.ContainsKey($_.Name)) { $an[$_.Name] } else { Test-Path -LiteralPath (Join-Path $_.FullName "enabled.txt") }
                $cfg = @(Get-ChildItem -LiteralPath $_.FullName -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in ".lua", ".json", ".jsonc", ".ini", ".txt", ".toml", ".cfg" -and $_.Name -notin "main.lua", "enabled.txt" -and $_.FullName -notmatch '\\Scripts\\(?!config)' } | Select-Object -First 15 | ForEach-Object { Get-RelPfad $s.pfad $_.FullName })
                @{ art = "lua"; datei = $_.Name; name = $_.Name; aktiv = [bool]$aktiv; dateien = $cfg } })
            $ueda = (Test-Path -LiteralPath (Join-Path $o.w64 "dwmapi.dll")) -and (Test-Path -LiteralPath (Join-Path $o.ue4ss "UE4SS.dll"))
            return @{ mods = @($paks + $lua); ue4ss = $ueda; luaOrdner = (Get-RelPfad $s.pfad $o.lua) } }
        "7d2d" { $l = @(foreach ($k in @(@($true, "Mods"), @($false, "Mods_deaktiviert"))) { Get-ChildItem -LiteralPath (Join-Path $s.pfad $k[1]) -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                $mi = Join-Path $_.FullName "ModInfo.xml"; $x = $null; try { $x = [xml](Get-Content -LiteralPath $mi -Raw) } catch {}
                $wert = { param($n) $e = $x.SelectSingleNode("//$n"); if ($e) { [string]$e.value } else { "" } }
                $cfg = @(Get-ChildItem -LiteralPath $_.FullName -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in ".xml", ".txt", ".json", ".ini", ".cfg" -and $_.Name -ne "ModInfo.xml" } | Select-Object -First 30 | ForEach-Object { Get-RelPfad $s.pfad $_.FullName })
                @{ datei = $_.Name; name = $(if ($x) { $n = & $wert "DisplayName"; if (-not $n) { $n = & $wert "Name" }; $n } else { $_.Name }); version = $(if ($x) { & $wert "Version" } else { "" }); autor = $(if ($x) { & $wert "Author" } else { "" })
                    beschreibung = $(if ($x) { & $wert "Description" } else { "" }); aktiv = $k[0]; dll = [bool](Get-ChildItem -LiteralPath $_.FullName -Filter *.dll -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1); dateien = $cfg; ordner = $k[1] } } })
            $eac = (Get-7dWerte $s)["EACEnabled"]; return @{ mods = $l; eac = $eac } }
        "fs25" { $cfg = $null; try { $cfg = [xml](Get-Content -LiteralPath (Join-Path $s.datenPfad "dedicated_server\dedicatedServerConfig.xml") -Raw) } catch {}
            $aktiv = @(if ($cfg) { $cfg.gameserver.mods.mod | ForEach-Object { [string]$_.filename } })
            $l = @(Get-ChildItem -LiteralPath (Join-Path $s.datenPfad "mods") -ErrorAction SilentlyContinue | Where-Object { $_.Extension -eq ".zip" -or $_.PSIsContainer } | Sort-Object Name | ForEach-Object {
                @{ datei = $_.Name; name = $_.BaseName; aktiv = ($aktiv -contains $_.BaseName -or $aktiv -contains $_.Name); mb = $(if ($_.PSIsContainer) { $null } else { [math]::Round($_.Length / 1MB, 1) }); stand = $_.LastWriteTime.ToString("s") } })
            return @{ mods = $l } }
    }
    @{ mods = @() }
}
function Add-SpielMod($s, $tmp, $name, $ich) {
    if (Get-SpielProzess $s) { throw "Bitte den Server zuerst stoppen" }
    $ext = [IO.Path]::GetExtension($name).ToLower()
    switch ($s.spiel) {
        "minecraft" { if ($ext -ne ".jar") { throw "Bitte eine .jar-Datei hochladen" }; $info = Get-McLoaderInfo $s
            $o = Join-Path $s.pfad $(if ($info.loader -in "paper", "spigot") { "plugins" } else { "mods" }); New-Item -ItemType Directory -Force -Path $o | Out-Null; Copy-Item -LiteralPath $tmp -Destination (Join-Path $o $name) -Force
            Write-Log "Mod hochgeladen: $($s.name) $name (von $ich)"; return "$name installiert. Gilt beim nächsten Start." }
        "fs25" { if ($ext -ne ".zip") { throw "FS25-Mods sind .zip-Dateien" }; $o = Join-Path $s.datenPfad "mods"; New-Item -ItemType Directory -Force -Path $o | Out-Null; Copy-Item -LiteralPath $tmp -Destination (Join-Path $o $name) -Force
            Write-Log "FS25-Mod hochgeladen: $name (von $ich)"; return "$name liegt im Mod-Ordner. Aktivieren in der Giants-Weboberfläche unter Mods bzw. beim Spielstand." }
        "palworld" { $o = Get-PalModOrte $s
            if ($ext -eq ".pak") { New-Item -ItemType Directory -Force -Path $o.pak | Out-Null; Copy-Item -LiteralPath $tmp -Destination (Join-Path $o.pak $name) -Force; Write-Log "Palworld-Mod: $name (von $ich)"; return "$name nach ~mods kopiert." }
            if ($ext -ne ".zip") { throw "Bitte .pak oder .zip hochladen" }
            $zip = [IO.Compression.ZipFile]::OpenRead($tmp); try { $eintr = @($zip.Entries | ForEach-Object { $_.FullName }) } finally { $zip.Dispose() }
            $tmpd = Join-Path $UploadOrdner ("mod_" + [guid]::NewGuid().ToString("N")); [void](Expand-SicheresZip $tmp $tmpd)
            try {
                $palOrdner = Get-ChildItem -LiteralPath $tmpd -Directory -Recurse | Where-Object { $_.Name -eq "Pal" -and ((Test-Path -LiteralPath (Join-Path $_.FullName "Content")) -or (Test-Path -LiteralPath (Join-Path $_.FullName "Binaries"))) } | Select-Object -First 1
                if ($palOrdner) { robocopy $palOrdner.FullName (Join-Path $s.pfad "Pal") /E /NFL /NDL /NJH /NJS | Out-Null; Write-Log "Palworld-Mod (Pal-Struktur): $name (von $ich)"; return "$name in die Pal-Ordnerstruktur entpackt." }
                $mainLua = Get-ChildItem -LiteralPath $tmpd -Recurse -File -Filter "main.lua" | Where-Object { $_.Directory.Name -eq "Scripts" } | Select-Object -First 1
                if ($mainLua) { if (-not (Test-Path -LiteralPath $o.lua)) { throw "UE4SS ist nicht installiert. Bitte zuerst 'UE4SS installieren'." }
                    $modDir = $mainLua.Directory.Parent; $zielM = Join-Path $o.lua $modDir.Name; robocopy $modDir.FullName $zielM /E /NFL /NDL /NJH /NJS | Out-Null
                    Set-PalLuaMod $s $modDir.Name $true; Write-Log "Palworld-Lua-Mod: $($modDir.Name) (von $ich)"; return "Lua-Mod $($modDir.Name) installiert und eingeschaltet." }
                $pk = @(Get-ChildItem -LiteralPath $tmpd -Recurse -File | Where-Object { $_.Extension -in ".pak", ".utoc", ".ucas" })
                if ($pk.Count) { $logic = @($pk | Where-Object { $_.FullName -match 'LogicMods' }); foreach ($p in $pk) { $z = if ($logic -contains $p) { $o.logic } else { $o.pak }; New-Item -ItemType Directory -Force -Path $z | Out-Null; Copy-Item -LiteralPath $p.FullName -Destination $z -Force }
                    Write-Log "Palworld-PAK-Mod aus ZIP: $name ($($pk.Count) Dateien, von $ich)"; return "$($pk.Count) PAK-Datei(en) installiert." }
                throw "In der ZIP habe ich weder .pak-Dateien noch einen Lua-Mod (Scripts\main.lua) noch eine Pal-Ordnerstruktur gefunden."
            } finally { Remove-Item -LiteralPath $tmpd -Recurse -Force -ErrorAction SilentlyContinue } }
        "7d2d" { if ($ext -ne ".zip") { throw "Bitte den Mod als .zip hochladen" }
            $tmpd = Join-Path $UploadOrdner ("mod_" + [guid]::NewGuid().ToString("N")); [void](Expand-SicheresZip $tmp $tmpd)
            try { $mis = @(Get-ChildItem -LiteralPath $tmpd -Recurse -File -Filter "ModInfo.xml"); if (-not $mis.Count) { throw "Keine ModInfo.xml in der ZIP gefunden" }
                $ziel = Join-Path $s.pfad "Mods"; New-Item -ItemType Directory -Force -Path $ziel | Out-Null; $namen = @()
                foreach ($mi in $mis) { $d = $mi.Directory; $zz = Join-Path $ziel $d.Name; if (Test-Path -LiteralPath $zz) { Remove-InPapierkorb $zz }; robocopy $d.FullName $zz /E /NFL /NDL /NJH /NJS | Out-Null; $namen += $d.Name }
                Write-Log "7D2D-Mod: $($namen -join ', ') (von $ich)"; return "Installiert: $($namen -join ', '). Gilt beim nächsten Start." } finally { Remove-Item -LiteralPath $tmpd -Recurse -Force -ErrorAction SilentlyContinue } }
    }
    throw "Für dieses Spiel gibt es keine Mods"
}
function Set-PalLuaMod($s, $name, $an) {
    $o = Get-PalModOrte $s; $txt = Join-Path $o.lua "mods.txt"; $z = @(if (Test-Path -LiteralPath $txt) { Get-Content -LiteralPath $txt } else { @() }); $gef = $false
    $z = @($z | ForEach-Object { if ($_ -match "^\s*$([regex]::Escape($name))\s*:") { $gef = $true; "$name : $(if ($an) { 1 } else { 0 })" } else { $_ } })
    if (-not $gef) { $idx = [array]::FindIndex([string[]]$z, [Predicate[string]]{ param($x) $x -match '^\s*Keybinds\s*:' }); $neu = "$name : $(if ($an) { 1 } else { 0 })"; if ($idx -ge 0) { $z = @($z[0..($idx - 1)]) + $neu + @($z[$idx..($z.Count - 1)]) } else { $z += $neu } }
    [IO.File]::WriteAllLines($txt, [string[]]$z, (New-Object Text.UTF8Encoding $false))
    $en = Join-Path (Join-Path $o.lua $name) "enabled.txt"; if (-not $an -and (Test-Path -LiteralPath $en)) { Remove-Item -LiteralPath $en -Force }
}
function Invoke-SpielMods($ctx, $s, $b, $post, $ich) {
    if (-not $post) { Send-Json $ctx (Get-SpielModListe $s); return }
    $ak = [string]$b.aktion
    if ($ak -eq "modrinth") { Send-Json $ctx @{ meldung = (Install-ModrinthMod $s ([string]$b.projekt) $ich) }; return }
    if ($ak -eq "ue4ss") { Send-Json $ctx @{ meldung = (Install-PalUe4ss $s $ich) }; return }
    if (Get-SpielProzess $s) { Send-Text $ctx 409 "Bitte den Server zuerst stoppen"; return }
    $d = Get-SichererName ([string]$b.datei); if (-not $d) { throw "Mod fehlt" }
    switch ($s.spiel) {
        "minecraft" { $o = Join-Path $s.pfad $(if ([string]$b.ordner -eq "plugins") { "plugins" } else { "mods" }); $f = Join-Path $o $d; if (-not (Test-Path -LiteralPath $f)) { throw "Mod nicht gefunden" }
            if ($ak -eq "loeschen") { Remove-InPapierkorb $f; Write-Log "Mod geloescht: $($s.name) $d (von $ich)"; Send-Json $ctx @{ meldung = "$d in den Papierkorb verschoben" }; return }
            $neu = if ($d -like "*.disabled") { $d -replace '\.disabled$', '' } else { "$d.disabled" }; Rename-Item -LiteralPath $f -NewName $neu; Write-Log "Mod $($s.name): $d -> $neu (von $ich)"
            Send-Json $ctx @{ meldung = "Mod $(if ($neu -like '*.disabled') { 'deaktiviert' } else { 'aktiviert' }). Gilt beim nächsten Start." }; return }
        "palworld" { $o = Get-PalModOrte $s
            if ([string]$b.art -eq "lua") { $f = Join-Path $o.lua $d; if (-not (Test-Path -LiteralPath $f)) { throw "Mod nicht gefunden" }
                if ($ak -eq "loeschen") { Remove-InPapierkorb $f; Set-PalLuaMod $s $d $false; Send-Json $ctx @{ meldung = "$d in den Papierkorb verschoben" }; return }
                $an = -not [bool]$b.aktiv; Set-PalLuaMod $s $d $an; Write-Log "Palworld-Lua-Mod $d -> $an (von $ich)"; Send-Json $ctx @{ meldung = "$d $(if ($an) { 'eingeschaltet' } else { 'ausgeschaltet' })" }; return }
            $basis = if ([string]$b.art -eq "logic") { $o.logic } else { $o.pak }; $an = Join-Path $basis $d; $aus = Join-Path "$basis`_aus" $d
            $f = if (Test-Path -LiteralPath $an) { $an } elseif (Test-Path -LiteralPath $aus) { $aus } else { throw "Mod nicht gefunden" }
            if ($ak -eq "loeschen") { Remove-InPapierkorb $f; Send-Json $ctx @{ meldung = "$d in den Papierkorb verschoben" }; return }
            $ziel = if ($f -eq $an) { $aus } else { $an }; New-Item -ItemType Directory -Force -Path (Split-Path $ziel) | Out-Null; Move-Item -LiteralPath $f -Destination $ziel -Force
            Write-Log "Palworld-PAK $d $(if ($ziel -eq $an) { 'an' } else { 'aus' }) (von $ich)"; Send-Json $ctx @{ meldung = "$d $(if ($ziel -eq $an) { 'eingeschaltet' } else { 'ausgeschaltet' })" }; return }
        "7d2d" { $an = Join-Path $s.pfad "Mods\$d"; $aus = Join-Path $s.pfad "Mods_deaktiviert\$d"; $f = if (Test-Path -LiteralPath $an) { $an } elseif (Test-Path -LiteralPath $aus) { $aus } else { throw "Mod nicht gefunden" }
            if ($ak -eq "loeschen") { Remove-InPapierkorb $f; Write-Log "7D2D-Mod geloescht: $d (von $ich)"; Send-Json $ctx @{ meldung = "$d in den Papierkorb verschoben" }; return }
            $ziel = if ($f -eq $an) { $aus } else { $an }; New-Item -ItemType Directory -Force -Path (Split-Path $ziel) | Out-Null; Move-Item -LiteralPath $f -Destination $ziel
            Write-Log "7D2D-Mod $d $(if ($ziel -eq $an) { 'an' } else { 'aus' }) (von $ich)"; Send-Json $ctx @{ meldung = "$d $(if ($ziel -eq $an) { 'eingeschaltet' } else { 'ausgeschaltet' }). Gilt beim nächsten Start." }; return }
        "fs25" { $f = Join-Path $s.datenPfad "mods\$d"; if (-not (Test-Path -LiteralPath $f)) { throw "Mod nicht gefunden" }
            if ($ak -eq "loeschen") { Remove-InPapierkorb $f; Write-Log "FS25-Mod geloescht: $d (von $ich)"; Send-Json $ctx @{ meldung = "$d in den Papierkorb verschoben" }; return } }
    }
    throw "Unbekannte Aktion"
}
function Find-ModrinthMods($s, $text) {
    $info = Get-McLoaderInfo $s; $lo = if ($info.loader -in "paper", "spigot") { "paper" } else { $info.loader }
    $typ = if ($lo -eq "paper") { "plugin" } else { "mod" }
    $facets = @(@("project_type:$typ"), @("server_side:required", "server_side:optional")); if ($lo -and $lo -ne "vanilla") { $facets += , @("categories:$lo") }; if ($info.mc) { $facets += , @("versions:$($info.mc)") }
    $url = "https://api.modrinth.com/v2/search?limit=25&query=$([uri]::EscapeDataString($text))&facets=$([uri]::EscapeDataString((ConvertTo-Json -InputObject $facets -Compress)))"
    $r = Invoke-RestMethod $url -Headers $UA -TimeoutSec 20
    @{ loader = $lo; mc = $info.mc; treffer = @($r.hits | ForEach-Object { @{ id = $_.project_id; slug = $_.slug; titel = $_.title; text = $_.description; autor = $_.author; downloads = $_.downloads; icon = $_.icon_url; server = $_.server_side; client = $_.client_side } }) }
}
function Install-ModrinthMod($s, $projekt, $ich) {
    if (Get-SpielProzess $s) { throw "Bitte den Server zuerst stoppen" }
    if ($projekt -notmatch '^[A-Za-z0-9_\-]{2,64}$') { throw "Ungültige Projekt-ID" }
    $info = Get-McLoaderInfo $s; $lo = if ($info.loader -in "paper", "spigot") { "paper" } else { $info.loader }
    $loaders = if ($lo -eq "paper") { '["paper","spigot","bukkit"]' } else { ConvertTo-Json -InputObject @([string]$lo) -Compress }
    $gv = [uri]::EscapeDataString((ConvertTo-Json -InputObject @([string]$info.mc) -Compress)); $lq = [uri]::EscapeDataString($loaders)
    $v = @(Invoke-RestMethod ("https://api.modrinth.com/v2/project/$projekt/version?loaders=" + $lq + "&game_versions=" + $gv) -Headers $UA -TimeoutSec 20)
    if (-not $v.Count) { throw "Keine passende Version für $lo $($info.mc) gefunden" }
    $ver = @($v | Where-Object { $_.version_type -eq "release" } | Select-Object -First 1); if (-not $ver) { $ver = $v[0] } else { $ver = $ver[0] }
    $f = @($ver.files | Where-Object { $_.primary }) ; if (-not $f) { $f = @($ver.files) }; $f = $f[0]
    $o = Join-Path $s.pfad $(if ($lo -eq "paper") { "plugins" } else { "mods" }); New-Item -ItemType Directory -Force -Path $o | Out-Null
    $ziel = Join-Path $o (Get-SichererName $f.filename); Invoke-WebRequest $f.url -OutFile $ziel -UseBasicParsing -Headers $UA -TimeoutSec 300
    $sha = (Get-FileHash -LiteralPath $ziel -Algorithm SHA1).Hash.ToLower(); if ($f.hashes.sha1 -and $sha -ne $f.hashes.sha1) { Remove-Item -LiteralPath $ziel -Force; throw "Prüfsumme stimmt nicht, Download verworfen" }
    $abh = @($ver.dependencies | Where-Object { $_.dependency_type -eq "required" -and $_.project_id } | ForEach-Object { $_.project_id })
    $hinweis = ""; if ($abh.Count) { try { $namen = @(Invoke-RestMethod "https://api.modrinth.com/v2/projects?ids=$([uri]::EscapeDataString((ConvertTo-Json -InputObject @($abh) -Compress)))" -Headers $UA -TimeoutSec 20 | ForEach-Object { $_.title }); $hinweis = " Benötigt zusätzlich: $($namen -join ', ')." } catch {} }
    Write-Log "Modrinth-Mod installiert: $($s.name) $($f.filename) (von $ich)"; "$($f.filename) installiert.$hinweis"
}
function Install-PalUe4ss($s, $ich) {
    if (Get-SpielProzess $s) { throw "Bitte den Server zuerst stoppen" }
    $o = Get-PalModOrte $s; $zip = Join-Path $UploadOrdner "UE4SS-Palworld.zip"
    $r = Invoke-RestMethod "https://api.github.com/repos/Okaetsu/RE-UE4SS/releases/tags/experimental-palworld" -Headers $UA -TimeoutSec 20
    $a = $r.assets | Where-Object { $_.name -eq "UE4SS-Palworld.zip" } | Select-Object -First 1; if (-not $a) { throw "UE4SS-Paket für Palworld nicht gefunden" }
    Invoke-WebRequest $a.browser_download_url -OutFile $zip -UseBasicParsing -Headers $UA -TimeoutSec 300
    $n = Expand-SicheresZip $zip $o.w64; Remove-Item -LiteralPath $zip -Force
    Write-Log "UE4SS fuer Palworld installiert ($n Dateien, $($r.name), von $ich)"; "UE4SS installiert ($n Dateien). Lua-Mods kommen nach $(Get-RelPfad $s.pfad (Get-PalModOrte $s).lua)."
}

# ---------- Root-Server neu starten ----------
$WiederanlaufDatei = Join-Path $Daten "wiederanlauf.json"
$RootNeustart = $null
function Request-RootNeustart($minuten, $ich) {
    if ($script:RootNeustart) { throw "Ein Root-Neustart ist schon geplant" }
    $ark = @(); foreach ($n in @($Verwaltet.Keys)) { $i = Get-ServerInfo $n; if ($i -and (Get-ServerProzess $i.Exe)) { $ark += $n } }
    $spiele = @($SpielServer | Where-Object { Get-SpielProzess $_ } | ForEach-Object { $_.id })
    (ConvertTo-Json -InputObject @{ zeit = (Get-Date).ToString("s"); ark = $ark; spiele = $spiele; von = $ich } -Compress) | Set-Content -LiteralPath $WiederanlaufDatei -Encoding UTF8
    foreach ($n in $ark) { try { [void](Request-EigenerStopp $n $minuten "Root-Neustart von $ich") } catch { Write-Log "Root-Neustart: Stopp $n fehlgeschlagen: $($_.Exception.Message)" } }
    foreach ($id in $spiele) { $s = Get-SpielServer $id; try { [void](Request-SpielStopp $s $minuten "Root-Neustart von $ich") } catch {} }
    $script:RootNeustart = @{ ab = (Get-Date).AddMinutes($minuten); von = $ich; ark = $ark; spiele = $spiele }
    Write-Log "ROOT-NEUSTART angefordert von $ich in $minuten min. Laufende Server: ARK $($ark -join ', ') / Spiele $($spiele -join ', ')"
    "Root-Neustart in $minuten min geplant. $($ark.Count + $spiele.Count) laufende Server werden gestoppt und danach wieder gestartet."
}
function Stop-RootNeustart($ich) {
    if (-not $script:RootNeustart) { return "Es ist kein Root-Neustart geplant" }
    $r = $script:RootNeustart; $script:RootNeustart = $null; Remove-Item -LiteralPath $WiederanlaufDatei -Force -ErrorAction SilentlyContinue
    # alles, was gestoppt werden sollte, wieder auf "an"
    foreach ($n in $r.ark) { if ($Verwaltet[$n]) { $Verwaltet[$n].soll = "an"; $Verwaltet[$n].phase = "" } }; Save-Verwaltung
    foreach ($id in $r.spiele) { $s = Get-SpielServer $id; if ($s) { Set-Wert $s "soll" "an"; (Get-SpielLauf $id).phase = "" } }; Save-Spiele
    Write-Log "Root-Neustart abgebrochen von $ich"; "Root-Neustart abgebrochen. Server, die schon aus sind, starten gleich wieder."
}
function Get-RootNeustartStatus { if (-not $script:RootNeustart) { return $null }; $r = $script:RootNeustart
    $noch = @(@($r.ark | Where-Object { $i = Get-ServerInfo $_; $i -and (Get-ServerProzess $i.Exe) }) + @($r.spiele | Where-Object { $s = Get-SpielServer $_; $s -and (Get-SpielProzess $s) }))
    @{ ab = $r.ab.ToString("s"); von = $r.von; laufenNoch = $noch } }
function Invoke-RootNeustart {
    if (-not $script:RootNeustart) { return }; $r = $script:RootNeustart; $jetzt = Get-Date
    if ($jetzt -lt $r.ab) { return }
    $st = Get-RootNeustartStatus
    if ($st.laufenNoch.Count -and $jetzt -lt $r.ab.AddMinutes(8)) { return }
    if ($st.laufenNoch.Count) { Write-Log "Root-Neustart: $($st.laufenNoch -join ', ') laufen nach 8 min noch, starte trotzdem neu" }
    Write-Log "ROOT-NEUSTART jetzt (angefordert von $($r.von))"; $script:RootNeustart = $null
    Start-Process "shutdown.exe" -ArgumentList "/r /t 10 /d p:4:1 /c `"Nightwish Servermanager: Neustart angefordert von $($r.von)`"" -WindowStyle Hidden
}
# Beim Start des Managers: nach einem Root-Neustart alles wieder hochfahren, was vorher lief
function Invoke-Wiederanlauf {
    if (-not (Test-Path -LiteralPath $WiederanlaufDatei)) { return }
    try { $w = Get-Content -LiteralPath $WiederanlaufDatei -Raw | ConvertFrom-Json } catch { Remove-Item -LiteralPath $WiederanlaufDatei -Force; return }
    if (-not $BootStart -or ((Get-Date) - [datetime]$w.zeit).TotalMinutes -gt 120) { if (-not $script:RootNeustart) { Remove-Item -LiteralPath $WiederanlaufDatei -Force }; return }
    foreach ($n in @($w.ark)) { if ($Verwaltet[$n]) { $Verwaltet[$n].soll = "an"; $Verwaltet[$n].wiederanlauf = $true } }; Save-Verwaltung
    foreach ($id in @($w.spiele)) { $s = Get-SpielServer $id; if ($s) { Set-Wert $s "soll" "an"; (Get-SpielLauf $id).wiederanlauf = $true } }; Save-Spiele
    Remove-Item -LiteralPath $WiederanlaufDatei -Force
    Write-Log "Wiederanlauf nach Root-Neustart: ARK $(@($w.ark) -join ', ') / Spiele $(@($w.spiele) -join ', ')"
}

# ---------- Server-Umzug (Ordner auf ein anderes Laufwerk/in einen anderen Ordner verschieben) ----------
$UmzugJobs = @{}   # Schluessel "ark:<Name>" oder Spiel-id -> @{ ps; handle; alt; neu; gesamt; kopiert; seit; von; loeschen; text }
function Get-OrdnerGroesse($p) { $s = 0; foreach ($f in [IO.Directory]::EnumerateFiles($p, "*", [IO.SearchOption]::AllDirectories)) { try { $s += (New-Object IO.FileInfo $f).Length } catch {} }; $s }
function Get-UmzugStatus($schl) { $j = $UmzugJobs[$schl]; if (-not $j) { return $null }
    @{ ziel = $j.neu; gesamtGB = [math]::Round($j.gesamt / 1GB, 1); kopiertGB = [math]::Round($j.kopiert / 1GB, 1); seit = $j.seit.ToString("s"); text = $j.text } }
function Start-ServerUmzug($schl, $name, $alt, $neu, $loeschen, $ich) {
    if ($UmzugJobs.Count) { throw "Es läuft schon ein Umzug, bitte warten" }
    $neu = ([string]$neu).Trim().TrimEnd('\'); if ($neu -notmatch '^[A-Za-z]:\\.+') { throw "Bitte einen vollständigen Zielordner angeben, z. B. E:\ARK Server\Name" }
    $alt = [IO.Path]::GetFullPath($alt).TrimEnd('\'); $neu = [IO.Path]::GetFullPath($neu).TrimEnd('\')
    if ($neu -eq $alt) { throw "Ziel und Quelle sind gleich" }
    if ($neu.StartsWith($alt + '\', [StringComparison]::OrdinalIgnoreCase) -or $alt.StartsWith($neu + '\', [StringComparison]::OrdinalIgnoreCase)) { throw "Das Ziel darf nicht im alten Ordner liegen (und umgekehrt)" }
    if (-not (Test-Path -LiteralPath $alt)) { throw "Der alte Ordner $alt existiert nicht" }
    if ((Test-Path -LiteralPath $neu) -and @(Get-ChildItem -LiteralPath $neu -Force | Select-Object -First 1).Count) { throw "Der Zielordner $neu ist nicht leer" }
    $lw = $neu.Substring(0, 2); if (-not (Test-Path -LiteralPath "$lw\")) { throw "Laufwerk $lw gibt es nicht" }
    $gesamt = Get-OrdnerGroesse $alt; $gleichesLw = $lw -eq $alt.Substring(0, 2)
    if (-not $gleichesLw) { $frei = (Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$lw'").FreeSpace; if ($frei -lt $gesamt * 1.05 + 1GB) { throw "Auf $lw ist zu wenig Platz frei ($([math]::Round($frei / 1GB)) GB frei, gebraucht $([math]::Round($gesamt / 1GB, 1)) GB)" } }
    $logf = Join-Path $Daten "umzug_$($name -replace '[^\w\-]', '_').log"
    "[$(Get-Date -f 'yyyy-MM-dd HH:mm:ss')] Umzug $name von $alt nach $neu (von $ich)" | Set-Content -LiteralPath $logf -Encoding UTF8
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript({ param($alt, $neu, $gleichesLw, $loeschen, $logf)
        function L($t) { Add-Content -LiteralPath $logf -Value "[$(Get-Date -f 'HH:mm:ss')] $t" -Encoding UTF8 }
        try {
            New-Item -ItemType Directory -Force -Path (Split-Path $neu) | Out-Null
            if ($gleichesLw) { if (Test-Path -LiteralPath $neu) { Remove-Item -LiteralPath $neu -Force }; Move-Item -LiteralPath $alt -Destination $neu; L "Auf demselben Laufwerk verschoben"; return @{ ok = $true; altBleibt = $null } }
            L "Kopiere mit robocopy…"
            $null = & robocopy.exe $alt $neu /E /COPY:DAT /DCOPY:DAT /R:2 /W:2 /MT:16 /NP /NFL /NDL /NJH "/UNILOG+:$logf"
            $code = $LASTEXITCODE; L "robocopy beendet mit Code $code"; if ($code -ge 8) { throw "robocopy meldet Fehler (Code $code), Details im Log" }
            $a = @(Get-ChildItem -LiteralPath $alt -Recurse -File -Force); $n = @(Get-ChildItem -LiteralPath $neu -Recurse -File -Force)
            $sa = ($a | Measure-Object Length -Sum).Sum; $sn = ($n | Measure-Object Length -Sum).Sum
            L "Prüfung: alt $($a.Count) Dateien / $sa Bytes, neu $($n.Count) Dateien / $sn Bytes"
            if ($a.Count -ne $n.Count -or $sa -ne $sn) { throw "Prüfung fehlgeschlagen: Anzahl oder Größe stimmt nicht. Der alte Ordner bleibt unverändert." }
            if ($loeschen) { Add-Type -AssemblyName Microsoft.VisualBasic; [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($alt, 'OnlyErrorDialogs', 'SendToRecycleBin'); L "Alter Ordner in den Papierkorb verschoben"; return @{ ok = $true; altBleibt = $null } }
            $umb = "$alt" + "_alt_" + (Get-Date -f 'yyyyMMdd-HHmm'); Rename-Item -LiteralPath $alt -NewName (Split-Path $umb -Leaf); L "Alter Ordner umbenannt in $umb"
            @{ ok = $true; altBleibt = $umb }
        } catch { L "FEHLER: $($_.Exception.Message)"; @{ ok = $false; fehler = $_.Exception.Message } } })
    [void]$ps.AddArgument($alt).AddArgument($neu).AddArgument($gleichesLw).AddArgument([bool]$loeschen).AddArgument($logf)
    $UmzugJobs[$schl] = @{ ps = $ps; handle = $ps.BeginInvoke(); alt = $alt; neu = $neu; gesamt = $gesamt; kopiert = 0; seit = Get-Date; von = $ich; name = $name; text = "wird kopiert"; logf = $logf; gemessen = Get-Date }
    Write-Log "Umzug gestartet: $name $alt -> $neu ($([math]::Round($gesamt / 1GB, 1)) GB, von $ich)"
    "Umzug von $name gestartet ($([math]::Round($gesamt / 1GB, 1)) GB). Der Server bleibt solange gesperrt."
}
# FS25: Aufgabe und Windows-Deinstallationseintrag auf den neuen Ordner umstellen
function Update-FsInstallPfad($alt, $neu) {
    try { $tk = Get-ScheduledTask -TaskName "Nightwish FS25 Dedicated" -ErrorAction Stop; $ak = $tk.Actions[0]
        $neuAk = New-ScheduledTaskAction -Execute ($ak.Execute -replace [regex]::Escape($alt), $neu) -WorkingDirectory ($ak.WorkingDirectory -replace [regex]::Escape($alt), $neu)
        Set-ScheduledTask -TaskName "Nightwish FS25 Dedicated" -Action $neuAk | Out-Null; Write-Log "Umzug FS25: Aufgabe zeigt jetzt auf $($neuAk.Execute)" } catch { Write-Log "Umzug FS25: Aufgabe nicht angepasst: $($_.Exception.Message)" }
    foreach ($rk in "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\FarmingSimulator2025_is1", "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\FarmingSimulator2025_is1") {
        if (-not (Test-Path $rk)) { continue }; $e = Get-ItemProperty $rk
        foreach ($pr in $e.PSObject.Properties) { if ($pr.Name -notlike "PS*" -and $pr.Value -is [string] -and $pr.Value.IndexOf($alt, [StringComparison]::OrdinalIgnoreCase) -ge 0) { Set-ItemProperty $rk -Name $pr.Name -Value ($pr.Value -replace [regex]::Escape($alt), $neu) } }
        Write-Log "Umzug FS25: Deinstallationseintrag angepasst" }
}function Invoke-UmzugAufsicht {
    foreach ($schl in @($UmzugJobs.Keys)) { $j = $UmzugJobs[$schl]
        if (-not $j.handle.IsCompleted) { if (((Get-Date) - $j.gemessen).TotalSeconds -ge 20 -and (Test-Path -LiteralPath $j.neu)) { $j.gemessen = Get-Date; try { $j.kopiert = Get-OrdnerGroesse $j.neu } catch {} }; continue }
        $erg = try { @($j.ps.EndInvoke($j.handle))[-1] } catch { @{ ok = $false; fehler = $_.Exception.Message } }; $j.ps.Dispose(); $UmzugJobs.Remove($schl)
        if (-not $erg.ok) { Write-Log "Umzug $($j.name) FEHLGESCHLAGEN: $($erg.fehler)"; if ($schl -like "ark:*") { if ($Verwaltet[$j.name]) { $Verwaltet[$j.name].meldung = "Umzug fehlgeschlagen: $($erg.fehler)" } } else { (Get-SpielLauf $schl).meldung = "Umzug fehlgeschlagen: $($erg.fehler)" }; continue }
        if ($schl -like "ark:*") {
            $n = $j.name; $eig = @(if (Test-Path -LiteralPath $EigeneServerDatei) { Get-Content -LiteralPath $EigeneServerDatei -Raw | ConvertFrom-Json } else { @() })
            if (@($eig | Where-Object { $_.Name -eq $n }).Count) { foreach ($e in $eig) { if ($e.Name -eq $n) { $e.ServerPath = $j.neu } }; (ConvertTo-Json -InputObject @($eig) -Depth 5) | Set-Content -LiteralPath $EigeneServerDatei -Encoding UTF8 }
            else { $pl = @(Get-Content -LiteralPath $K.ProfileListe -Raw | ConvertFrom-Json); Copy-Item -LiteralPath $K.ProfileListe -Destination "$($K.ProfileListe).vor_umzug" -Force
                foreach ($e in $pl) { if ($e.Name -eq $n) { $e.ServerPath = $j.neu } }; [IO.File]::WriteAllText($K.ProfileListe, (ConvertTo-Json -InputObject @($pl) -Depth 5), (New-Object Text.UTF8Encoding $false)) }
            if ($Verwaltet[$n]) { $Verwaltet[$n].meldung = "" }
        } else {
            $s = Get-SpielServer $schl
            if ($s) { if ($s.spiel -eq "7d2d") { try { $ud = (Get-7dWerte $s)["UserDataFolder"]; Set-Wert $s "pfad" $j.neu; if ($ud -and $ud.StartsWith($j.alt, [StringComparison]::OrdinalIgnoreCase)) { Set-7dWerte $s ([ordered]@{ UserDataFolder = ($j.neu + $ud.Substring($j.alt.Length)) }) } } catch { Write-Log "Umzug 7D2D UserDataFolder: $($_.Exception.Message)" } }
                if ($s.spiel -eq "fs25") { Update-FsInstallPfad $j.alt $j.neu }
                Set-Wert $s "pfad" $j.neu; Save-Spiele; (Get-SpielLauf $schl).meldung = "" }
        }
        Write-Log "Umzug fertig: $($j.name) liegt jetzt in $($j.neu)$(if ($erg.altBleibt) { ", alter Ordner: $($erg.altBleibt)" })"
    }
}
# ---------- Discord-Benachrichtigungen (Webhook) ----------
# Ereignisse werden aus den Log-Zeilen erkannt (Write-Log ruft Send-LogEreignis auf). Versand im Hintergrund.
$DiscordEreignisse = [ordered]@{
    absturz    = @{ name = "Absturz / Autostart"; farbe = 15158332; muster = '(Spiel-)?Absturz(/Autostart)?:|Abgestuerzt|Abgestürzt' }
    haenger    = @{ name = "Hänger erkannt"; farbe = 15105570; muster = '(Spiel-)?Haenger:' }
    update     = @{ name = "Update fertig"; farbe = 3066993; muster = '(Spiel-)?Update: .* fertig|MC-Installation .* fertig' }
    fehler     = @{ name = "Fehler (Update, Backup, Installation)"; farbe = 15158332; muster = 'FEHLGESCHLAGEN|Backup .*: Fehler|Umzug .* FEHLGESCHLAGEN|Einrichtung .* fehlgeschlagen' }
    start      = @{ name = "Server online"; farbe = 3066993; muster = 'ist bereit' }
    stopp      = @{ name = "Server gestoppt"; farbe = 9807270; muster = 'sauber beendet|hart beendet|Eigenstopp: .* ist aus|Spiel-Stopp: .* ist aus' }
    root       = @{ name = "Root-Neustart"; farbe = 10181046; muster = 'ROOT-NEUSTART|Wiederanlauf nach Root-Neustart|Root-Neustart abgebrochen' }
    speicher   = @{ name = "Wenig Speicherplatz"; farbe = 15105570; muster = '^SPEICHERPLATZ:' }
    sicherheit = @{ name = "Sicherheit (gesperrte Logins)"; farbe = 15158332; muster = 'Login gesperrt|Registrierung mit falschem Einladungscode' }
    verwaltung = @{ name = "Verwaltung (Server angelegt, entfernt, umgezogen, Module)"; farbe = 3447003; muster = 'Server angelegt|Neuer Server .* angelegt|Server entfernt|Umzug fertig|Module geaendert' }
}
$DiscordStandard = @("absturz", "haenger", "update", "fehler", "root", "speicher", "sicherheit")
$DiscordJobs = New-Object System.Collections.ArrayList
function Get-DiscordKonfig {
    $d = $K.Discord
    @{ url = $(if ($d -and $d.url) { [string]$d.url } else { "" }); ereignisse = $(if ($d -and $null -ne $d.ereignisse) { @($d.ereignisse) } else { $DiscordStandard }); name = $(if ($d -and $d.name) { [string]$d.name } else { "Nightwish Servermanager" }) }
}
function Send-Discord($titel, $text, $farbe, [switch]$ohneLog) {
    $dk = Get-DiscordKonfig; if (-not $dk.url) { return }
    $body = ConvertTo-Json -Depth 5 -Compress @{ username = $dk.name; embeds = @(@{ title = $titel; description = ([string]$text).Substring(0, [math]::Min(1800, ([string]$text).Length)); color = $farbe; timestamp = (Get-Date).ToUniversalTime().ToString("o") }) }
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript({ param($u, $b) [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; try { Invoke-RestMethod -Uri $u -Method Post -ContentType "application/json; charset=utf-8" -Body ([Text.Encoding]::UTF8.GetBytes($b)) -TimeoutSec 15 | Out-Null; "ok" } catch { "Fehler: $($_.Exception.Message)" } }).AddArgument($dk.url).AddArgument($body)
    [void]$DiscordJobs.Add(@{ ps = $ps; handle = $ps.BeginInvoke() })
}
$script:DiscordBereit = $true
function Send-LogEreignis($text) {
    if ($text -like "Discord*") { return }
    $dk = Get-DiscordKonfig; if (-not $dk.url) { return }
    if ($text -match 'SaveWorld fehlgeschlagen') { return }   # kommt bei Backups oefter vor, das Backup laeuft trotzdem
    foreach ($id in $DiscordEreignisse.Keys) { $e = $DiscordEreignisse[$id]
        if ($text -match $e.muster) { if ($dk.ereignisse -contains $id) { Send-Discord $e.name ($text -replace '^SPEICHERPLATZ:\s*', '') $e.farbe }; return } }
}
function Invoke-DiscordAufsicht {
    foreach ($j in @($DiscordJobs)) { if ($j.handle.IsCompleted) { $erg = try { ($j.ps.EndInvoke($j.handle) | Out-String).Trim() } catch { "Fehler" }; $j.ps.Dispose(); $DiscordJobs.Remove($j)
        if ($erg -like "Fehler*") { Write-Log "Discord: Senden fehlgeschlagen ($erg)" } } }
}
# Speicherplatz-Waechter: unter Schwelle (config SpeicherWarnungGB, Standard 50 GB) einmal je Laufwerk und 6 Stunden melden
$SpeicherGemeldet = @{}
function Invoke-SpeicherWaechter {
    if ($script:SpeicherNaechste -and (Get-Date) -lt $script:SpeicherNaechste) { return }; $script:SpeicherNaechste = (Get-Date).AddMinutes(10)
    $grenze = [double](Get-KonfigWert "SpeicherWarnungGB" 50)
    foreach ($d in @(Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" -ErrorAction SilentlyContinue)) {
        $frei = [math]::Round($d.FreeSpace / 1GB, 1)
        if ($frei -lt $grenze) { if (-not $SpeicherGemeldet[$d.DeviceID] -or ((Get-Date) - $SpeicherGemeldet[$d.DeviceID]).TotalHours -ge 6) { $SpeicherGemeldet[$d.DeviceID] = Get-Date
                Write-Log "SPEICHERPLATZ: Laufwerk $($d.DeviceID) $($d.VolumeName) hat nur noch $frei GB frei (Grenze $grenze GB)" } }
        elseif ($SpeicherGemeldet[$d.DeviceID]) { $SpeicherGemeldet.Remove($d.DeviceID) }
    }
}
function Invoke-DiscordApi($ctx, $darf, $ich) {
    if (-not $darf.admin) { Send-Text $ctx 403 "Nur für Admins"; return }
    if ($ctx.Request.HttpMethod -eq "GET") { $dk = Get-DiscordKonfig
        Send-Json $ctx @{ gesetzt = [bool]$dk.url; urlKurz = $(if ($dk.url) { ($dk.url -replace '/[^/]{20,}$', '/••••••') } else { "" }); ereignisse = @($dk.ereignisse); name = $dk.name
            alle = @($DiscordEreignisse.Keys | ForEach-Object { @{ id = $_; name = $DiscordEreignisse[$_].name } }); speicherGB = [double](Get-KonfigWert "SpeicherWarnungGB" 50) }; return }
    $b = Read-Body $ctx
    $d = if ($K.Discord) { $K.Discord } else { [pscustomobject]@{ url = ""; ereignisse = $DiscordStandard; name = "Nightwish Servermanager" } }
    if ($null -ne $b.url) { $u = ([string]$b.url).Trim(); if ($u -and $u -notmatch '^https://(discord\.com|discordapp\.com|ptb\.discord\.com|canary\.discord\.com)/api/webhooks/\d+/[\w\-]+$') { Send-Text $ctx 400 "Das ist keine Discord-Webhook-Adresse (https://discord.com/api/webhooks/…)"; return }; Set-Wert $d "url" $u }
    if ($null -ne $b.ereignisse) { Set-Wert $d "ereignisse" @(@($b.ereignisse) | Where-Object { $DiscordEreignisse.Contains([string]$_) } | ForEach-Object { [string]$_ }) }
    if ($b.name) { Set-Wert $d "name" ([string]$b.name).Trim() }
    if ($K.PSObject.Properties["Discord"]) { $K.Discord = $d } else { $K | Add-Member -NotePropertyName Discord -NotePropertyValue $d }
    if ($null -ne $b.speicherGB) { $g = [math]::Max(1, [double]$b.speicherGB); if ($K.PSObject.Properties["SpeicherWarnungGB"]) { $K.SpeicherWarnungGB = $g } else { $K | Add-Member -NotePropertyName SpeicherWarnungGB -NotePropertyValue $g } }
    Save-Konfig
    if ($b.test) { Send-Discord "Test" "Discord-Benachrichtigungen funktionieren. Ausgelöst von $ich." 3447003; Send-Json $ctx @{ meldung = "Gespeichert, Test-Nachricht wird gesendet" }; return }
    Write-Log "Discord-Einstellungen geaendert von $ich"; Send-Json $ctx @{ meldung = "Gespeichert" }
}
# ---------- regelmaessig (aus Invoke-SpielAufsicht) ----------
function Invoke-WerkzeugAufsicht {
    foreach ($s in @($SpielServer)) { $l = Get-SpielLauf $s.id
        if ($l.installJob) { try { Complete-McInstallation $s } catch { Write-Log "MC-Installation $($s.name): $($_.Exception.Message)" } }
    }
    try { Invoke-RootNeustart } catch { Write-Log "Root-Neustart Fehler: $($_.Exception.Message)" }
    try { Invoke-UmzugAufsicht } catch { Write-Log "Umzug-Aufsicht Fehler: $($_.Exception.Message)" }
    try { Invoke-DiscordAufsicht; Invoke-SpeicherWaechter } catch { Write-Log "Discord/Speicher Fehler: $($_.Exception.Message)" }
}
