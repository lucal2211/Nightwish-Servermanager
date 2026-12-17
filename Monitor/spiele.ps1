# Nightwish Servermanager - gemeinsamer Kern fuer weitere Spiele (Minecraft zuerst, danach Palworld, 7D2D, Nitrox, FS25)
# Wird von monitor.ps1 per Dot-Source geladen. Nutzt Write-Log, Invoke-Rcon, Send-Json, Send-Text, Read-Body, $Daten.
#
# Grundidee wie bei ARK: Server werden ueber WMI gestartet (laufen weiter, wenn der Manager neu startet),
# gesteuert ueber RCON, die Konsole ist das Log des Servers. Erkennung des Prozesses ueber eine Markierung
# in der Befehlszeile (-Dnightwish.id=<id>).

$SpieleDatei = Join-Path $Daten "spiele.json"
$SpielServer = New-Object System.Collections.ArrayList     # Konfiguration (wird gespeichert)
$SpielLauf = @{}                                           # Laufzeit-Zustand je id (nicht gespeichert)
if (Test-Path -LiteralPath $SpieleDatei) { try { foreach ($s0 in @((Get-Content -LiteralPath $SpieleDatei -Raw | ConvertFrom-Json).server)) { if ($s0) { [void]$SpielServer.Add($s0) } } } catch { Write-Log "spiele.json defekt: $($_.Exception.Message)" } }
function Save-Spiele { (ConvertTo-Json -InputObject @{ server = @($SpielServer.ToArray()) } -Depth 8) | Set-Content -LiteralPath $SpieleDatei -Encoding UTF8 }
function Get-SpielServer($id) { $SpielServer | Where-Object { $_.id -eq $id } | Select-Object -First 1 }
function Get-SpielLauf($id) { if (-not $SpielLauf.ContainsKey($id)) { $SpielLauf[$id] = @{ phase = ""; neustarts = (New-Object System.Collections.Generic.List[datetime]); meldung = ""; spieler = @(); online = $false; rconOk = $false } }; $SpielLauf[$id] }
function Set-Wert($obj, $name, $wert) { if ($obj.PSObject.Properties[$name]) { $obj.$name = $wert } else { $obj | Add-Member -NotePropertyName $name -NotePropertyValue $wert } }

# ---------- Minecraft: server.properties ----------
function Get-McProps($s) {
    $f = Join-Path $s.pfad "server.properties"; $p = [ordered]@{}
    if (Test-Path -LiteralPath $f) { foreach ($z in Get-Content -LiteralPath $f) { if ($z -match '^\s*([^#=][^=]*)=(.*)$') { $p[$Matches[1].Trim()] = $Matches[2] } } }
    $p
}
function Set-McProps($s, $werte) {
    $f = Join-Path $s.pfad "server.properties"; $zeilen = @(if (Test-Path -LiteralPath $f) { Get-Content -LiteralPath $f } else { @() })
    $rest = [ordered]@{}; foreach ($k in $werte.Keys) { $rest[$k] = $werte[$k] }
    $neu = foreach ($z in $zeilen) { if ($z -match '^\s*([^#=][^=]*)=(.*)$' -and $rest.Contains($Matches[1].Trim())) { $k = $Matches[1].Trim(); "$k=$($rest[$k])"; $rest.Remove($k) } else { $z } }
    foreach ($k in $rest.Keys) { $neu += "$k=$($rest[$k])" }
    [IO.File]::WriteAllLines($f, [string[]]$neu, (New-Object Text.UTF8Encoding $false))
}
# ---------- Palworld: PalWorldSettings.ini (eine Zeile OptionSettings=(A=1,B="x",...)) + REST-API ----------
function Get-PalIni($s) { Join-Path $s.pfad "Pal\Saved\Config\WindowsServer\PalWorldSettings.ini" }
function Get-PalWerte($s) {
    $w = [ordered]@{}; $f = Get-PalIni $s; if (-not (Test-Path -LiteralPath $f)) { return $w }
    $m = [regex]::Match([IO.File]::ReadAllText($f), 'OptionSettings=\((.*)\)\s*$', "Multiline"); if (-not $m.Success) { return $w }
    # Komma trennt Eintraege, aber nicht innerhalb von "..." oder (...)
    $tiefe = 0; $inQ = $false; $teil = New-Object Text.StringBuilder
    foreach ($ch in $m.Groups[1].Value.ToCharArray()) {
        if ($ch -eq '"') { $inQ = -not $inQ } elseif (-not $inQ -and $ch -eq '(') { $tiefe++ } elseif (-not $inQ -and $ch -eq ')') { $tiefe-- }
        if ($ch -eq ',' -and -not $inQ -and $tiefe -eq 0) { $x = $teil.ToString(); $i = $x.IndexOf('='); if ($i -gt 0) { $w[$x.Substring(0, $i)] = $x.Substring($i + 1) }; [void]$teil.Clear() } else { [void]$teil.Append($ch) }
    }
    $x = $teil.ToString(); $i = $x.IndexOf('='); if ($i -gt 0) { $w[$x.Substring(0, $i)] = $x.Substring($i + 1) }
    $w
}
function Set-PalWerte($s, $neu) {
    $f = Get-PalIni $s; $w = Get-PalWerte $s; foreach ($k in $neu.Keys) { $w[$k] = $neu[$k] }
    $zeile = "OptionSettings=(" + (($w.Keys | ForEach-Object { "$_=$($w[$_])" }) -join ",") + ")"
    $text = [IO.File]::ReadAllText($f); $text = [regex]::Replace($text, 'OptionSettings=\(.*\)\s*$', [Text.RegularExpressions.MatchEvaluator]{ param($mm) $zeile }, "Multiline")
    [IO.File]::WriteAllText($f, $text, (New-Object Text.UTF8Encoding $false))
}
function Invoke-PalRest($s, $pfad, $body = $null, $methode = "GET") {
    $w = Get-PalWerte $s; $pw = ([string]$w["AdminPassword"]).Trim('"'); $port = [int]$w["RESTAPIPort"]
    $h = @{ Authorization = "Basic " + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("admin:$pw")) }
    $u = "http://127.0.0.1:$port/v1/api/$pfad"
    if ($methode -eq "GET") { Invoke-RestMethod -Uri $u -Headers $h -TimeoutSec 8 } else { Invoke-RestMethod -Uri $u -Method Post -Headers $h -ContentType "application/json" -Body $(if ($null -ne $body) { ConvertTo-Json $body -Compress } else { "{}" }) -TimeoutSec 15 }
}
function Get-SpielRcon($s) {
    if (Test-SdSpiel $s.spiel) { return (Get-SdRcon $s) }
    switch ($s.spiel) {
        "minecraft" { $p = Get-McProps $s; if ($p["enable-rcon"] -eq "true") { return @{ port = [int]$p["rcon.port"]; pw = [string]$p["rcon.password"] } } }
        "palworld" { $w = Get-PalWerte $s; if ($w["RCONEnabled"] -eq "True") { return @{ port = [int]$w["RCONPort"]; pw = ([string]$w["AdminPassword"]).Trim('"') } } }
    }
    $null
}

# ---------- Prozess ----------
function Get-SpielProzess($s) {
    if (Test-SdSpiel $s.spiel) { return (Get-SdProzess $s) }
    switch ($s.spiel) {
        "palworld" { $exe = Join-Path $s.pfad "Pal\Binaries\Win64\PalServer-Win64-Shipping-Cmd.exe"; return (Get-CimInstance Win32_Process -Filter "Name='PalServer-Win64-Shipping-Cmd.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.ExecutablePath -eq $exe } | Select-Object -First 1) }
        "fs25" { return (Get-CimInstance Win32_Process -Filter "Name='FarmingSimulator2025Game.exe'" -ErrorAction SilentlyContinue | Select-Object -First 1) }
        "subnautica" { $exe = Join-Path $s.pfad "NitroxServer-Subnautica.exe"; $mehr = @($SpielServer | Where-Object { $_.spiel -eq "subnautica" }).Count -gt 1; return (Get-CimInstance Win32_Process -Filter "Name='NitroxServer-Subnautica.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.ExecutablePath -eq $exe -and (-not $mehr -or $_.CommandLine -like "*--save `"$($s.saveName)`"*") } | Select-Object -First 1) }
        "7d2d" { $exe = Join-Path $s.pfad "7DaysToDieServer.exe"; return (Get-CimInstance Win32_Process -Filter "Name='7DaysToDieServer.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.ExecutablePath -eq $exe } | Select-Object -First 1) }
    }
    Get-CimInstance Win32_Process -Filter "Name='java.exe' OR Name='javaw.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -like "*-Dnightwish.id=$($s.id) *" } | Select-Object -First 1
}
function Get-SpielKonsoleDatei($s) { if (Test-SdSpiel $s.spiel) { return (Get-SdKonsole $s) }; switch ($s.spiel) { "subnautica" { $lg = Get-NxLog $s; return $(if ($lg) { $lg.FullName } else { $null }) } "7d2d" { return (Join-Path $s.pfad "nightwish_server.log") } "fs25" { $lf = @(Get-ChildItem -LiteralPath (Join-Path $s.datenPfad "dedicated_server\logs") -Filter "*.log" -File -ErrorAction SilentlyContinue) + @(Get-Item -LiteralPath (Join-Path $s.datenPfad "log.txt") -ErrorAction SilentlyContinue) | Where-Object { $_ } | Sort-Object LastWriteTime -Descending | Select-Object -First 1; return $(if ($lf) { $lf.FullName } else { $null }) } "minecraft" { return (Join-Path $s.pfad "logs\latest.log") } "palworld" { return (Join-Path $s.pfad "Pal\Saved\Logs\nightwish_konsole.log") } }; $null }
function Get-SpielBefehl($s) {
    if (Test-SdSpiel $s.spiel) { return (Get-SdBefehl $s) }
    switch ($s.spiel) {
        "minecraft" { return "`"$($s.java)`" -Dnightwish.id=$($s.id) $($s.startArgs)" }
        "7d2d" { $log = Get-SpielKonsoleDatei $s; if (Test-Path -LiteralPath $log) { Move-Item -LiteralPath $log -Destination "$log.alt" -Force }
            return "`"$(Join-Path $s.pfad "7DaysToDieServer.exe")`" -logfile `"$log`" -quit -batchmode -nographics -configfile=serverconfig.xml -dedicated $($s.startArgs)" }
        # Ausgabe in eine Datei umleiten, damit es eine Konsole gibt (Palworld schreibt sonst kein Log)
        "palworld" { $exe = Join-Path $s.pfad "Pal\Binaries\Win64\PalServer-Win64-Shipping-Cmd.exe"; $log = Get-SpielKonsoleDatei $s
            New-Item -ItemType Directory -Force -Path (Split-Path $log) | Out-Null; if (Test-Path -LiteralPath $log) { Move-Item -LiteralPath $log -Destination "$log.alt" -Force }
            return "cmd.exe /c `"`"$exe`" Pal $($s.startArgs) > `"$log`" 2>&1`"" }
    }
    throw "Spiel $($s.spiel) wird noch nicht unterstuetzt"
}
function Start-Spiel($s, $grund) {
    $l = Get-SpielLauf $s.id
    if (Get-SpielProzess $s) { return "laeuft schon" }
    if ($l.updateProz -and -not $l.updateProz.HasExited) { throw "Es läuft gerade ein Update" }
    if ($l.installJob) { throw "Die Installation läuft noch" }
    if ($UmzugJobs[$s.id]) { throw "Der Server wird gerade umgezogen" }
    if ($s.spiel -eq "minecraft" -and -not (Test-Path -LiteralPath $s.java)) { throw "Java nicht gefunden: $($s.java)" }
    if ($s.spiel -eq "subnautica") {
        Start-ScheduledTask -TaskName (Get-NxAufgabe $s)
        Set-Wert $s "soll" "an"; Save-Spiele; $l.phase = "startet"; $l.startZeit = Get-Date; $l.meldung = ""
        Write-Log "Spiel-Start: $($s.name) ($grund) ueber Aufgabe Nightwish Nitrox"; return "gestartet"
    }
    if ($s.spiel -eq "fs25") {
        Start-FsDedi $s; Invoke-FsAktion $s "start_server"
        Set-Wert $s "soll" "an"; Save-Spiele; $l.phase = "startet"; $l.startZeit = Get-Date; $l.meldung = ""
        Write-Log "Spiel-Start: $($s.name) ($grund) ueber die FS25-Weboberflaeche"; return "gestartet (das Laden der Karte dauert ein paar Minuten)"
    }
    $r = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = (Get-SpielBefehl $s); CurrentDirectory = $s.pfad }
    if ($r.ReturnValue -ne 0) { throw "Start fehlgeschlagen (Win32 Code $($r.ReturnValue))" }
    Set-Wert $s "soll" "an"; Save-Spiele
    $l.phase = "startet"; $l.startZeit = Get-Date; $l.meldung = ""; $l.pid = $r.ProcessId
    Write-Log "Spiel-Start: $($s.name) ($grund), PID $($r.ProcessId)"
    if ($s.kerne) { $l.kerneAb = (Get-Date).AddSeconds(20) }
    "gestartet"
}
function Request-SpielStopp($s, $minuten, $grund, [switch]$danachStart) {
    $l = Get-SpielLauf $s.id; Set-Wert $s "soll" "aus"; Save-Spiele
    if (-not (Get-SpielProzess $s)) { $l.phase = ""; return "war schon aus" }
    $l.phase = "stoppt"; $l.stoppZeit = (Get-Date).AddMinutes([double]$minuten); $l.letzteWarnung = $null; $l.danachStart = [bool]$danachStart
    Write-Log "Spiel-Stopp: $($s.name) in $minuten min ($grund)"
    if ($minuten -gt 0) { "Stopp in $minuten Minuten, Spieler werden gewarnt" } else { "wird gespeichert und beendet" }
}
function Invoke-SpielRcon($s, $befehl, $ms = 5000) { $rc = Get-SpielRcon $s; if (-not $rc) { throw "RCON ist nicht eingeschaltet" }; Invoke-Rcon -Port $rc.port -Password $rc.pw -Command $befehl -TimeoutMs $ms }
function Send-SpielNachricht($s, $text) { try { if (Test-SdSpiel $s.spiel) { Send-SdNachricht $s $text; return }; switch ($s.spiel) { "minecraft" { [void](Invoke-SpielRcon $s "say $text") } "palworld" { [void](Invoke-PalRest $s "announce" @{ message = $text } "POST") } "7d2d" { [void](Invoke-7dTelnet $s "say `"$($text -replace '"', '')`"" 1000) } "subnautica" { Send-NxBefehl $s "say $text" } } } catch {} }
# Fragt den Server ab und fuellt Spielerliste/Max; wirft, wenn er nicht antwortet
function Test-SpielAntwort($s) {
    $l = Get-SpielLauf $s.id
    if (Test-SdSpiel $s.spiel) { Test-SdAntwort $s; return }
    switch ($s.spiel) {
        "minecraft" { $antwort = [string](Invoke-SpielRcon $s "list" 5000)
            if ($antwort -match ':\s*(.*)$') { $l.spieler = @($Matches[1] -split ',\s*' | ForEach-Object { ($_ -replace '§.', '').Trim() } | Where-Object { $_ }) } else { $l.spieler = @() }
            if ($antwort -match 'max of (\d+)') { $l.max = [int]$Matches[1] } }
        "subnautica" { if (-not (Get-SpielProzess $s)) { throw "Server läuft nicht" }
            if ($l.phase -eq "startet") { $lg = Get-NxLog $s; if (-not $lg -or $lg.LastWriteTime -lt $l.startZeit) { throw "noch kein Log" }; $tail = Get-Content -LiteralPath $lg.FullName -Tail 40; if (-not ($tail -match "(Server is (listening|now running)|paused, waiting for players|Loaded save|started)")) { throw "lädt noch" } }
            if (-not $l.listeZeit -or ((Get-Date) - $l.listeZeit).TotalSeconds -ge 60) { $l.listeZeit = Get-Date
                $a = [string](Invoke-NxBefehl $s "list"); $m = [regex]::Match($a, "(?i)list of players \((\d+)/(\d+)\):\s*([^\r\n]*)"); if ($m.Success) { $l.max = [int]$m.Groups[2].Value; $m = [regex]::Match($a, "(?i)list of players[^:]*:\s*([^\r\n]*)") }
                if ($a -match "(?i)no players") { $l.spieler = @() } elseif ($m.Success) { $l.spieler = @($m.Groups[1].Value -split ",\s*" | ForEach-Object { $_.Trim() } | Where-Object { $_ }) } }
            if (-not $l.max) { try { $l.max = [int](Get-NxWerte $s)["MaxConnections"] } catch {} } }
        "7d2d" { $a = [string](Invoke-7dTelnet $s "lp" 2000); if ($a -notmatch "Total of (\d+) in the game") { throw "Telnet antwortet noch nicht" }
            $l.spielerDetails = @([regex]::Matches($a, "\d+\. id=(\d+), ([^,]+), pos=.*?level=(\d+).*?pltfmid=([^,\s]+).*?ip=([^,\s]+), ping=(\d+)") | ForEach-Object { @{ name = $_.Groups[2].Value.Trim(); entityId = $_.Groups[1].Value; level = $_.Groups[3].Value; userId = $_.Groups[4].Value; ping = $_.Groups[6].Value } })
            $l.spieler = @($l.spielerDetails | ForEach-Object { $_.name }); if (-not $l.max) { $l.max = [int](Get-7dWerte $s)["ServerMaxPlayerCount"] } }
        "fs25" { if (-not (Get-SpielProzess $s)) { throw "Spiel läuft nicht" }; $st = Get-FsStats $s
            if ($st) { $l.spieler = @($st.Server.Slots.Player | Where-Object { $_.isUsed -eq "true" -and $_.name } | ForEach-Object { [string]$_.name }); $l.max = [int]$st.Server.Slots.capacity; $l.version = "FS25 " + [string]$st.Server.version; $l.karte = [string]$st.Server.mapName } }
        "palworld" { $pl = Invoke-PalRest $s "players"; $l.spielerDetails = @($pl.players | ForEach-Object { @{ name = [string]$_.name; userId = [string]$_.userId; level = $_.level; ping = [math]::Round([double]$_.ping) } })
            $l.spieler = @($l.spielerDetails | ForEach-Object { $_.name })
            if (-not $l.max) { $l.max = [int](Get-PalWerte $s)["ServerPlayerMaxNum"] }
            if (-not $l.version -or -not $l.versionZeit -or ((Get-Date) - $l.versionZeit).TotalMinutes -gt 30) { try { $l.version = [string](Invoke-PalRest $s "info").version; $l.versionZeit = Get-Date } catch {} } }
    }
}
function Stop-SpielJetzt($s) {
    if (Test-SdSpiel $s.spiel) { Stop-SdJetzt $s; return }
    switch ($s.spiel) {
        "minecraft" { try { [void](Invoke-SpielRcon $s "save-all" 30000) } catch {}; Start-Sleep -Seconds 3; try { [void](Invoke-SpielRcon $s "stop" 10000) } catch {} }
        "palworld" { try { [void](Invoke-PalRest $s "save" $null "POST") } catch {}; Start-Sleep -Seconds 3; try { [void](Invoke-PalRest $s "shutdown" @{ waittime = 1; message = "Server wird beendet" } "POST") } catch {} }
        "subnautica" { try { Send-NxBefehl $s "save"; Start-Sleep -Seconds 5; Send-NxBefehl $s "stop" } catch {} }
        "7d2d" { try { [void](Invoke-7dTelnet $s "saveworld" 4000) } catch {}; Start-Sleep -Seconds 3; try { [void](Invoke-7dTelnet $s "shutdown" 1500) } catch {} }
        "fs25" { try { Invoke-FsAktion $s "stop_server" } catch { Write-Log "FS25-Stopp ueber Weboberflaeche fehlgeschlagen: $($_.Exception.Message)" } }
    }
}

# ---------- Aufsicht (alle 10 s aus der Hauptschleife) ----------
function Invoke-SpielAufsicht {
    foreach ($s in @($SpielServer)) {
        if (-not (Test-Modul $s.spiel)) { continue }
        try {
            $l = Get-SpielLauf $s.id; $proz = Get-SpielProzess $s; $jetzt = Get-Date
            $l.online = [bool]$proz; $l.pid = if ($proz) { $proz.ProcessId } else { $null }
            if ($proz) { $l.ramGB = [math]::Round($proz.WorkingSetSize / 1GB, 1); $l.seit = $proz.CreationDate }
            switch ($l.phase) {
                "startet" {
                    if (-not $proz) { if ($s.spiel -in "fs25", "subnautica" -and ($jetzt - $l.startZeit).TotalMinutes -lt 5) { break }; $l.phase = ""; break }
                    try { [void](Test-SpielAntwort $s); $l.phase = ""; $l.letzteAntwort = $jetzt; Write-Log "Spiel-Start: $($s.name) ist bereit" }
                    catch { $grenzeS = if (Test-SdSpiel $s.spiel) { [int]$SpielDefs[$s.spiel].startMin } else { 15 }
                        if (($jetzt - $l.startZeit).TotalMinutes -gt $grenzeS) { $l.phase = ""; $l.meldung = "Server antwortet nach dem Start nicht"; Write-Log "Spiel-Start: $($s.name) antwortet nach $grenzeS min nicht" } }
                }
                "stoppt" {
                    if (-not $proz) { $l.phase = ""; Write-Log "Spiel-Stopp: $($s.name) ist aus"; break }
                    $rest = [math]::Ceiling(($l.stoppZeit - $jetzt).TotalMinutes)
                    if ($rest -gt 0) { if ($l.letzteWarnung -ne $rest -and (@(30, 15, 10, 5, 4, 3, 2, 1) -contains $rest)) { $l.letzteWarnung = $rest; Send-SpielNachricht $s "Server startet in $rest Minute(n) neu bzw. stoppt." } }
                    else { Stop-SpielJetzt $s; $l.phase = "beendet"; $l.stoppZeit = $jetzt }
                }
                "beendet" {
                    if (-not $proz) { $l.phase = ""; Write-Log "Spiel-Stopp: $($s.name) sauber beendet" }
                    elseif (($jetzt - $l.stoppZeit).TotalSeconds -gt 180) { Stop-Process -Id $proz.ProcessId -Force; $l.phase = ""; Write-Log "Spiel-Stopp: $($s.name) nach 3 min hart beendet" }
                }
            }
            if (-not $l.phase -and -not $proz -and $l.danachStart) {
                if ($l.backupNachStopp) { $l.backupNachStopp = $false; [void](Request-SpielBackup $s "vor dem Neustart"); $l.wartetBackup = $true; continue }
                if ($l.wartetBackup) { if (($script:SpielBackupJob -and $script:SpielBackupJob.id -eq $s.id) -or $SpielBackupSchlange -contains $s.id) { continue }; $l.wartetBackup = $false }
                if ($l.updateNachStopp) { $l.updateNachStopp = $false; try { [void](Start-SpielUpdate $s "Neustartplan"); $l.wartetUpdate = $true } catch { Write-Log "Update vor Neustart $($s.name): $($_.Exception.Message)" }; continue }
                if ($l.wartetUpdate) { if ($l.updateProz) { Update-SpielUpdateStatus $s; continue }; $l.wartetUpdate = $false }
                if (Invoke-SdKette $s $l) { continue }
                $l.danachStart = $false; try { [void](Start-Spiel $s "Neustart") } catch { $l.meldung = $_.Exception.Message }; continue }
            # Spieler + Haenger-Erkennung (RCON alle 15 s)
            if ($proz -and -not $l.phase -and (-not $l.letztePruefung -or ($jetzt - $l.letztePruefung).TotalSeconds -ge 15)) {
                $l.letztePruefung = $jetzt
                try {
                    Test-SpielAntwort $s; $l.rconOk = $true; $l.letzteAntwort = $jetzt
                } catch {
                    $l.rconOk = $false
                    $grenzeMin = if ([int]$s.haenger -gt 0) { [int]$s.haenger } else { 5 }
                    if ($l.letzteAntwort -and ($jetzt - $l.letzteAntwort).TotalMinutes -ge $grenzeMin -and $s.soll -eq "an" -and -not (Test-Wartung $s.id)) {
                        Write-Log "Spiel-Haenger: $($s.name) antwortet seit $grenzeMin min nicht -> Neustart"; $l.meldung = "Hänger erkannt um $($jetzt.ToString('HH:mm')), neu gestartet"
                        Stop-Process -Id $proz.ProcessId -Force -ErrorAction SilentlyContinue; try { Wait-Process -Id $proz.ProcessId -Timeout 30 -ErrorAction Stop } catch {}; $proz = $null; $l.letzteAntwort = $null
                    }
                }
            }
            if (-not $proz) { $l.spieler = @(); $l.rconOk = $false }
            # CPU-Kerne nach dem Start setzen
            if ($proz -and $s.kerne -and $l.kerneAb -and $jetzt -ge $l.kerneAb) { try { $m = ConvertTo-KernMaske $s.kerne; $gp = Get-Process -Id $proz.ProcessId; if ([long]$gp.ProcessorAffinity -ne $m) { $gp.ProcessorAffinity = [IntPtr]$m } } catch {} }
            # Absturz / Autostart nach Root-Neustart
            if ($s.soll -eq "an" -and -not $l.phase -and -not $proz -and -not (Test-Wartung $s.id)) {
                if (-not $l.einmalGesehen -and $BootStart -and -not $s.autostart -and -not $l.wiederanlauf) { $l.einmalGesehen = $true; Set-Wert $s "soll" "aus"; Save-Spiele; Write-Log "Spiel-Autostart: $($s.name) bleibt aus (Autostart aus)"; continue }
                $abstand = if ([int]$K.StartAbstandSekunden -gt 0) { [int]$K.StartAbstandSekunden } else { 60 }
                if ($script:LetzterAutoStart -and ($jetzt - $script:LetzterAutoStart).TotalSeconds -lt $abstand) { continue }
                $grenze = $jetzt.AddMinutes(-30); [void]$l.neustarts.RemoveAll([Predicate[datetime]]{ param($d) $d -lt $grenze })
                if ($l.neustarts.Count -ge 3) { if ($l.meldung -notlike "Abgest*") { $l.meldung = "Abgestürzt, 3 Neustarts in 30 min gescheitert - bitte prüfen"; Write-Log "Spiel-Absturz: $($s.name) - keine weiteren Neustarts" } }
                else { $l.neustarts.Add($jetzt); $script:LetzterAutoStart = $jetzt; Write-Log "Spiel-Absturz/Autostart: $($s.name) laeuft nicht, starte"; try { [void](Start-Spiel $s "Absturz/Autostart") } catch { $l.meldung = $_.Exception.Message } }
            }
            if ($proz) { $l.einmalGesehen = $true }
            Update-SpielUpdateStatus $s
            # Taeglicher Neustart
            if ($s.neustartAn -and $proz -and -not $l.phase) {
                if (-not $l.planErledigt) { $l.planErledigt = @{} }
                $tage = @($s.neustartTage | Where-Object { $null -ne $_ } | ForEach-Object { [int]$_ }); $warn = if ($null -ne $s.warnMinuten) { [math]::Max(0, [math]::Min(30, [int]$s.warnMinuten)) } else { 15 }
                foreach ($zz in @($s.neustartZeit, $s.neustartZeit2) | Where-Object { $_ }) {
                    $zt = [datetime]::MinValue
                    if (-not [datetime]::TryParseExact("$($jetzt.ToString('yyyy-MM-dd')) $zz", "yyyy-MM-dd HH:mm", $null, "None", [ref]$zt)) { continue }
                    if ($tage.Count -and $tage -notcontains [int]$zt.DayOfWeek) { continue }
                    $schl = "$zz|$($jetzt.ToString('yyyy-MM-dd'))"
                    if ($jetzt -ge $zt.AddMinutes(-$warn) -and $jetzt -lt $zt.AddMinutes(30) -and -not $l.planErledigt[$schl]) {
                        $l.planErledigt[$schl] = $true; [void](Request-SpielStopp $s ([math]::Max(0, [math]::Ceiling(($zt - $jetzt).TotalMinutes))) "Neustartplan $zz" -danachStart)
                        if ($s.backupVorNeustart) { $l.backupNachStopp = $true }
                        if ($s.updateVorNeustart -and $SpielAppIds[$s.spiel]) { $l.updateNachStopp = $true }
                        break
                    }
                }
            }
            # Backups nach Plan (nur wenn der Server laeuft, damit nichts doppelt gesichert wird)
            if ($s.backupAn -and $proz -and -not $l.phase) {
                $iv = [math]::Max(1, [int]$s.backupStunden); $letzt = if ($s.letztesBackup) { [datetime]$s.letztesBackup } else { $null }
                if (-not $letzt -or ($jetzt - $letzt).TotalHours -ge $iv) { [void](Request-SpielBackup $s "alle $iv h") }
            }
            Invoke-SdAufsicht $s $l $proz $jetzt
            Invoke-GeplanteBefehle $s $l $proz $jetzt
        } catch { Write-Log "Spiel-Aufsicht $($s.name) Fehler: $($_.Exception.Message)" }
    }
    Invoke-SpielBackupJob
    Invoke-WerkzeugAufsicht
}

# ---------- FS25: Giants Dedicated Server (eigene Web-Oberflaeche, laeuft als Administrator per Aufgabe) ----------
# dedicatedServer.exe = Weboberflaeche (Aufgabe "Nightwish FS25 Dedicated", S4U als Administrator, damit "My Games" stimmt)
# FarmingSimulator2025Game.exe = das eigentliche Spiel; Start/Stopp ueber das Formular der Weboberflaeche.
function Get-FsXml($s) { [xml](Get-Content -LiteralPath (Join-Path $s.pfad "dedicatedServer.xml") -Raw) }
function Get-FsWebUrl($s) {
    $d = Get-CimInstance Win32_Process -Filter "Name='dedicatedServer.exe'" -ErrorAction SilentlyContinue | Select-Object -First 1; if (-not $d) { return $null }
    $port = [int](Get-FsXml $s).server.webserver.port; if (-not $port) { $port = 8080 }
    $c = Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue | Where-Object { $_.OwningProcess -eq $d.ProcessId } | Select-Object -First 1
    if (-not $c) { return $null }; $ip = if ($c.LocalAddress -in "0.0.0.0", "::") { "127.0.0.1" } else { $c.LocalAddress }; "http://$($ip):$port"
}
function Connect-FsWeb($s) {
    $url = Get-FsWebUrl $s; if (-not $url) { throw "Die FS25-Weboberfläche läuft nicht" }
    $pw = [string](Get-FsXml $s).server.webserver.initial_admin.passphrase
    $r = Invoke-WebRequest "$url/index.html?lang=en" -Method Post -Body @{ username = "admin"; password = $pw; login = "Login" } -SessionVariable ws -UseBasicParsing -TimeoutSec 30
    @{ url = $url; ws = $ws; html = ($r.Content -replace '\s+', ' ') }
}
function Invoke-FsAktion($s, $knopf) {
    $v = Connect-FsWeb $s; $form = [regex]::Match($v.html, '<form name="configuration".*?</form>').Value
    if (-not $form) { throw "Formular der FS25-Weboberfläche nicht gefunden (Anmeldung fehlgeschlagen?)" }
    if ($form -notmatch "name=`"$knopf`"") { throw "Knopf $knopf ist gerade nicht verfügbar" }
    $felder = @{}
    foreach ($m in [regex]::Matches($form, '<input[^>]*>')) { $i = $m.Value; $n = [regex]::Match($i, 'name\s*=\s*"([^"]+)"').Groups[1].Value; if (-not $n -or $i -match 'type="submit"') { continue }
        if ($i -match 'type="checkbox"') { if ($i -match 'checked') { $felder[$n] = "on" } } else { $felder[$n] = [Net.WebUtility]::HtmlDecode([regex]::Match($i, 'value="([^"]*)"').Groups[1].Value) } }
    foreach ($m in [regex]::Matches($form, '<select[^>]*name\s*=\s*"([^"]+)".*?</select>')) { $sel = [regex]::Match($m.Value, '<option[^>]*selected[^>]*>'); if ($sel.Success) { $felder[$m.Groups[1].Value] = [Net.WebUtility]::HtmlDecode([regex]::Match($sel.Value, 'value="([^"]*)"').Groups[1].Value) } }
    $felder[$knopf] = [regex]::Match($form, "name=`"$knopf`"[^>]*value=`"([^`"]*)`"").Groups[1].Value
    [void](Invoke-WebRequest "$($v.url)/index.html?lang=en" -Method Post -Body $felder -WebSession $v.ws -UseBasicParsing -TimeoutSec 60)
}
function Start-FsDedi($s) {
    if ($UmzugJobs[$s.id]) { throw "FS25 wird gerade umgezogen" }
    if (Get-FsWebUrl $s) { return }
    Register-FsAufgabe $s; Start-ScheduledTask -TaskName "Nightwish FS25 Dedicated"
    for ($i = 0; $i -lt 30; $i++) { Start-Sleep -Seconds 2; if (Get-FsWebUrl $s) { Start-Sleep -Seconds 2; return } }
    throw "Die FS25-Weboberfläche ist nach 60 s nicht erreichbar"
}
function Get-FsStats($s) {
    $f = Join-Path $s.datenPfad "dedicated_server\gameStats.xml"; if (-not (Test-Path -LiteralPath $f)) { return $null }
    try { [xml](Get-Content -LiteralPath $f -Raw) } catch { $null }
}

# ---------- 7 Days to Die: serverconfig.xml + Telnet-Konsole (ohne Passwort, daher nur ueber 127.0.0.1 erreichbar) ----------
function Get-7dXmlPfad($s) { Join-Path $s.pfad "serverconfig.xml" }
function Get-7dWerte($s) { $w = [ordered]@{}; foreach ($n in ([xml](Get-Content -LiteralPath (Get-7dXmlPfad $s) -Raw)).ServerSettings.property) { $w[[string]$n.name] = [string]$n.value }; $w }
function Set-7dWerte($s, $neu) {
    $f = Get-7dXmlPfad $s; $x = [xml](Get-Content -LiteralPath $f -Raw)
    foreach ($k in $neu.Keys) { $n = $x.ServerSettings.property | Where-Object { $_.name -eq $k } | Select-Object -First 1
        if ($n) { $n.value = [string]$neu[$k] } else { $e = $x.CreateElement("property"); $e.SetAttribute("name", $k); $e.SetAttribute("value", [string]$neu[$k]); [void]$x.ServerSettings.AppendChild($e) } }
    $x.Save($f)
}
function Invoke-7dTelnet($s, $befehl, $ms = 3000) {
    $port = [int](Get-7dWerte $s)["TelnetPort"]; if (-not $port) { $port = 8081 }
    $c = New-Object Net.Sockets.TcpClient; $iar = $c.BeginConnect("127.0.0.1", $port, $null, $null)
    if (-not $iar.AsyncWaitHandle.WaitOne(3000)) { $c.Close(); throw "Telnet nicht erreichbar" }
    $c.EndConnect($iar); $st = $c.GetStream(); $st.ReadTimeout = 500
    $lesen = { param($bisMs) $sb = New-Object Text.StringBuilder; $ende = (Get-Date).AddMilliseconds($bisMs); $buf = New-Object byte[] 8192
        while ((Get-Date) -lt $ende) { try { $n = $st.Read($buf, 0, $buf.Length); if ($n -le 0) { break }; [void]$sb.Append([Text.Encoding]::UTF8.GetString($buf, 0, $n)) } catch { if ($c.Available -eq 0) { Start-Sleep -Milliseconds 100 } } }
        $sb.ToString() }
    try {
        [void](& $lesen 800)
        $b = [Text.Encoding]::UTF8.GetBytes("$befehl`r`n"); $st.Write($b, 0, $b.Length)
        $aus = & $lesen $ms
        $b = [Text.Encoding]::UTF8.GetBytes("exit`r`n"); try { $st.Write($b, 0, $b.Length) } catch {}
        $aus
    } finally { $c.Close() }
}

# ---------- Subnautica (Nitrox): Server ueber nitrox_wrapper.ps1 (Aufgabe "Nightwish Nitrox", als Administrator) ----------
function Get-NxSaveOrdner($s) { Join-Path $s.datenPfad "saves\$($s.saveName)" }
function Get-NxLog($s) { Get-ChildItem -LiteralPath (Join-Path $s.datenPfad "logs") -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "server*" } | Sort-Object LastWriteTime -Descending | Select-Object -First 1 }
function Send-NxBefehl($s, $befehl) {
    if (-not (Get-SpielProzess $s)) { throw "Server läuft nicht" }
    $f = Join-Path $s.datenPfad $(if ($s.id -eq "sn1") { "nightwish_befehle.txt" } else { "nightwish_befehle_$($s.id).txt" }); Add-Content -LiteralPath $f -Value $befehl -Encoding UTF8
}
function Invoke-NxBefehl($s, $befehl) {
    $log = Get-NxLog $s; $vorher = if ($log) { (Get-Item -LiteralPath $log.FullName).Length } else { 0 }
    Send-NxBefehl $s $befehl; Start-Sleep -Milliseconds 1500
    $log = Get-NxLog $s; if (-not $log) { return "" }
    $fs = New-Object IO.FileStream($log.FullName, "Open", "Read", "ReadWrite"); try { if ($fs.Length -gt $vorher) { [void]$fs.Seek($vorher, "Begin") }; $sr = New-Object IO.StreamReader($fs); $sr.ReadToEnd() } finally { $fs.Dispose() }
}
function Get-NxWerte($s) { $w = [ordered]@{}; foreach ($z in Get-Content -LiteralPath (Join-Path (Get-NxSaveOrdner $s) "server.cfg")) { if ($z -match '^\s*([A-Za-z]\w*)=(.*)$') { $w[$Matches[1]] = $Matches[2] } }; $w }
function Set-NxWerte($s, $neu) {
    $f = Join-Path (Get-NxSaveOrdner $s) "server.cfg"; $rest = [ordered]@{}; foreach ($k in $neu.Keys) { $rest[$k] = $neu[$k] }
    $z = foreach ($zl in Get-Content -LiteralPath $f) { if ($zl -match '^\s*([A-Za-z]\w*)=' -and $rest.Contains($Matches[1])) { $k = $Matches[1]; "$k=$($rest[$k])"; $rest.Remove($k) } else { $zl } }
    foreach ($k in $rest.Keys) { $z += "$k=$($rest[$k])" }; [IO.File]::WriteAllLines($f, [string[]]$z, (New-Object Text.UTF8Encoding $false))
}

# ---------- FS25-Weboberflaeche ueber den Servermanager (/fs25web/), mit automatischer Anmeldung ----------
$FsProxyKekse = @{}; $FsProxyUrl = @{ url = $null; zeit = [datetime]::MinValue }
function Invoke-FsProxy($ctx, $ich) {
    $roh = $ctx.Request.Url.AbsolutePath
    if ($roh -eq "/fs25web") { $ctx.Response.Redirect("/fs25web/"); $ctx.Response.Close(); return }
    $s = $SpielServer | Where-Object { $_.spiel -eq "fs25" } | Select-Object -First 1
    if (-not $s) { Send-Text $ctx 404 "Kein FS25-Server eingerichtet"; return }
    if (((Get-Date) - $FsProxyUrl.zeit).TotalSeconds -gt 20 -or -not $FsProxyUrl.url) { $FsProxyUrl.url = Get-FsWebUrl $s; $FsProxyUrl.zeit = Get-Date }
    $basis = $FsProxyUrl.url
    if (-not $basis) { Send-Antwort $ctx 503 "text/html; charset=utf-8" "<html><body style='font-family:sans-serif;background:#071D2A;color:#ddd;padding:40px'><h3>Die FS25-Weboberfläche läuft gerade nicht.</h3><p>Im Servermanager unter FS25 auf 'Weboberfläche starten' klicken und diese Seite neu laden.</p></body></html>"; return }
    if (-not $FsProxyKekse[$ich]) { $FsProxyKekse[$ich] = New-Object Net.CookieContainer }
    $kekse = $FsProxyKekse[$ich]
    $ziel = $basis + $roh.Substring(8) + $ctx.Request.Url.Query
    $methode = $ctx.Request.HttpMethod
    $body = $null
    if ($ctx.Request.HasEntityBody) { $ms = New-Object IO.MemoryStream; $ctx.Request.InputStream.CopyTo($ms); $body = $ms.ToArray() }
    $holen = { param($url, $meth, $daten, $typ)
        $rq = [Net.HttpWebRequest]::Create($url); $rq.Method = $meth; $rq.CookieContainer = $kekse; $rq.AllowAutoRedirect = $false; $rq.Timeout = 60000
        $rq.UserAgent = "NightwishServermanager"; $rq.KeepAlive = $false; $rq.ServicePoint.ConnectionLeaseTimeout = 0
        if ($daten) { $rq.ContentType = $typ; $rq.ContentLength = $daten.Length; $st = $rq.GetRequestStream(); $st.Write($daten, 0, $daten.Length); $st.Close() }
        $rs = $null; for ($v = 1; $v -le 3 -and -not $rs; $v++) { try { $rs = $rq.GetResponse() } catch [Net.WebException] { $rs = $_.Exception.Response
            if (-not $rs) { if ($v -eq 3 -or $daten) { throw }; Start-Sleep -Milliseconds 300
                $rq = [Net.HttpWebRequest]::Create($url); $rq.Method = $meth; $rq.CookieContainer = $kekse; $rq.AllowAutoRedirect = $false; $rq.Timeout = 60000; $rq.UserAgent = "NightwishServermanager"; $rq.KeepAlive = $false } } }
        $ms2 = New-Object IO.MemoryStream; $rs.GetResponseStream().CopyTo($ms2); $rs.Close()
        @{ status = [int]$rs.StatusCode; typ = $rs.ContentType; ort = $rs.Headers["Location"]; daten = $ms2.ToArray() } }
    try {
        $a = & $holen $ziel $methode $body $ctx.Request.ContentType
        $istHtml = $a.typ -like "text/html*"
        # Giants-Anmeldeseite? Dann mit dem Admin-Zugang aus dedicatedServer.xml anmelden und die Seite neu holen
        if ($istHtml -and $methode -eq "GET" -and [Text.Encoding]::UTF8.GetString($a.daten) -match '<title>[^<]*\| Login</title>') {
            $pw = [string](Get-FsXml $s).server.webserver.initial_admin.passphrase
            $form = [Text.Encoding]::UTF8.GetBytes("username=admin&password=$([uri]::EscapeDataString($pw))&login=Login")
            [void](& $holen "$basis/index.html?lang=de" "POST" $form "application/x-www-form-urlencoded")
            $a = & $holen $ziel "GET" $null $null
            Write-Log "FS25-Weboberflaeche: $ich automatisch angemeldet"
        }
        $ctx.Response.StatusCode = $a.status
        if ($a.ort) { $o = $a.ort -replace '^https?://[^/]+', ''; if ($o -like "/*") { $o = "/fs25web" + $o }; $ctx.Response.AddHeader("Location", $o) }
        $daten = $a.daten
        if ($istHtml) { $html = [Text.Encoding]::UTF8.GetString($daten) -replace '(href|src|action)(\s*=\s*")/(?!/)', '$1$2/fs25web/'; $daten = [Text.Encoding]::UTF8.GetBytes($html) }
        if ($a.typ) { $ctx.Response.ContentType = $a.typ }
        $ctx.Response.AddHeader("Cache-Control", "no-store")
        $ctx.Response.ContentLength64 = $daten.Length; $ctx.Response.OutputStream.Write($daten, 0, $daten.Length); $ctx.Response.Close()
    } catch { $FsProxyUrl.url = $null; try { Send-Text $ctx 502 "FS25-Weboberfläche nicht erreichbar: $($_.Exception.Message)" } catch {} }
}

# ---------- Updates ueber SteamCMD (Palworld 2394010, spaeter 7D2D 294420) ----------
$SpielAppIds = @{ palworld = 2394010; "7d2d" = 294420 }
function Start-SpielUpdate($s, $grund) {
    $app = $SpielAppIds[$s.spiel]; if (-not $app) { throw "Für dieses Spiel gibt es kein SteamCMD-Update" }
    $l = Get-SpielLauf $s.id
    if (Get-SpielProzess $s) { throw "Bitte den Server zuerst stoppen" }
    if ($l.updateProz -and -not $l.updateProz.HasExited) { return "Update läuft bereits" }
    if ($UmzugJobs[$s.id]) { throw "Der Server wird gerade umgezogen" }
    if (($SteamInfo.proz -and -not $SteamInfo.proz.HasExited) -or $script:UpdateLauf) { throw "SteamCMD ist gerade mit ARK beschäftigt, bitte gleich nochmal" }
    $skript = Join-Path $Daten "spiel_update_$($s.id)_skript.txt"; $aus = Join-Path $Daten "spiel_update_$($s.id).txt"
    @("force_install_dir `"$($s.pfad)`"", "login anonymous", "app_update $app$(if ($s.updateValidieren) { ' validate' })", "quit") | Set-Content -LiteralPath $skript -Encoding ASCII
    Confirm-SteamCmd
    $l.updateProz = Start-Process $SteamCmdPruef -ArgumentList "+runscript `"$skript`"" -RedirectStandardOutput $aus -PassThru -WindowStyle Hidden
    $l.updateDatei = $aus; $l.updateFortschritt = "startet…"; Write-Log "Spiel-Update: $($s.name) SteamCMD gestartet ($grund)"
    "Update gestartet"
}
function Update-SpielUpdateStatus($s) {
    $l = Get-SpielLauf $s.id; if (-not $l.updateProz) { return }
    $z = Get-Content -LiteralPath $l.updateDatei -Tail 20 -ErrorAction SilentlyContinue | Where-Object { $_ -match "progress: [\d.]+" } | Select-Object -Last 1
    if ($z -match "\) ([a-z ]+), progress: ([\d.]+) \((\d+) / (\d+)\)") { $l.updateFortschritt = "{0} {1:N1} %" -f $Matches[1].Trim(), [double]$Matches[2] }
    if ($l.updateProz.HasExited) {
        $txt = [string](Get-Content -LiteralPath $l.updateDatei -Raw -ErrorAction SilentlyContinue)
        if ($l.updateArt -eq "workshop") { $l.updateFortschritt = $null; $l.updateProz = $null
            if ($txt -match "ERROR|failed") { $letzte = ($txt -split "`n" | Where-Object { $_ -match "ERROR|failed" } | Select-Object -Last 1); $l.meldung = "Mod-Download: $letzte"; Write-Log "Workshop $($s.name) FEHLER: $letzte" } else { $l.meldung = "" }
            try { Complete-SdWorkshop $s } catch { Write-Log "Workshop $($s.name): $($_.Exception.Message)" }; return }
        if ($txt -match "Success! App '\d+' (fully installed|already up to date)") { Write-Log "Spiel-Update: $($s.name) fertig"; $l.updateFortschritt = $null; $l.updateWiederholt = $false; $l.meldung = ""; if ($s.neuEinrichten) { try { Initialize-NeuerSpielServer $s } catch { $l.meldung = "Einrichtung fehlgeschlagen: $($_.Exception.Message)"; Write-Log "Einrichtung $($s.name): $($_.Exception.Message)" } }; if (Get-Command Repair-MlNachUpdate -ErrorAction SilentlyContinue) { Repair-MlNachUpdate $s } }
        else {
            # Frisch geladenes SteamCMD aktualisiert sich beim ersten Lauf oft nur selbst und beendet sich -> einmal wiederholen
            if (-not $l.updateWiederholt -and $txt -notmatch "App '\d+'") { $l.updateWiederholt = $true; $l.updateProz = $null; Write-Log "Spiel-Update: $($s.name) - SteamCMD hat sich nur selbst aktualisiert, starte erneut"
                try { [void](Start-SpielUpdate $s "Wiederholung") } catch { $l.meldung = "Update fehlgeschlagen: $($_.Exception.Message)"; $l.updateFortschritt = $null }; return }
            $letzte = ($txt -split "`n" | Where-Object { $_.Trim() } | Select-Object -Last 1); Write-Log "Spiel-Update: $($s.name) FEHLGESCHLAGEN: $letzte"; $l.meldung = "Update fehlgeschlagen: $letzte"; $l.updateFortschritt = $null }
        $l.updateProz = $null
    }
}

# ---------- Backups (ZIP der Welt + wichtiger Dateien, im Hintergrund) ----------
$SpielBackupJob = $null; $SpielBackupSchlange = New-Object System.Collections.ArrayList
function Get-SpielBackupOrdner($s) { if ($s.backupOrdner) { [string]$s.backupOrdner } else { Join-Path $BackupBasis ($s.name -replace '[^\w\-]', '_') } }
function Request-SpielBackup($s, $grund) {
    if ($SpielBackupSchlange -contains $s.id -or ($script:SpielBackupJob -and $script:SpielBackupJob.id -eq $s.id)) { return "Backup läuft bereits" }
    Set-Wert $s "letztesBackup" (Get-Date).ToString("s"); Save-Spiele
    if ((Test-SdSpiel $s.spiel) -and (Get-SpielProzess $s)) { try { [void](Save-SdWelt $s) } catch {} }
    elseif (Get-SpielProzess $s) { try { if ($s.spiel -eq "subnautica") { Send-NxBefehl $s "save"; Start-Sleep -Seconds 3 } elseif ($s.spiel -eq "7d2d") { [void](Invoke-7dTelnet $s "saveworld" 4000) } elseif ($s.spiel -eq "palworld") { [void](Invoke-PalRest $s "save" $null "POST") } else { [void](Invoke-SpielRcon $s "save-all flush" 60000) } } catch {} }
    [void]$SpielBackupSchlange.Add($s.id); Write-Log "Spiel-Backup $($s.name) angefordert ($grund)"; "Backup gestartet"
}
function Invoke-SpielBackupJob {
    if ($script:SpielBackupJob -and $script:SpielBackupJob.handle.IsCompleted) {
        $j = $script:SpielBackupJob; $erg = try { ($j.ps.EndInvoke($j.handle) | Out-String).Trim() } catch { "Fehler: $($_.Exception.Message)" }
        $j.ps.Dispose(); $script:SpielBackupJob = $null; Write-Log "Spiel-Backup $($j.name): $erg"
        $s = Get-SpielServer $j.id; if ($s) { (Get-SpielLauf $s.id).meldung = if ($erg -like "OK*") { "" } else { "Backup fehlgeschlagen: $erg" } }
    }
    if ($script:SpielBackupJob -or -not $SpielBackupSchlange.Count) { return }
    $id = $SpielBackupSchlange[0]; $SpielBackupSchlange.RemoveAt(0); $s = Get-SpielServer $id; if (-not $s) { return }
    $ordner = Get-SpielBackupOrdner $s; New-Item -ItemType Directory -Force -Path $ordner | Out-Null
    $ziel = Join-Path $ordner ("{0}_{1:yyyyMMddHHmmss}.zip" -f ($s.name -replace '[^\w\-]', '_'), (Get-Date))
    $teile = if (Test-SdSpiel $s.spiel) { @(Get-SdBackupTeile $s) } else { @(switch ($s.spiel) { "subnautica" { "saves\$($s.saveName)" } "7d2d" { "UserData\Saves"; "serverconfig.xml"; "UserData\GeneratedWorlds" } "fs25" { $cfg = [xml](Get-Content -LiteralPath (Join-Path $s.datenPfad "dedicated_server\dedicatedServerConfig.xml") -Raw); "savegame$([int]$cfg.gameserver.settings.savegame_index)"; "dedicated_server\dedicatedServerConfig.xml" } "palworld" { "Pal\Saved\SaveGames"; "Pal\Saved\Config\WindowsServer\PalWorldSettings.ini" } "minecraft" { $p = Get-McProps $s; $w = if ($p["level-name"]) { $p["level-name"] } else { "world" }; $w; "server.properties"; "ops.json"; "whitelist.json"; "banned-players.json"; "banned-ips.json"; "config"; "user_jvm_args.txt" } }) }
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript({ param($basis, $teile, $ziel, $behalten, $muster)
        Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
        try {
            $tmp = "$ziel.tmp"; $zip = [IO.Compression.ZipFile]::Open($tmp, "Create"); $n = 0
            foreach ($t in $teile) { $q = Join-Path $basis $t; if (-not (Test-Path -LiteralPath $q)) { continue }
                $dateien = if ((Get-Item -LiteralPath $q).PSIsContainer) { Get-ChildItem -LiteralPath $q -Recurse -File } else { @(Get-Item -LiteralPath $q) }
                foreach ($d in $dateien) { if ($d.Name -eq "session.lock") { continue }
                    $rel = $d.FullName.Substring($basis.Length).TrimStart('\') -replace '\\', '/'
                    try { $fs = New-Object IO.FileStream($d.FullName, "Open", "Read", "ReadWrite"); try { $es = $zip.CreateEntry($rel, "Fastest").Open(); $fs.CopyTo($es); $es.Dispose(); $n++ } finally { $fs.Dispose() } } catch {} } }
            $zip.Dispose(); Move-Item -LiteralPath $tmp -Destination $ziel -Force
            $alt = @(Get-ChildItem -LiteralPath (Split-Path $ziel) -Filter $muster -File | Sort-Object LastWriteTime -Descending | Select-Object -Skip $behalten); $alt | Remove-Item -Force -ErrorAction SilentlyContinue
            "OK: $([IO.Path]::GetFileName($ziel)) ($n Dateien, $([math]::Round((Get-Item -LiteralPath $ziel).Length / 1GB, 2)) GB), $($alt.Count) alte geloescht"
        } catch { "Fehler: $($_.Exception.Message)" } })
    [void]$ps.AddArgument($(if ($s.datenPfad) { $s.datenPfad } else { $s.pfad })).AddArgument($teile).AddArgument($ziel).AddArgument([math]::Max(1, [int]$s.backupBehalten)).AddArgument((($s.name -replace '[^\w\-]', '_') + "_*.zip"))
    $script:SpielBackupJob = @{ ps = $ps; handle = $ps.BeginInvoke(); id = $s.id; name = $s.name }
}

# ---------- API ----------
function Get-SpielStatus($s) {
    $l = Get-SpielLauf $s.id
    if (-not $l.geprueft) { $l.geprueft = $true; $p0 = Get-SpielProzess $s; $l.online = [bool]$p0; if ($p0) { $l.pid = $p0.ProcessId; $l.seit = $p0.CreationDate; $l.ramGB = [math]::Round($p0.WorkingSetSize / 1GB, 1) } }
    [ordered]@{ id = $s.id; spiel = $s.spiel; name = $s.name; pfad = $s.pfad; online = $l.online; rcon = $l.rconOk; phase = $l.phase; meldung = $l.meldung
        spieler = @($l.spieler); max = $l.max; ramGB = $l.ramGB; seit = $(if ($l.seit) { $l.seit.ToString("s") } else { $null }); pid = $l.pid; soll = $s.soll; wartung = (Test-Wartung $s.id)
        autostart = [bool]$s.autostart; neustartAn = [bool]$s.neustartAn; neustartZeit = $s.neustartZeit; backupAn = [bool]$s.backupAn; backupStunden = $s.backupStunden; backupBehalten = $s.backupBehalten
        backupVorNeustart = [bool]$s.backupVorNeustart; kerne = $s.kerne; haenger = $s.haenger; letztesBackup = $s.letztesBackup; backupOrdner = (Get-SpielBackupOrdner $s)
        spielerDetails = @($l.spielerDetails | Where-Object { $_ }); version = $l.version; karte = $l.karte; webUrl = $(if ($s.spiel -eq "fs25") { Get-FsWebUrl $s } else { $null }); updateLaeuft = [bool]($l.updateProz -and -not $l.updateProz.HasExited); updateFortschritt = $l.updateFortschritt
        backupLaeuft = [bool](($script:SpielBackupJob -and $script:SpielBackupJob.id -eq $s.id) -or $SpielBackupSchlange -contains $s.id); java = $s.java; startArgs = $s.startArgs
        installStatus = $l.installStatus; loader = (Get-McLoaderInfo $s).loader; mcVersion = (Get-McLoaderInfo $s).mc; port = $s.port; neustartZeit2 = $s.neustartZeit2; neustartTage = @($s.neustartTage | Where-Object { $null -ne $_ }); warnMinuten = $(if ($null -ne $s.warnMinuten) { $s.warnMinuten } else { 15 }); updateVorNeustart = [bool]$s.updateVorNeustart
        umzug = (Get-UmzugStatus $s.id); steamUpdate = [bool]$SpielAppIds[$s.spiel]; datenPfad = $s.datenPfad; neuEinrichten = [bool]$s.neuEinrichten
        extra = (Get-SdStatusExtra $s); befehle = @($s.befehle | Where-Object { $_ }) }
}
function Invoke-SpielApi($ctx, $pfad, $ich, $darf, $q) {
    $post = $ctx.Request.HttpMethod -eq "POST"
    try {
        if ($pfad -eq "/api/spiel/hochladen") { $s = Get-SpielServer ([string]$q["id"]); if ($s) { Set-DarfSpiel $darf $s.spiel }; if (-not $s -or -not $darf[$s.spiel] -or -not $darf.servermanager) { Send-Text $ctx 403 "Keine Berechtigung"; return }; Invoke-SpielHochladen $ctx $s $q $ich; return }
        if ($pfad -eq "/api/spiel/herunterladen") { $s = Get-SpielServer ([string]$q["id"]); if ($s) { Set-DarfSpiel $darf $s.spiel }; if (-not $s -or -not $darf[$s.spiel] -or -not $darf.servermanager) { Send-Text $ctx 403 "Keine Berechtigung"; return }; Send-SpielDatei $ctx $s $q; return }
        if ($pfad -eq "/api/spiel/server") { Invoke-SpielServerApi $ctx (Read-Body $ctx) $ich $darf; return }
        if ($pfad -eq "/api/spiel/mcversionen") { if (-not $darf.minecraft) { Send-Text $ctx 403 "Keine Berechtigung"; return }; Send-Json $ctx @{ liste = @(Get-McVersionen ([string]$q["loader"])) }; return }
        if ($pfad -eq "/api/spiel/java") { if (-not $darf.minecraft) { Send-Text $ctx 403 "Keine Berechtigung"; return }; Send-Json $ctx @{ liste = @(Get-JavaListe) }; return }
        if ($pfad -eq "/api/spiel/upload-mcinstall") { Send-Text $ctx 400 "nicht benutzt"; return }
    } catch { try { Send-Text $ctx 400 $_.Exception.Message } catch {}; return }
    $b = if ($post) { Read-Body $ctx } else { $null }
    $id = if ($b) { [string]$b.id } else { [string]$q["id"] }
    if ($pfad -eq "/api/spiel/liste") {
        $sp = [string]$q["spiel"]; if (-not $darf[$sp]) { Send-Text $ctx 403 "Keine Berechtigung"; return }; Set-DarfSpiel $darf $sp
        Send-Json $ctx @(@($SpielServer | Where-Object { $_.spiel -eq $sp }) | ForEach-Object { Get-SpielStatus $_ }); return
    }
    $s = Get-SpielServer $id; if (-not $s) { Send-Text $ctx 404 "Server nicht gefunden"; return }
    if (-not $darf[$s.spiel]) { Send-Text $ctx 403 "Keine Berechtigung für $($s.spiel)"; return }; Set-DarfSpiel $darf $s.spiel
    $l = Get-SpielLauf $s.id
    if ($pfad -in "/api/spiel/befehle", "/api/spiel/wipe", "/api/spiel/workshop", "/api/spiel/verlauf", "/api/spiel/bekannte") { try { Invoke-SpielZusatzApi $ctx $pfad $s $b $post $ich $darf } catch { Send-Text $ctx 400 $_.Exception.Message }; return }
    switch ($pfad) {
        "/api/spiel/steuerung" {
            if (-not $darf.steuern) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            Write-Log "Spiel-Steuerung: $($b.aktion) $($s.name) (von $ich)"
            $min = if ($null -ne $b.minuten) { [math]::Max(0, [math]::Min(30, [int]$b.minuten)) } else { 0 }
            try { $txt = switch ([string]$b.aktion) {
                "start" { Start-Spiel $s "von $ich" }
                "stop" { Request-SpielStopp $s $min "von $ich" }
                "restart" { if (Get-SpielProzess $s) { Request-SpielStopp $s $min "Neustart von $ich" -danachStart } else { Start-Spiel $s "von $ich" } }
                "kill" { $pr = Get-SpielProzess $s; Set-Wert $s "soll" "aus"; Save-Spiele; $l.phase = ""; if ($pr) { Stop-Process -Id $pr.ProcessId -Force; "hart beendet" } else { "lief nicht" } }
                "save" { if (Test-SdSpiel $s.spiel) { Save-SdWelt $s; break }; if ($s.spiel -eq "subnautica") { Send-NxBefehl $s "save" } elseif ($s.spiel -eq "7d2d") { [void](Invoke-7dTelnet $s "saveworld" 4000) } elseif ($s.spiel -eq "palworld") { [void](Invoke-PalRest $s "save" $null "POST") } else { [void](Invoke-SpielRcon $s "save-all" 30000) }; "Welt gespeichert" }
                "update" { Start-SpielUpdate $s "von $ich" }
                "webstart" { Start-FsDedi $s; "Weboberfläche läuft" }
                "webstop" { if (Get-SpielProzess $s) { throw "Erst das Spiel stoppen" }; Get-Process dedicatedServer -ErrorAction SilentlyContinue | Stop-Process -Force; "Weboberfläche beendet" }
                "nachricht" { $txt0 = ([string]$b.text).Trim(); if (-not $txt0) { throw "Text fehlt" }; Send-SpielNachricht $s $txt0; "Nachricht gesendet" }
                "backup" { Request-SpielBackup $s "von $ich" }
                default { throw "Unbekannte Aktion" } }
                Send-Json $ctx @{ meldung = [string]$txt } } catch { Send-Text $ctx 400 $_.Exception.Message }
            return }
        "/api/spiel/konsole" {
            if (-not $darf.servermanager) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            $f = Get-SpielKonsoleDatei $s
            if ($s.spiel -eq "palworld" -and (Test-Path -LiteralPath $f)) {
                # Palworld schreibt teils UTF-16, die Umleitung macht daraus Mischmasch -> Zeichen wieder in Bytes zerlegen
                $fs = New-Object IO.FileStream($f, "Open", "Read", "ReadWrite"); try { $lang = [math]::Min($fs.Length, 400000); [void]$fs.Seek(-$lang, "End"); $by = New-Object byte[] $lang; [void]$fs.Read($by, 0, $lang) } finally { $fs.Dispose() }
                $sb = New-Object Text.StringBuilder
                foreach ($ch in [Text.Encoding]::UTF8.GetString($by).ToCharArray()) { $c = [int]$ch; if ($c -gt 255) { $lo = $c -band 0xFF; $hi = $c -shr 8; if ($lo) { [void]$sb.Append([char]$lo) }; if ($hi) { [void]$sb.Append([char]$hi) } } elseif ($c) { [void]$sb.Append($ch) } }
                $z = @($sb.ToString() -split "`r?`n" | Where-Object { $_.Trim() -and $_ -notmatch "REST accessed endpoint" } | Select-Object -Last 400)
                Send-Json $ctx @{ zeilen = [string[]]$z }; return
            }
            $z = if (Test-Path -LiteralPath $f) { @(Get-Content -LiteralPath $f -Tail 1500 -ErrorAction SilentlyContinue | Where-Object { $_ -notmatch "RCON (Client|Listener)" } | Select-Object -Last 400 | ForEach-Object { "$_" }) } else { @("Noch kein Log vorhanden.") }
            Send-Json $ctx @{ zeilen = [string[]]$z }; return }
        "/api/spiel/befehl" {
            if (-not ($darf.servermanager -and $darf.steuern)) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            $cmd = ([string]$b.befehl).Trim().TrimStart('/'); if (-not $cmd) { Send-Text $ctx 400 "Befehl fehlt"; return }
            Write-Log "Spiel-Befehl $($s.name) von ${ich}: $cmd"
            try { $a = if (Test-SdSpiel $s.spiel) { Invoke-SdBefehl $s $cmd } elseif ($s.spiel -eq "subnautica") { [string](Invoke-NxBefehl $s $cmd) } elseif ($s.spiel -eq "7d2d") { [string](Invoke-7dTelnet $s $cmd 3000) } else { [string](Invoke-SpielRcon $s $cmd 15000) }; Send-Json $ctx @{ antwort = ($a -replace '§.', '') } } catch { Send-Text $ctx 400 "Befehl nicht gesendet: $($_.Exception.Message)" }
            return }
        "/api/spiel/spieler" {
            if (-not $darf.spieler) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            if (Test-SdSpiel $s.spiel) {
                if (-not $post) { Send-Json $ctx @{ online = @($l.spielerDetails | Where-Object { $_ }); namen = @($l.spieler); bans = @(Get-SdBans $s) }; return }
                if (-not $darf.steuern) { Send-Text $ctx 403 "Keine Berechtigung"; return }
                try { $a = Invoke-SdSpieler $s ([string]$b.aktion) ([string]$b.userId); Write-Log "Spieler $($s.name) von ${ich}: $($b.aktion) $($b.userId)"; Send-Json $ctx @{ meldung = $(if ($a) { $a } else { "erledigt" }) } } catch { Send-Text $ctx 400 $_.Exception.Message }
                return
            }
            if ($s.spiel -eq "7d2d") {
                if (-not $post) { $bans = @(); try { if (Get-SpielProzess $s) { $bans = @(([string](Invoke-7dTelnet $s "ban list" 1500) -split "`n" | Where-Object { $_ -match "^\s*\d{4}-" } | ForEach-Object { $_.Trim() })) } } catch {}
                    Send-Json $ctx @{ online = @($l.spielerDetails | Where-Object { $_ }); bans = $bans }; return }
                if (-not $darf.steuern) { Send-Text $ctx 403 "Keine Berechtigung"; return }
                $uid = [string]$b.userId; if ($uid -notmatch "^[A-Za-z0-9_\-]{1,64}$") { Send-Text $ctx 400 "Ungültige Spieler-ID"; return }
                try { $cmd7 = switch ([string]$b.aktion) { "kick" { "kick $uid" } "ban" { "ban add $uid 10 years" } "unban" { "ban remove $uid" } default { throw "Unbekannte Aktion" } }
                    [void](Invoke-7dTelnet $s $cmd7 1500); Write-Log "7D2D-Spieler $($s.name) von ${ich}: $cmd7"; Send-Json $ctx @{ meldung = "erledigt" } } catch { Send-Text $ctx 400 "Geht nur, wenn der Server läuft ($($_.Exception.Message))" }
                return
            }
            if ($s.spiel -eq "palworld") {
                $bl = Join-Path $s.pfad "Pal\Saved\SaveGames\banlist.txt"
                if (-not $post) { Send-Json $ctx @{ online = @($l.spielerDetails | Where-Object { $_ }); bans = @(if (Test-Path -LiteralPath $bl) { Get-Content -LiteralPath $bl | Where-Object { $_.Trim() } }) }; return }
                if (-not $darf.steuern) { Send-Text $ctx 403 "Keine Berechtigung"; return }
                $uid = [string]$b.userId; if ($uid -notmatch '^[A-Za-z0-9_\-]{3,64}$') { Send-Text $ctx 400 "Ungültige Spieler-ID"; return }
                try { switch ([string]$b.aktion) {
                        "kick" { [void](Invoke-PalRest $s "kick" @{ userid = $uid; message = "Du wurdest vom Server geworfen" } "POST") }
                        "ban" { [void](Invoke-PalRest $s "ban" @{ userid = $uid; message = "Du wurdest gebannt" } "POST") }
                        "unban" { [void](Invoke-PalRest $s "unban" @{ userid = $uid } "POST") }
                        default { throw "Unbekannte Aktion" } }
                    Write-Log "Palworld-Spieler $($s.name) von ${ich}: $($b.aktion) $uid"; Send-Json $ctx @{ meldung = "erledigt" } } catch { Send-Text $ctx 400 "Geht nur, wenn der Server läuft ($($_.Exception.Message))" }
                return
            }
            if (-not $post) {
                $lies = { param($n) $f = Join-Path $s.pfad $n; if (Test-Path -LiteralPath $f) { @((Get-Content -LiteralPath $f -Raw | ConvertFrom-Json) | ForEach-Object { $_.name }) } else { @() } }
                Send-Json $ctx @{ online = @($l.spieler); ops = @(& $lies "ops.json"); whitelist = @(& $lies "whitelist.json"); bans = @(& $lies "banned-players.json")
                    whitelistAn = ((Get-McProps $s)["white-list"] -eq "true") }; return }
            if (-not $darf.steuern) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            $name = [string]$b.name; if ($name -notmatch '^[A-Za-z0-9_]{2,16}$') { Send-Text $ctx 400 "Ungültiger Spielername"; return }
            $cmd = switch ([string]$b.aktion) { "kick" { "kick $name" } "ban" { "ban $name" } "pardon" { "pardon $name" } "op" { "op $name" } "deop" { "deop $name" }
                "whitelist-add" { "whitelist add $name" } "whitelist-remove" { "whitelist remove $name" } default { $null } }
            if (-not $cmd) { Send-Text $ctx 400 "Unbekannte Aktion"; return }
            Write-Log "Spiel-Spieler $($s.name) von ${ich}: $cmd"
            try { $a = [string](Invoke-SpielRcon $s $cmd 10000); Send-Json $ctx @{ meldung = ($a -replace '§.', '') } } catch { Send-Text $ctx 400 "Geht nur, wenn der Server läuft ($($_.Exception.Message))" }
            return }
        "/api/spiel/properties" {
            if (-not $darf.servermanager) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            if (Test-SdSpiel $s.spiel) {
                if (-not $post) { Send-Json $ctx @{ werte = (Get-SdWerte $s $darf.admin); startArgs = $s.startArgs }; return }
                if ((Get-SpielProzess $s) -and $s.spiel -ne "satisfactory") { Send-Text $ctx 409 "Bitte den Server zuerst stoppen. Viele Spiele überschreiben ihre Einstellungen beim Beenden."; return }
                try { $w = [ordered]@{}; foreach ($e in $b.werte.PSObject.Properties) { $w[$e.Name] = [string]$e.Value }
                    $g = @(); if ($w.Count) { $g = @(Set-SdWerte $s $w $darf.admin) }
                    if ($null -ne $b.startArgs) { if ([string]$b.startArgs -match "[\r\n]") { throw "Ungültige Startparameter" }; Set-Wert $s "startArgs" ([string]$b.startArgs).Trim(); Save-Spiele; $g += "Startparameter" }
                    Write-Log "Einstellungen $($s.name) geaendert von ${ich}: $(($g | ForEach-Object { if ($_ -match $SdGeheim) { ($_ -split ' / ')[0] + ' / (Passwort)' } else { $_ } }) -join ', ')"
                    Send-Json $ctx @{ meldung = "Gespeichert. Gilt beim nächsten Start." } } catch { Send-Text $ctx 400 $_.Exception.Message }
                return
            }
            if ($s.spiel -eq "subnautica") {
                if (-not $post) { $w0 = Get-NxWerte $s; $w0.Remove("ServerPassword"); $w0.Remove("AdminPassword"); Send-Json $ctx @{ werte = $w0 }; return }
                if (Get-SpielProzess $s) { Send-Text $ctx 409 "Bitte den Server zuerst stoppen"; return }
                $w = [ordered]@{}; foreach ($e in $b.werte.PSObject.Properties) { if ($e.Name -match "^[A-Za-z]\w*$" -and $e.Name -notmatch "Password" -and "$($e.Value)" -notmatch "[\r\n]") { $w[$e.Name] = [string]$e.Value } }
                if ($w.Count) { Set-NxWerte $s $w; Write-Log "Nitrox server.cfg $($s.name) geaendert von ${ich}: $($w.Keys -join ', ')" }
                Send-Json $ctx @{ meldung = "Gespeichert. Gilt beim nächsten Start." }; return
            }
            if ($s.spiel -eq "7d2d") {
                if (-not $post) { $w0 = Get-7dWerte $s; Send-Json $ctx @{ werte = $w0; startArgs = $s.startArgs }; return }
                if (Get-SpielProzess $s) { Send-Text $ctx 409 "Bitte den Server zuerst stoppen"; return }
                $w = [ordered]@{}; foreach ($e in $b.werte.PSObject.Properties) { if ($e.Name -match "^[A-Za-z0-9_]+$" -and "$($e.Value)" -notmatch "[\r\n]") { $w[$e.Name] = [string]$e.Value } }
                if ($w.Count) { Set-7dWerte $s $w; Write-Log "serverconfig.xml $($s.name) geaendert von ${ich}: $($w.Keys -join ', ')" }
                if ($null -ne $b.startArgs) { Set-Wert $s "startArgs" ([string]$b.startArgs).Trim(); Save-Spiele }
                Send-Json $ctx @{ meldung = "Gespeichert. Gilt beim nächsten Start." }; return
            }
            if ($s.spiel -eq "fs25") {
                if ($post) { Send-Text $ctx 400 "FS25-Einstellungen bitte in der FS25-Weboberfläche ändern"; return }
                $cfg = [xml](Get-Content -LiteralPath (Join-Path $s.datenPfad "dedicated_server\dedicatedServerConfig.xml") -Raw); $st0 = $cfg.gameserver.settings
                $w0 = [ordered]@{}; foreach ($n in $st0.ChildNodes) { if ($n.Name -notmatch "password") { $w0[$n.Name] = $n.InnerText } }
                $mods0 = @($cfg.gameserver.mods.mod | ForEach-Object { [string]$_.filename })
                $zugang = if ($darf.admin) { @{ benutzer = "admin"; passwort = [string](Get-FsXml $s).server.webserver.initial_admin.passphrase } } else { $null }
                Send-Json $ctx @{ werte = $w0; mods = $mods0; webUrl = (Get-FsWebUrl $s); zugang = $zugang; webPort = [int](Get-FsXml $s).server.webserver.port }; return
            }
            if ($s.spiel -eq "palworld") {
                if (-not $post) { $w0 = Get-PalWerte $s; $w0.Remove("AdminPassword"); Send-Json $ctx @{ werte = $w0; startArgs = $s.startArgs }; return }
                if (Get-SpielProzess $s) { Send-Text $ctx 409 "Bitte den Server zuerst stoppen. Palworld überschreibt die Einstellungen sonst beim Beenden."; return }
                $w = [ordered]@{}; foreach ($e in $b.werte.PSObject.Properties) { if ($e.Name -match '^[A-Za-z0-9_]+$' -and $e.Name -ne "AdminPassword" -and "$($e.Value)" -notmatch "[\r\n]") { $w[$e.Name] = [string]$e.Value } }
                if ($w.Count) { Set-PalWerte $s $w; Write-Log "PalWorldSettings $($s.name) geaendert von ${ich}: $($w.Keys -join ', ')" }
                if ($null -ne $b.startArgs) { Set-Wert $s "startArgs" ([string]$b.startArgs).Trim(); Save-Spiele }
                Send-Json $ctx @{ meldung = "Gespeichert. Gilt beim nächsten Start." }; return
            }
            if (-not $post) { $jvm = Join-Path $s.pfad "user_jvm_args.txt"; $xms = ""; $xmx = ""
                if (Test-Path -LiteralPath $jvm) { foreach ($z in Get-Content -LiteralPath $jvm) { if ($z -match '^-Xms(\S+)') { $xms = $Matches[1] }; if ($z -match '^-Xmx(\S+)') { $xmx = $Matches[1] } } }
                Send-Json $ctx @{ werte = (Get-McProps $s); xms = $xms; xmx = $xmx }; return }
            $w = [ordered]@{}; foreach ($e in $b.werte.PSObject.Properties) { if ($e.Name -match '^[a-z0-9.\-_]+$' -and "$($e.Value)" -notmatch "[\r\n]") { $w[$e.Name] = [string]$e.Value } }
            if ($w.Count) { Set-McProps $s $w; Write-Log "server.properties $($s.name) geaendert von ${ich}: $(($w.Keys | Where-Object { $_ -ne 'rcon.password' }) -join ', ')" }
            if ($b.xmx -or $b.xms) {
                foreach ($v in @($b.xms, $b.xmx)) { if ($v -and [string]$v -notmatch '^\d+[MG]$') { Send-Text $ctx 400 "RAM bitte wie 4G oder 4096M angeben"; return } }
                $jvm = Join-Path $s.pfad "user_jvm_args.txt"; $z = @(if (Test-Path -LiteralPath $jvm) { Get-Content -LiteralPath $jvm } else { @() })
                $z = @($z | Where-Object { $_ -notmatch '^-Xm[sx]' }); if ($b.xms) { $z = @("-Xms$($b.xms)") + $z }; if ($b.xmx) { $z = @("-Xmx$($b.xmx)") + $z }
                [IO.File]::WriteAllLines($jvm, [string[]]$z, (New-Object Text.UTF8Encoding $false)); Write-Log "RAM $($s.name): Xms=$($b.xms) Xmx=$($b.xmx) (von $ich)"
            }
            Send-Json $ctx @{ meldung = "Gespeichert. Gilt beim nächsten Start." }; return }
        "/api/spiel/einstellungen" {
            if (-not $darf.servermanager) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            foreach ($f in "autostart", "neustartAn", "backupAn", "backupVorNeustart") { if ($null -ne $b.$f) { Set-Wert $s $f ([bool]$b.$f) } }
            if ($b.neustartZeit) { if ([string]$b.neustartZeit -notmatch '^([01]\d|2[0-3]):[0-5]\d$') { Send-Text $ctx 400 "Uhrzeit ungültig"; return }; Set-Wert $s "neustartZeit" ([string]$b.neustartZeit) }
            if ($null -ne $b.backupStunden) { Set-Wert $s "backupStunden" ([math]::Max(1, [int]$b.backupStunden)) }
            if ($null -ne $b.backupBehalten) { Set-Wert $s "backupBehalten" ([math]::Max(1, [int]$b.backupBehalten)) }
            if ($null -ne $b.haenger) { Set-Wert $s "haenger" ([math]::Max(2, [math]::Min(60, [int]$b.haenger))) }
            if ($null -ne $b.kerne) { try { [void](ConvertTo-KernMaske ([string]$b.kerne)) } catch { Send-Text $ctx 400 $_.Exception.Message; return }; Set-Wert $s "kerne" ([string]$b.kerne).Trim(); $l.kerneAb = Get-Date }
            if ($null -ne $b.backupOrdner) { Set-Wert $s "backupOrdner" ([string]$b.backupOrdner).Trim() }
            if ($null -ne $b.neustartZeit2) { $z2 = [string]$b.neustartZeit2; if ($z2 -and $z2 -notmatch '^([01]\d|2[0-3]):[0-5]\d$') { Send-Text $ctx 400 "Uhrzeit 2 ungültig"; return }; Set-Wert $s "neustartZeit2" $z2 }
            if ($null -ne $b.neustartTage) { Set-Wert $s "neustartTage" @(@($b.neustartTage) | ForEach-Object { [int]$_ } | Where-Object { $_ -ge 0 -and $_ -le 6 } | Sort-Object -Unique) }
            if ($null -ne $b.warnMinuten) { Set-Wert $s "warnMinuten" ([math]::Max(0, [math]::Min(30, [int]$b.warnMinuten))) }
            if ($null -ne $b.updateVorNeustart) { Set-Wert $s "updateVorNeustart" ([bool]$b.updateVorNeustart) }
            if ($null -ne $b.name) { $nn = ([string]$b.name).Trim(); if ($nn -notmatch '^[\w .\-()]{2,40}$') { Send-Text $ctx 400 "Name ungültig"; return }; Set-Wert $s "name" $nn }
            Save-Spiele; Write-Log "Spiel-Einstellungen $($s.name) geaendert von $ich"
            Send-Json $ctx @{ meldung = "Einstellungen gespeichert" }; return }
        "/api/spiel/mods" {
            if (-not $darf.servermanager) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            try { Invoke-SpielMods $ctx $s $b $post $ich } catch { Send-Text $ctx 400 $_.Exception.Message }; return }
        "/api/spiel/dateien" {
            if (-not $darf.servermanager) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            try { Invoke-SpielDateien $ctx $s $b $q $post $ich } catch { Send-Text $ctx 400 $_.Exception.Message }; return }
        "/api/spiel/logs" {
            if (-not $darf.servermanager) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            $art = [string]$q["art"]; if (-not $art) { Send-Json $ctx @{ arten = (Get-SpielLogArten $s); startBefehl = (Get-SpielStartAnzeige $s) }; return }
            Send-Json $ctx @{ zeilen = [string[]]@(Get-SpielLogZeilen $s $art) }; return }
        "/api/spiel/umzug" {
            if (-not $darf.admin) { Send-Text $ctx 403 "Nur für Admins"; return }
            if ($s.spiel -eq "subnautica") { Send-Text $ctx 400 "Für Nitrox gibt es keinen Umzug"; return }
            if ($s.spiel -eq "fs25") { Get-Process dedicatedServer -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep -Seconds 2 }
            if (Get-SpielProzess $s) { Send-Text $ctx 409 "Bitte den Server zuerst stoppen"; return }
            if ($l.installJob -or $l.updateProz) { Send-Text $ctx 409 "Erst die laufende Installation bzw. das Update abwarten"; return }
            try { Set-Wert $s "soll" "aus"; Save-Spiele; Send-Json $ctx @{ meldung = (Start-ServerUmzug $s.id $s.name $s.pfad ([string]$b.ziel) ([bool]$b.loeschen) $ich) } } catch { Send-Text $ctx 400 $_.Exception.Message }; return }
        "/api/spiel/installieren" {
            if (-not ($darf.servermanager -and $darf.steuern)) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            if ($s.spiel -ne "minecraft") { Send-Text $ctx 400 "Nur für Minecraft"; return }
            try { Start-McInstallation $s $b $ich; Send-Json $ctx @{ meldung = "Installation gestartet. Der Fortschritt steht unter Logs > Installation." } } catch { Send-Text $ctx 400 $_.Exception.Message }; return }
        "/api/spiel/backups" {
            if (-not $darf.servermanager) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            $ordner = Get-SpielBackupOrdner $s; $muster = (($s.name -replace '[^\w\-]', '_') + "_*.zip")
            $dateien = @(Get-ChildItem -LiteralPath $ordner -Filter $muster -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
            if (-not $post) { Send-Json $ctx @{ ordner = $ordner; liste = @($dateien | ForEach-Object { @{ name = $_.Name; zeit = $_.LastWriteTime.ToString("s"); gb = [math]::Round($_.Length / 1GB, 2) } }) }; return }
            $f = $dateien | Where-Object { $_.Name -eq [string]$b.datei } | Select-Object -First 1; if (-not $f) { Send-Text $ctx 404 "Backup nicht gefunden"; return }
            if ([string]$b.aktion -eq "loeschen") { Remove-Item -LiteralPath $f.FullName -Force; Write-Log "Spiel-Backup geloescht: $($f.Name) (von $ich)"; Send-Json $ctx @{ meldung = "$($f.Name) gelöscht" }; return }
            if ([string]$b.aktion -ne "wiederherstellen") { Send-Text $ctx 400 "Unbekannte Aktion"; return }
            if (Get-SpielProzess $s) { Send-Text $ctx 409 "Bitte den Server zuerst stoppen"; return }
            # aktuellen Stand der betroffenen Ordner/Dateien beiseitelegen, dann entpacken
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $basis = if ($s.datenPfad) { $s.datenPfad } else { $s.pfad }
            $zip = [IO.Compression.ZipFile]::OpenRead($f.FullName); $stamp = (Get-Date).ToString("yyyy-MM-dd_HH-mm-ss"); $sicher = Join-Path $basis "_vor_Wiederherstellung_$stamp"
            try {
                $oben = @($zip.Entries | ForEach-Object { ($_.FullName -split '/')[0] } | Select-Object -Unique)
                New-Item -ItemType Directory -Force -Path $sicher | Out-Null
                foreach ($o in $oben) { $q0 = Join-Path $basis $o; if (Test-Path -LiteralPath $q0) { Move-Item -LiteralPath $q0 -Destination $sicher } }
                foreach ($e in $zip.Entries) { if (-not $e.Name -or $e.FullName -match '\.\.') { continue }; $z0 = Join-Path $basis ($e.FullName -replace '/', '\'); New-Item -ItemType Directory -Force -Path (Split-Path $z0) | Out-Null; [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $z0, $true) }
            } finally { $zip.Dispose() }
            Write-Log "Spiel-Backup wiederhergestellt: $($s.name) $($f.Name), vorheriger Stand in $sicher (von $ich)"
            Send-Json $ctx @{ meldung = "$($f.Name) zurückgespielt. Der vorherige Stand liegt in $sicher." }; return }
    }
    Send-Text $ctx 404 "Unbekannt"
}
