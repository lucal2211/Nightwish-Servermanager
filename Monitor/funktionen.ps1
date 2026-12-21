# Nightwish Servermanager - weitere Funktionen (kostenlos):
# geplante Befehle und Nachrichten, Aktionsprotokoll, Zwei-Faktor-Anmeldung (TOTP), Port-Pruefung, oeffentliche Statusseite.
# Wird nach steamspiele.ps1 per Dot-Source geladen.
Add-Type -AssemblyName System.Security

# ---------- Konsolenbefehl an einen Spiel-Server (je nach Spiel RCON, Telnet, Nitrox, API) ----------
function Invoke-SpielKonsolenBefehl($s, $cmd) {
    if (Test-SdSpiel $s.spiel) { return (Invoke-SdBefehl $s $cmd) }
    switch ($s.spiel) {
        "subnautica" { return [string](Invoke-NxBefehl $s $cmd) }
        "7d2d" { return [string](Invoke-7dTelnet $s $cmd 3000) }
        "fs25" { throw "FS25 hat keine Server-Konsole für Befehle" }
    }
    [string](Invoke-SpielRcon $s $cmd 15000)
}

# ---------- Geplante Befehle und Nachrichten (je Server, nur wenn er laeuft) ----------
function Invoke-GeplanteBefehle($s, $l, $proz, $jetzt) {
    if (-not $proz -or $l.phase -or -not $s.befehle) { return }
    if (-not $l.befehlStand) { $l.befehlStand = @{} }
    foreach ($e in @($s.befehle)) {
        if (-not $e -or $e.aus -or -not $e.text) { continue }
        $faellig = $false; $id = [string]$e.id
        if ($e.modus -eq "intervall") {
            $m = [math]::Max(5, [int]$e.minuten); $letzt = $l.befehlStand[$id]
            if (-not $letzt) { $l.befehlStand[$id] = $jetzt; continue }
            if (($jetzt - $letzt).TotalMinutes -ge $m) { $faellig = $true; $l.befehlStand[$id] = $jetzt }
        } else {
            $zt = [datetime]::MinValue; if (-not [datetime]::TryParseExact("$($jetzt.ToString('yyyy-MM-dd')) $($e.zeit)", "yyyy-MM-dd HH:mm", $null, "None", [ref]$zt)) { continue }
            $tage = @($e.tage | Where-Object { $null -ne $_ } | ForEach-Object { [int]$_ }); if ($tage.Count -and $tage -notcontains [int]$zt.DayOfWeek) { continue }
            $schl = $zt.ToString("s"); if ($jetzt -ge $zt -and $jetzt -lt $zt.AddMinutes(5) -and $l.befehlStand[$id] -ne $schl) { $faellig = $true; $l.befehlStand[$id] = $schl }
        }
        if (-not $faellig) { continue }
        try { if ($e.art -eq "befehl") { [void](Invoke-SpielKonsolenBefehl $s ([string]$e.text)) } else { Send-SpielNachricht $s ([string]$e.text) }; Write-Log "Geplant ($($s.name)): $($e.art) $($e.text)" }
        catch { Write-Log "Geplant ($($s.name)) fehlgeschlagen: $($e.text): $($_.Exception.Message)" }
    }
}
function Invoke-SpielZusatzApi($ctx, $pfad, $s, $b, $post, $ich, $darf) {
    switch ($pfad) {
        "/api/spiel/bekannte" { if (-not $darf.spieler) { Send-Text $ctx 403 "Keine Berechtigung"; return }; Send-Json $ctx @{ liste = @(Get-SpielBekannte ([string]$s.id)) }; return }
        "/api/spiel/verlauf" { $h = [math]::Max(1, [math]::Min(2160, [double]$ctx.Request.QueryString["stunden"])); if (-not [double]$ctx.Request.QueryString["stunden"]) { $h = 24 }
            Send-Json $ctx @{ punkte = @(Get-SpielVerlauf ([string]$s.id) $h); stunden = $h }; return }
        "/api/spiel/befehle" {
            if (-not $darf.servermanager) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            if (-not $post) { Send-Json $ctx @{ liste = @($s.befehle | Where-Object { $_ }) }; return }
            if (-not $darf.steuern) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            $liste = New-Object System.Collections.ArrayList; foreach ($e in @($s.befehle | Where-Object { $_ })) { [void]$liste.Add($e) }
            switch ([string]$b.aktion) {
                "anlegen" {
                    $text = ([string]$b.text).Trim(); if (-not $text -or $text.Length -gt 300 -or $text -match "[\r\n]") { throw "Text fehlt oder ist zu lang (höchstens 300 Zeichen, eine Zeile)" }
                    $art = if ([string]$b.art -eq "befehl") { "befehl" } else { "nachricht" }; $modus = if ([string]$b.modus -eq "intervall") { "intervall" } else { "zeit" }
                    $e = [ordered]@{ id = [guid]::NewGuid().ToString("N").Substring(0, 8); art = $art; text = $text; modus = $modus }
                    if ($modus -eq "zeit") { if ([string]$b.zeit -notmatch '^([01]\d|2[0-3]):[0-5]\d$') { throw "Uhrzeit ungültig" }; $e.zeit = [string]$b.zeit; $e.tage = @(@($b.tage) | Where-Object { $null -ne $_ } | ForEach-Object { [int]$_ } | Where-Object { $_ -ge 0 -and $_ -le 6 } | Sort-Object -Unique) }
                    else { $e.minuten = [math]::Max(5, [math]::Min(1440, [int]$b.minuten)) }
                    if ($liste.Count -ge 50) { throw "Höchstens 50 geplante Einträge pro Server" }
                    [void]$liste.Add([pscustomobject]$e); Write-Log "Geplant angelegt ($($s.name)) von ${ich}: $art $modus $text" }
                "entfernen" { $alt = $liste | Where-Object { $_.id -eq [string]$b.eid } | Select-Object -First 1; if ($alt) { $liste.Remove($alt) } }
                "umschalten" { $alt = $liste | Where-Object { $_.id -eq [string]$b.eid } | Select-Object -First 1; if ($alt) { Set-Wert $alt "aus" (-not [bool]$alt.aus) } }
                default { throw "Unbekannte Aktion" }
            }
            Set-Wert $s "befehle" @($liste.ToArray()); Save-Spiele; Send-Json $ctx @{ meldung = "Gespeichert" }; return }
        "/api/spiel/wipe" {
            if ($s.spiel -ne "rust") { throw "Den Wipe-Planer gibt es nur für Rust" }
            if (-not $post) { Send-Json $ctx @{ wipe = $s.wipe; naechster = $(try { $n = Get-NaechsterWipe $s; if ($n) { $n.ToString("s") } else { $null } } catch { $null }); seed = (Get-SdIntern $s)["Seed"] }; return }
            if (-not ($darf.servermanager -and $darf.steuern)) { Send-Text $ctx 403 "Keine Berechtigung"; return }
            if ([string]$b.aktion -eq "jetzt") { $txt = Invoke-RustWipe $s ([bool]$b.blueprints) ([bool]$b.neuerSeed) "von $ich"; Send-Json $ctx @{ meldung = $txt }; return }
            if ([string]$b.zeit -and [string]$b.zeit -notmatch '^([01]\d|2[0-3]):[0-5]\d$') { throw "Uhrzeit ungültig" }
            $rh = if ([string]$b.rhythmus -in "woche", "zweiwochen", "monat") { [string]$b.rhythmus } else { "monat" }
            $alt = $s.wipe; $w = [pscustomobject][ordered]@{ an = [bool]$b.an; rhythmus = $rh; tag = [math]::Max(0, [math]::Min(6, [int]$b.tag)); zeit = $(if ($b.zeit) { [string]$b.zeit } else { "20:00" }); blueprints = [bool]$b.blueprints; neuerSeed = [bool]$b.neuerSeed; update = [bool]$b.update; letzter = $(if ($alt) { $alt.letzter } else { $null }) }
            Set-Wert $s "wipe" $w; Save-Spiele; Write-Log "Rust-Wipe-Plan $($s.name) von ${ich}: an=$($w.an) $rh Tag $($w.tag) $($w.zeit) BP=$($w.blueprints)"
            Send-Json $ctx @{ meldung = "Wipe-Plan gespeichert" }; return }
        "/api/spiel/workshop" { if (-not $darf.servermanager) { Send-Text $ctx 403 "Keine Berechtigung"; return }; Send-Json $ctx (Get-SdModListe $s); return }
    }
}

# ---------- Aktionsprotokoll: wer hat wann was ausgeloest (alle POST-Anfragen nach der Anmeldung) ----------
$AktionsDatei = Join-Path $Daten "aktionen.jsonl"
$AktionGeheim = '(?i)^(passwort|alt|neu|pw|schluessel|token|inhalt|code|url|geheim|secret|key|accesskey|secretkey|rconpw|bottoken)$'
function Get-AktionsText($o, $tiefe = 0) {
    if ($null -eq $o) { return $null }
    if ($o -is [System.Management.Automation.PSCustomObject]) { $h = [ordered]@{}
        foreach ($p in $o.PSObject.Properties) { if ($p.Name -match $AktionGeheim) { $h[$p.Name] = "***"; continue }
            if ($p.Name -eq "werte" -and $p.Value -is [System.Management.Automation.PSCustomObject]) { $h["werte"] = @($p.Value.PSObject.Properties | ForEach-Object { $_.Name }) -join ", "; continue }
            $h[$p.Name] = if ($tiefe -lt 2) { Get-AktionsText $p.Value ($tiefe + 1) } else { "…" } }
        return $h }
    if ($o -is [string] -and $o.Length -gt 120) { return $o.Substring(0, 120) + "…" }
    $o
}
function Add-Aktion($ctx, $wer, $pfad) {
    try {
        $b = $null; if ($script:BodyCtx -eq $ctx -and $script:BodyText) { try { $b = $script:BodyText | ConvertFrom-Json } catch {} }
        $det = if ($b) { ConvertTo-Json -InputObject (Get-AktionsText $b) -Compress -Depth 4 } else { "" }; if ($det.Length -gt 600) { $det = $det.Substring(0, 600) + "…" }
        if (-not $b -and $ctx.Request.QueryString["name"]) { $det = "Datei: " + [string]$ctx.Request.QueryString["name"] }
        Write-Aktion $wer (Get-ClientIp $ctx) $pfad $det
    } catch {}
}
function Write-Aktion($wer, $ip, $pfad, $det) {
    try {
        $z = ConvertTo-Json -InputObject ([ordered]@{ zeit = (Get-Date).ToString("s"); wer = [string]$wer; ip = [string]$ip; pfad = [string]$pfad; details = [string]$det }) -Compress
        [IO.File]::AppendAllText($AktionsDatei, $z + "`n", (New-Object Text.UTF8Encoding $false))
        if ((Get-Item -LiteralPath $AktionsDatei).Length -gt 15MB) { $rest = @(Get-Content -LiteralPath $AktionsDatei -Tail 30000 -Encoding UTF8); [IO.File]::WriteAllLines($AktionsDatei, [string[]]$rest, (New-Object Text.UTF8Encoding $false)) }
    } catch {}
}
function Get-Aktionen($anzahl, $filter) {
    if (-not (Test-Path -LiteralPath $AktionsDatei)) { return @() }
    $z = @(Get-Content -LiteralPath $AktionsDatei -Tail 20000 -Encoding UTF8)
    if ($filter) { $f = [regex]::Escape($filter); $z = @($z | Where-Object { $_ -match "(?i)$f" }) }
    [array]::Reverse($z); @($z | Select-Object -First $anzahl | ForEach-Object { try { $_ | ConvertFrom-Json } catch {} })
}

# ---------- Zwei-Faktor-Anmeldung (TOTP, z. B. Google Authenticator, Aegis, 1Password) ----------
$B32 = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"
function ConvertTo-Base32([byte[]]$b) { $sb = New-Object Text.StringBuilder; $wert = 0; $bits = 0
    foreach ($x in $b) { $wert = (($wert -shl 8) -bor $x) -band 0xFFFF; $bits += 8; while ($bits -ge 5) { [void]$sb.Append($B32[($wert -shr ($bits - 5)) -band 31]); $bits -= 5 } }
    if ($bits -gt 0) { [void]$sb.Append($B32[($wert -shl (5 - $bits)) -band 31]) }; $sb.ToString() }
function ConvertFrom-Base32([string]$t) { $t = $t.ToUpper() -replace '[^A-Z2-7]', ''; $l = New-Object System.Collections.Generic.List[byte]; $wert = 0; $bits = 0
    foreach ($c in $t.ToCharArray()) { $wert = (($wert -shl 5) -bor $B32.IndexOf($c)) -band 0xFFFF; $bits += 5; if ($bits -ge 8) { $l.Add([byte](($wert -shr ($bits - 8)) -band 255)); $bits -= 8 } }
    , $l.ToArray() }
function Get-TotpCode([byte[]]$key, [long]$zaehler) {
    $c = [BitConverter]::GetBytes($zaehler); [Array]::Reverse($c)
    $hm = New-Object Security.Cryptography.HMACSHA1 (, $key); $h = $hm.ComputeHash($c); $hm.Dispose(); $o = $h[19] -band 0xF
    $v = (([int]($h[$o] -band 0x7F)) -shl 24) -bor ([int]$h[$o + 1] -shl 16) -bor ([int]$h[$o + 2] -shl 8) -bor [int]$h[$o + 3]
    ($v % 1000000).ToString("000000")
}
function Protect-Text($t) { [Convert]::ToBase64String([Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($t), $null, "LocalMachine")) }
function Unprotect-Text($t) { [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([Convert]::FromBase64String($t), $null, "LocalMachine")) }
function Test-TotpCode($geheimB32, $code, $letzter) {   # gibt den benutzten Zaehler zurueck oder $null
    $code = ([string]$code) -replace '\s', ''; if ($code -notmatch '^\d{6}$') { return $null }
    $key = ConvertFrom-Base32 $geheimB32; $z = [long][math]::Floor([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() / 30)
    foreach ($d in 0, -1, 1) { $zz = $z + $d; if ($letzter -and $zz -le [long]$letzter) { continue }; if ((Get-TotpCode $key $zz) -eq $code) { return $zz } }
    $null
}
function Test-ZweiFaktor($e, $code) {   # fuer den Login: $true, wenn der Code passt (merkt sich den Zaehler gegen Wiederverwendung)
    $z = Test-TotpCode (Unprotect-Text ([string]$e.totp)) $code $e.totpZaehler; if ($null -eq $z) { return $false }
    $e["totpZaehler"] = $z; Save-Benutzer; $true
}
function Invoke-ZweiFaktorApi($ctx, $ich) {
    $e = $Benutzer[$ich]
    if ($ctx.Request.HttpMethod -eq "GET") { Send-Json $ctx @{ an = [bool]$e.totp }; return }
    $b = Read-Body $ctx
    switch ([string]$b.aktion) {
        "start" { if ($e.totp) { Send-Text $ctx 400 "Die Zwei-Faktor-Anmeldung ist schon an."; return }
            $g = ConvertTo-Base32 (New-Zufall 20); $e["totpNeu"] = Protect-Text $g; Save-Benutzer
            $aussteller = [uri]::EscapeDataString("Nightwish Servermanager")
            Send-Json $ctx @{ geheim = ($g -replace '(.{4})', '$1 ').Trim(); link = "otpauth://totp/${aussteller}:$([uri]::EscapeDataString($ich))?secret=$g&issuer=$aussteller&digits=6&period=30" }; return }
        "bestaetigen" { if (-not $e.totpNeu) { Send-Text $ctx 400 "Bitte zuerst einrichten."; return }
            $g = Unprotect-Text ([string]$e.totpNeu); $z = Test-TotpCode $g ([string]$b.code) $null
            if ($null -eq $z) { Send-Text $ctx 400 "Der Code stimmt nicht. Uhrzeit auf dem Handy prüfen und den aktuellen Code eingeben."; return }
            $e["totp"] = $e.totpNeu; $e["totpNeu"] = $null; $e["totpZaehler"] = $z; Save-Benutzer; Write-Log "2FA eingeschaltet: $ich"
            Send-Json $ctx @{ meldung = "Zwei-Faktor-Anmeldung ist an. Ab der nächsten Anmeldung wird der Code abgefragt." }; return }
        "aus" { if (-not $e.totp) { Send-Json $ctx @{ meldung = "War schon aus" }; return }
            if (-not (Test-Passwort $e ([string]$b.passwort))) { Send-Text $ctx 400 "Das Passwort stimmt nicht."; return }
            if (-not (Test-ZweiFaktor $e ([string]$b.code))) { Send-Text $ctx 400 "Der Code stimmt nicht."; return }
            $e["totp"] = $null; $e["totpZaehler"] = $null; Save-Benutzer; Write-Log "2FA ausgeschaltet: $ich"; Send-Json $ctx @{ meldung = "Zwei-Faktor-Anmeldung ist aus." }; return }
    }
    Send-Text $ctx 400 "Unbekannte Aktion"
}

# ---------- Port-Pruefung: lauscht der Server, ist die Windows-Firewall offen? ----------
$FirewallCache = $null
function Get-FirewallFreigaben {
    if ($script:FirewallCache -and ((Get-Date) - $script:FirewallCache.zeit).TotalSeconds -lt 60) { return $script:FirewallCache }
    $regeln = @(Get-NetFirewallRule -Direction Inbound -Enabled True -Action Allow -ErrorAction SilentlyContinue)
    $namen = New-Object 'System.Collections.Generic.HashSet[string]'; foreach ($r in $regeln) { [void]$namen.Add($r.Name) }
    $pf = @(Get-NetFirewallPortFilter -All -ErrorAction SilentlyContinue | Where-Object { $namen.Contains($_.InstanceID) } | ForEach-Object { @{ proto = [string]$_.Protocol; ports = @($_.LocalPort | ForEach-Object { [string]$_ }); id = $_.InstanceID } })
    $af = @{}; foreach ($a in @(Get-NetFirewallApplicationFilter -All -ErrorAction SilentlyContinue | Where-Object { $namen.Contains($_.InstanceID) })) { $af[$a.InstanceID] = $(if ($a.Package) { "paket:" + $a.Package } else { [string]$a.Program }) }
    # Regeln, die nur fuer einen Windows-Dienst gelten, oeffnen den Port nicht fuer Spielserver
    foreach ($sf in @(Get-NetFirewallServiceFilter -All -ErrorAction SilentlyContinue | Where-Object { $namen.Contains($_.InstanceID) -and $_.Service -and $_.Service -ne "Any" })) { $af[$sf.InstanceID] = "dienst:" + $sf.Service }
    $script:FirewallCache = @{ zeit = Get-Date; ports = $pf; programme = $af }; $script:FirewallCache
}
function Test-FirewallOffen($fw, [int]$port, $proto, $exe) {
    foreach ($r in $fw.ports) {
        $prog = $fw.programme[$r.id]; $progOk = (-not $prog -or $prog -eq "Any" -or ($exe -and $prog -eq $exe -and $prog -notlike "*:*" -or ($exe -and [Environment]::ExpandEnvironmentVariables($prog) -eq $exe)))
        if (-not $progOk) { continue }
        if ($r.proto -notin "Any", $proto) { continue }
        foreach ($p in $r.ports) { if ($p -eq "Any") { return $true }
            if ($p -match '^(\d+)-(\d+)$' -and $port -ge [int]$Matches[1] -and $port -le [int]$Matches[2]) { return $true }
            if ($p -match '^\d+$' -and [int]$p -eq $port) { return $true } }
    }
    $false
}
function Get-PortPruefung {
    $udp = New-Object 'System.Collections.Generic.HashSet[int]'; foreach ($x in @(Get-NetUDPEndpoint -ErrorAction SilentlyContinue)) { [void]$udp.Add([int]$x.LocalPort) }
    $tcp = New-Object 'System.Collections.Generic.HashSet[int]'; foreach ($x in @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue)) { [void]$tcp.Add([int]$x.LocalPort) }
    $fw = Get-FirewallFreigaben; $zeilen = @()
    if (Test-Modul "ark") { foreach ($d in @(Get-ServerDefinitionen)) { if (-not [int]$d.Port) { continue }; $on = [bool]($Status[$d.Name] -and $Status[$d.Name].online)
        $exe = Join-Path $d.Pfad "ShooterGame\Binaries\Win64\ArkAscendedServer.exe"
        $zeilen += [ordered]@{ server = $d.Name; spiel = "ARK"; port = [int]$d.Port; proto = "UDP"; zweck = "Spiel"; extern = $true; online = $on; lauscht = $(if ($on) { $udp.Contains([int]$d.Port) } else { $null }); firewall = (Test-FirewallOffen $fw ([int]$d.Port) "UDP" $exe) } } }
    foreach ($s in @($SpielServer)) { if (-not (Test-Modul $s.spiel)) { continue }; $on = [bool](Get-SpielLauf $s.id).online
        $exe = if (Test-SdSpiel $s.spiel) { Get-SdExe $s } else { $null }; $sn = if (Test-SdSpiel $s.spiel) { $SpielDefs[$s.spiel].name } else { $s.spiel }
        foreach ($p in @(Get-SpielPorte $s)) { $set = if ($p.proto -eq "UDP") { $udp } else { $tcp }
            $zeilen += [ordered]@{ server = $s.name; spiel = $sn; port = $p.port; proto = $p.proto; zweck = $p.zweck; extern = $p.extern; online = $on; lauscht = $(if ($on) { $set.Contains([int]$p.port) } else { $null }); firewall = $(if ($p.extern) { Test-FirewallOffen $fw ([int]$p.port) $p.proto $exe } else { $null }) } } }
    $web = [int]$K.Port; $zeilen += [ordered]@{ server = "Servermanager"; spiel = "Weboberfläche"; port = $web; proto = "TCP"; zweck = "Weboberfläche"; extern = $false; online = $true; lauscht = $tcp.Contains($web); firewall = (Test-FirewallOffen $fw $web "TCP" $null) }
    $zeilen
}
function Invoke-PortApi($ctx, $ich, $darf) {
    if (-not $darf.admin) { Send-Text $ctx 403 "Nur für Admins"; return }
    if ($ctx.Request.HttpMethod -eq "GET") { if ($ctx.Request.QueryString["neu"]) { $script:FirewallCache = $null }; Send-Json $ctx @{ zeilen = @(Get-PortPruefung); oeffentlicheIp = $OeffentlicheIP }; return }
    $b = Read-Body $ctx; $port = [int]$b.port; $proto = ([string]$b.proto).ToUpper()
    if ($port -lt 1 -or $port -gt 65535 -or $proto -notin "TCP", "UDP") { Send-Text $ctx 400 "Port oder Protokoll ungültig"; return }
    $name = ("Nightwish " + (([string]$b.name) -replace '[^\w .\-()]', '') + " $proto $port").Trim()
    New-NetFirewallRule -DisplayName $name -Group "Nightwish Servermanager" -Direction Inbound -Action Allow -Protocol $proto -LocalPort $port -Profile Any | Out-Null
    $script:FirewallCache = $null; Write-Log "Firewall-Regel angelegt von ${ich}: $name"
    Send-Json $ctx @{ meldung = "Firewall-Regel '$name' angelegt. Am Router muss der Port gegebenenfalls zusätzlich weitergeleitet werden." }
}

# ---------- Oeffentliche Statusseite (/status, ohne Anmeldung, nur wenn eingeschaltet) ----------
$StatusCache = $null
function Get-StatusSeitenKonfig { $c = $K.StatusSeite; if (-not $c) { return [pscustomobject]@{ an = $false; titel = "Nightwish Server"; text = ""; namen = $false; aus = @() } }; $c }
function Get-OeffentlicherStatus {
    if ($script:StatusCache -and ((Get-Date) - $script:StatusCache.zeit).TotalSeconds -lt 10) { return $script:StatusCache.daten }
    $c = Get-StatusSeitenKonfig; $aus = @($c.aus | Where-Object { $_ }); $liste = @()
    if (Test-Modul "ark") { foreach ($n in @($Status.Keys | Sort-Object)) { if ($aus -contains "ark:$n") { continue }; $x = $Status[$n]
        $liste += [ordered]@{ id = "ark:$n"; spiel = "ARK: Survival Ascended"; name = $n; online = [bool]$x.online; wartung = (Test-Wartung "ark:$n"); spieler = [int]$x.anzahl; max = $x.max; karte = $x.map; version = $x.version; namen = $(if ($c.namen) { @($x.spieler | ForEach-Object { $_.name }) } else { @() }) } } }
    foreach ($s in @($SpielServer)) { if (-not (Test-Modul $s.spiel) -or $aus -contains $s.id) { continue }; $l = Get-SpielLauf $s.id
        $sn = if (Test-SdSpiel $s.spiel) { $SpielDefs[$s.spiel].name } else { @{ minecraft = "Minecraft"; palworld = "Palworld"; fs25 = "Farming Simulator 25"; "7d2d" = "7 Days to Die"; subnautica = "Subnautica (Nitrox)" }[$s.spiel] }
        $liste += [ordered]@{ id = [string]$s.id; spiel = $sn; name = $s.name; online = [bool]$l.online; wartung = (Test-Wartung $s.id); spieler = @($l.spieler).Count; max = $l.max; karte = $l.karte; version = $l.version; namen = $(if ($c.namen) { @($l.spieler | Where-Object { $_ -notmatch '^Spieler \d+$' }) } else { @() }) } }
    $liste = @(Get-StatusServerExtras $c $liste); foreach ($s in $liste) { $s.Remove("id") }
    $design = Get-StatusDesign $c
    $d = [ordered]@{ titel = [string]$c.titel; text = [string]$c.text; zeit = (Get-Date).ToString("s"); sprache = $(if ($design -and $design.sprache) { [string]$design.sprache } else { [string](Get-KonfigWert "StandardSprache" "en") }); design = $design; server = $liste }
    $script:StatusCache = @{ zeit = Get-Date; daten = $d }; $d
}
# Eigenes Design der Statusseite gibt es nur in Pro. Free: Standard-Design, gespeicherte Design-Werte bleiben unangetastet.
function Get-StatusDesign($c) { $null }
function Get-StatusServerExtras($c, $liste) { $liste }
function ConvertTo-StatusDesign($neu, $alt) { $alt }
function Invoke-StatusOeffentlich($ctx, $pfad) {   # $true = beantwortet
    if ($pfad -notin "/status", "/api/oeffentlich/status") { return $false }
    if (-not (Get-StatusSeitenKonfig).an) { Send-Text $ctx 404 "Nicht gefunden"; return $true }
    if ($pfad -eq "/status") { Send-Antwort $ctx 200 "text/html; charset=utf-8" ([IO.File]::ReadAllBytes((Join-Path $Basis "status.html"))); return $true }
    $ctx.Response.AddHeader("Access-Control-Allow-Origin", "*"); Send-Json $ctx (Get-OeffentlicherStatus); $true
}
function Invoke-StatusSeitenApi($ctx, $ich, $darf) {
    if (-not $darf.admin) { Send-Text $ctx 403 "Nur für Admins"; return }
    if ($ctx.Request.HttpMethod -eq "GET") {
        $auswahl = @(); if (Test-Modul "ark") { $auswahl += @($Status.Keys | Sort-Object | ForEach-Object { @{ id = "ark:$_"; name = "ARK: $_" } }) }
        $auswahl += @($SpielServer | Where-Object { Test-Modul $_.spiel } | ForEach-Object { @{ id = $_.id; name = $_.name } })
        Send-Json $ctx @{ konfig = (Get-StatusSeitenKonfig); server = $auswahl }; return }
    $b = Read-Body $ctx; $t = ([string]$b.titel).Trim(); if ($t.Length -gt 80) { $t = $t.Substring(0, 80) }; $tx = ([string]$b.text).Trim(); if ($tx.Length -gt 1000) { $tx = $tx.Substring(0, 1000) }
    $alt = Get-StatusSeitenKonfig
    $c = [pscustomobject][ordered]@{ an = [bool]$b.an; titel = $(if ($t) { $t } else { "Nightwish Server" }); text = $tx; namen = [bool]$b.namen; aus = @(@($b.aus) | Where-Object { $_ } | ForEach-Object { [string]$_ }); design = (ConvertTo-StatusDesign $b.design $alt.design) }
    if ($K.PSObject.Properties["StatusSeite"]) { $K.StatusSeite = $c } else { $K | Add-Member -NotePropertyName StatusSeite -NotePropertyValue $c }
    Save-Konfig; $script:StatusCache = $null; Write-Log "Statusseite geaendert von ${ich}: an=$($c.an)"
    Send-Json $ctx @{ meldung = $(if ($c.an) { "Statusseite ist an: /status" } else { "Statusseite ist aus" }) }
}

# ---------- Spielerzahlen der anderen Spiele je Minute (ARK schreibt seine in zaehlung\) ----------
$script:SpielZaehlMinute = ""
function Save-SpielZaehlung {
    $jetzt = Get-Date; $minute = $jetzt.ToString("yyyy-MM-dd HH:mm"); if ($minute -eq $script:SpielZaehlMinute) { return }; $script:SpielZaehlMinute = $minute
    $zeilen = @(foreach ($s in @($SpielServer)) { if (-not (Test-Modul $s.spiel)) { continue }; $l = Get-SpielLauf $s.id
        "{0};{1};{2};{3}" -f $minute, $s.id, @($l.spieler | Where-Object { $_ }).Count, [int][bool]$l.online })
    try { Update-SpielSpieler $jetzt } catch { Write-Log "Spielerliste Fehler: $($_.Exception.Message)" }
    if (-not $zeilen.Count) { return }
    $d = Join-Path $Daten "zaehlung_spiele"; if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
    Add-Content -LiteralPath (Join-Path $d ("{0:yyyy-MM-dd}.csv" -f $jetzt)) -Value $zeilen -Encoding UTF8
}

# Bekannte Spieler der anderen Spiele (wie die ARK-Spielerliste): je Server und Name erstmals, zuletzt, Spielzeit. Spiele, die nur die Anzahl melden, fehlen hier.
$script:SpielSpieler = $null
function Update-SpielSpieler([datetime]$jetzt) {
    $datei = Join-Path $Daten "spieler_spiele.json"
    if ($null -eq $script:SpielSpieler) { $script:SpielSpieler = @{}
        if (Test-Path -LiteralPath $datei) { try { foreach ($p in @((Get-Content -LiteralPath $datei -Raw -Encoding UTF8 | ConvertFrom-Json).PSObject.Properties)) {
            $script:SpielSpieler[$p.Name] = @{ id = [string]$p.Value.id; name = [string]$p.Value.name; erst = [string]$p.Value.erst; zuletzt = [string]$p.Value.zuletzt; minuten = [int]$p.Value.minuten } } } catch {} } }
    $neu = $false; $z = $jetzt.ToString("s")
    foreach ($s in @($SpielServer)) { if (-not (Test-Modul $s.spiel)) { continue }; $l = Get-SpielLauf $s.id; if (-not $l.online) { continue }
        foreach ($n in @($l.spieler | Where-Object { $_ -is [string] -and $_ -and $_ -notmatch '^Spieler \d+$' })) { $k = "$($s.id)|$n"
            $e = $script:SpielSpieler[$k]; if (-not $e) { $e = @{ id = [string]$s.id; name = $n; erst = $z; zuletzt = $z; minuten = 0 }; $script:SpielSpieler[$k] = $e }
            $e.zuletzt = $z; $e.minuten++; $neu = $true } }
    if ($neu) { [IO.File]::WriteAllText($datei, (ConvertTo-Json -InputObject $script:SpielSpieler -Depth 3 -Compress), (New-Object Text.UTF8Encoding $false)) }
}
function Get-SpielBekannte([string]$id) {
    if ($null -eq $script:SpielSpieler) { Update-SpielSpieler (Get-Date) }
    @($script:SpielSpieler.Values | Where-Object { $_.id -eq $id } | Sort-Object { $_.zuletzt } -Descending | ForEach-Object { [ordered]@{ name = $_.name; erst = $_.erst; zuletzt = $_.zuletzt; stunden = [math]::Round($_.minuten / 60, 1) } })
}
# Spielerzahl-Verlauf eines Spiel-Servers: [[Zeit, Spieler]] mit hoechstens ~400 Punkten (Maximum je Intervall)
function Get-SpielVerlauf([string]$id, [double]$stunden) {
    $ab = (Get-Date).AddHours(-$stunden); $pkt = New-Object System.Collections.Generic.List[object]
    for ($i = [math]::Ceiling($stunden / 24) + 1; $i -ge 0; $i--) {
        $f = Join-Path $Daten ("zaehlung_spiele\{0:yyyy-MM-dd}.csv" -f (Get-Date).AddDays(-$i)); if (-not (Test-Path -LiteralPath $f)) { continue }
        foreach ($z in [IO.File]::ReadAllLines($f)) { $t = $z.Split(';'); if ($t.Count -lt 3 -or $t[1] -ne $id) { continue }
            $zeit = [datetime]::MinValue; if (-not [datetime]::TryParseExact($t[0], "yyyy-MM-dd HH:mm", $null, "None", [ref]$zeit) -or $zeit -lt $ab) { continue }
            $pkt.Add(@($zeit, [int]$t[2])) } }
    $schritt = [math]::Max(1, [math]::Ceiling($pkt.Count / 400))
    for ($i = 0; $i -lt $pkt.Count; $i += $schritt) { $m = 0; for ($j = $i; $j -lt [math]::Min($pkt.Count, $i + $schritt); $j++) { if ($pkt[$j][1] -gt $m) { $m = $pkt[$j][1] } }
        , @($pkt[$i][0].ToString("s"), $m) }
}
# ---------- Server-Pflege: Wartungsmodus und RAM-Neustart je Server (Schluessel "ark:Name" oder Spiel-ID, in config.json -> Pflege) ----------
function Get-Pflege($key) { if ($K.Pflege -and $K.Pflege.PSObject.Properties[[string]$key]) { return $K.Pflege.([string]$key) }; $null }
function Test-Wartung($key) { $p = Get-Pflege $key; [bool]($p -and $p.wartung) }
function Set-Pflege($key, $werte) {
    if (-not $K.PSObject.Properties["Pflege"] -or -not $K.Pflege) { Set-Wert $K "Pflege" ([pscustomobject]@{}) }
    $p = Get-Pflege $key; if (-not $p) { $p = [pscustomobject]@{ ramGB = 0; wartung = $false; wartungText = ""; wartungSeit = $null; wartungVon = "" }; $K.Pflege | Add-Member -NotePropertyName ([string]$key) -NotePropertyValue $p }
    foreach ($n in $werte.Keys) { Set-Wert $p $n $werte[$n] }
    Save-Konfig
}
# Alle Server mit ihren Pflege-Werten (fuer die Seite "Wartung & RAM")
function Get-PflegeListe {
    $liste = @()
    if (Test-Modul "ark") { foreach ($n in @($Verwaltet.Keys | Sort-Object)) { $st = $Status[$n]; $p = Get-Pflege "ark:$n"
        $liste += [ordered]@{ key = "ark:$n"; name = $n; spiel = "ark"; online = [bool]($st -and $st.online); ramGB = $(if ($st) { $st.ramGB } else { $null }); spieler = $(if ($st) { [int]$st.anzahl } else { 0 })
            soll = [string]$Verwaltet[$n].soll; ramGrenze = $(if ($p) { [double]$p.ramGB } else { 0 }); wartung = [bool]($p -and $p.wartung); wartungText = $(if ($p) { [string]$p.wartungText } else { "" }); wartungSeit = $(if ($p) { $p.wartungSeit } else { $null }); wartungVon = $(if ($p) { [string]$p.wartungVon } else { "" })
            letzterRamNeustart = $(if ($RamNeustartStand["ark:$n"]) { $RamNeustartStand["ark:$n"].ToString("s") } else { $null }) } } }
    foreach ($s in @($SpielServer)) { if (-not (Test-Modul $s.spiel)) { continue }; $l = Get-SpielLauf $s.id; $p = Get-Pflege $s.id
        $liste += [ordered]@{ key = [string]$s.id; name = $s.name; spiel = $s.spiel; online = [bool]$l.online; ramGB = $l.ramGB; spieler = @($l.spieler | Where-Object { $_ }).Count
            soll = [string]$s.soll; ramGrenze = $(if ($p) { [double]$p.ramGB } else { 0 }); wartung = [bool]($p -and $p.wartung); wartungText = $(if ($p) { [string]$p.wartungText } else { "" }); wartungSeit = $(if ($p) { $p.wartungSeit } else { $null }); wartungVon = $(if ($p) { [string]$p.wartungVon } else { "" })
            letzterRamNeustart = $(if ($RamNeustartStand[[string]$s.id]) { $RamNeustartStand[[string]$s.id].ToString("s") } else { $null }) } }
    $liste
}
function Send-ServerNachricht($key, $text) {
    if ($key -like "ark:*") { $i = Get-ServerInfo $key.Substring(4); if ($i) { try { [void](Invoke-Rcon -Port $i.RconPort -Password $i.RconPw -Command "ServerChat $text") } catch {} }; return }
    $s = @($SpielServer | Where-Object { [string]$_.id -eq $key })[0]; if ($s) { Send-SpielNachricht $s $text }
}
# RAM-Neustart: ueber der Grenze und niemand online -> sofort neu starten. Mit Spielern nur nachts (RamNeustartFenster, Standard 04-06 Uhr) mit 15 min Vorwarnung.
# Hoechstens alle 6 Stunden je Server, nie im Wartungsmodus oder waehrend der Server startet, stoppt oder aktualisiert.
$RamNeustartStand = @{}
function Invoke-RamNeustarts {
    if (-not $K.Pflege) { return }
    $jetzt = Get-Date; $fenster = [string](Get-KonfigWert "RamNeustartFenster" "04-06"); $von = 4; $bis = 6
    if ($fenster -match '^(\d{1,2})-(\d{1,2})$') { $von = [int]$Matches[1]; $bis = [int]$Matches[2] }
    $nachts = if ($von -le $bis) { $jetzt.Hour -ge $von -and $jetzt.Hour -lt $bis } else { $jetzt.Hour -ge $von -or $jetzt.Hour -lt $bis }
    foreach ($e in @($K.Pflege.PSObject.Properties)) { $key = $e.Name; $c = $e.Value
        $grenze = [double]$c.ramGB; if ($grenze -le 0 -or $c.wartung) { continue }
        if ($RamNeustartStand[$key] -and ($jetzt - $RamNeustartStand[$key]).TotalHours -lt 6) { continue }
        if ($key -like "ark:*") { $n = $key.Substring(4); $v = $Verwaltet[$n]; $st = $Status[$n]
            if (-not $v -or $v.phase -or $v.soll -ne "an" -or -not $st -or -not $st.online -or $null -eq $st.ramGB -or [double]$st.ramGB -lt $grenze) { continue }
            if ($script:UpdateLauf -and $script:UpdateLauf.name -eq $n) { continue }
            $spieler = [int]$st.anzahl; if ($spieler -gt 0 -and -not $nachts) { continue }
            $RamNeustartStand[$key] = $jetzt; $min = if ($spieler -gt 0) { 15 } else { 0 }
            Write-Log "RAM-Neustart: $n nutzt $($st.ramGB) GB (Grenze $grenze GB), Neustart in $min min"
            try { [void](Request-EigenerStopp $n $min "RAM-Neustart"); $v.danachStart = $true } catch { Write-Log "RAM-Neustart $n fehlgeschlagen: $($_.Exception.Message)" }
            continue }
        $s = @($SpielServer | Where-Object { [string]$_.id -eq $key })[0]; if (-not $s -or -not (Test-Modul $s.spiel)) { continue }
        $l = Get-SpielLauf $s.id
        if ($l.phase -or $s.soll -ne "an" -or -not $l.online -or $null -eq $l.ramGB -or [double]$l.ramGB -lt $grenze -or $l.updateProz) { continue }
        $spieler = @($l.spieler | Where-Object { $_ }).Count; if ($spieler -gt 0 -and -not $nachts) { continue }
        $RamNeustartStand[$key] = $jetzt; $min = if ($spieler -gt 0) { 15 } else { 0 }
        Write-Log "RAM-Neustart: $($s.name) nutzt $($l.ramGB) GB (Grenze $grenze GB), Neustart in $min min"
        try { [void](Request-SpielStopp $s $min "RAM-Neustart" -danachStart) } catch { Write-Log "RAM-Neustart $($s.name) fehlgeschlagen: $($_.Exception.Message)" }
    }
}
function Invoke-PflegeApi($ctx, $ich, $darf) {
    if (-not $darf.admin) { Send-Text $ctx 403 "Nur für Admins"; return }
    if ($ctx.Request.HttpMethod -eq "GET") { Send-Json $ctx @{ server = @(Get-PflegeListe); fenster = [string](Get-KonfigWert "RamNeustartFenster" "04-06") }; return }
    $b = Read-Body $ctx
    if ($null -ne $b.fenster) { $f = ([string]$b.fenster).Trim(); if ($f -notmatch '^(\d{1,2})-(\d{1,2})$' -or [int]$Matches[1] -gt 23 -or [int]$Matches[2] -gt 24) { Send-Text $ctx 400 "Zeitfenster bitte als Stunden von-bis, z. B. 04-06"; return }
        Set-Wert $K "RamNeustartFenster" $f; Save-Konfig; Write-Log "RAM-Neustart-Zeitfenster $f (von $ich)"; Send-Json $ctx @{ meldung = "Zeitfenster gespeichert" }; return }
    $key = [string]$b.key; $eintrag = @(Get-PflegeListe | Where-Object { $_.key -eq $key })[0]
    if (-not $eintrag) { Send-Text $ctx 404 "Server nicht gefunden"; return }
    if ($null -ne $b.ramGB) { $g = [math]::Round([double]$b.ramGB, 1); if ($g -lt 0 -or $g -gt 1024) { Send-Text $ctx 400 "RAM-Grenze: 0 (aus) bis 1024 GB"; return }
        Set-Pflege $key @{ ramGB = $g }; Write-Log "RAM-Neustart $($eintrag.name): $(if ($g -gt 0) { "ab $g GB" } else { 'aus' }) (von $ich)"
        Send-Json $ctx @{ meldung = $(if ($g -gt 0) { "$($eintrag.name) wird ab $g GB RAM neu gestartet" } else { "RAM-Neustart für $($eintrag.name) ist aus" }) }; return }
    if ($null -ne $b.wartung) { $an = [bool]$b.wartung
        $text = ([string]$b.text).Trim() -replace '[\r\n]+', ' '; if ($text.Length -gt 200) { $text = $text.Substring(0, 200) }
        if ($an) { if (-not $text) { $text = "Wartungsarbeiten: Der Server wird gleich gewartet. Danke für eure Geduld!" }
            Set-Pflege $key @{ wartung = $true; wartungText = $text; wartungSeit = (Get-Date).ToString("s"); wartungVon = $ich }
            if ($eintrag.online) { Send-ServerNachricht $key $text }
            Write-Log "Wartung an: $($eintrag.name) (von $ich)"; $script:StatusCache = $null
            Send-Json $ctx @{ meldung = "$($eintrag.name) ist im Wartungsmodus. Absturz-Neustart, Hänger-Erkennung und RAM-Neustart pausieren." }; return }
        Set-Pflege $key @{ wartung = $false; wartungSeit = $null; wartungVon = "" }
        Write-Log "Wartung aus: $($eintrag.name) (von $ich)"; $script:StatusCache = $null
        Send-Json $ctx @{ meldung = "Wartungsmodus für $($eintrag.name) ist aus" }; return }
    Send-Text $ctx 400 "Nichts zu ändern"
}

# ---------- Wochenbericht (an/aus in config.json -> Wochenbericht): Spieler, Online-Zeit, Abstuerze, Haenger, Updates der letzten 7 Tage ----------
function Get-WochenberichtKonfig { $c = $K.Wochenbericht; if (-not $c) { return [pscustomobject]@{ an = $false; tag = 1; zeit = "09:00"; discord = $true } }; $c }
function Get-Wochenbericht([datetime]$bis) {
    $von = $bis.AddDays(-7); $srv = [ordered]@{}; $proMinute = @{}
    $namen = @{}; foreach ($s in @($SpielServer)) { $namen[[string]$s.id] = $s }
    $eintrag = { param($key, $name, $spiel) if (-not $srv.Contains($key)) { $srv[$key] = [ordered]@{ key = $key; name = $name; spiel = $spiel; spitze = 0; spitzeZeit = $null; spielerMinuten = 0.0; onlineMinuten = 0; messungen = 0; abstuerze = 0; haenger = 0; updates = 0; updateFehler = 0; ramNeustarts = 0 } }; $srv[$key] }
    for ($d = $von.Date; $d -le $bis.Date; $d = $d.AddDays(1)) {
        foreach ($ord in "zaehlung", "zaehlung_spiele") {
            $f = Join-Path $Daten ("{0}\{1:yyyy-MM-dd}.csv" -f $ord, $d); if (-not (Test-Path -LiteralPath $f)) { continue }
            foreach ($z in [IO.File]::ReadAllLines($f)) { $t = $z.Split(';'); if ($t.Count -lt 3) { continue }
                $zeit = [datetime]::MinValue; if (-not [datetime]::TryParseExact($t[0], "yyyy-MM-dd HH:mm", $null, "None", [ref]$zeit)) { continue }
                if ($zeit -lt $von -or $zeit -ge $bis) { continue }
                if ($ord -eq "zaehlung") { $e = & $eintrag "ark:$($t[1])" $t[1] "ark" }
                else { $s = $namen[$t[1]]; if (-not $s) { continue }; $e = & $eintrag ([string]$s.id) $s.name $s.spiel }
                $n = [int]$t[2]; $on = if ($t.Count -ge 4) { $t[3] -eq "1" } else { $n -gt 0 }
                $e.messungen++; if ($on) { $e.onlineMinuten++ }; $e.spielerMinuten += $n
                if ($n -gt $e.spitze) { $e.spitze = $n; $e.spitzeZeit = $zeit.ToString("s") }
                $proMinute[$t[0]] = [int]$proMinute[$t[0]] + $n } } }
    # Ereignisse aus dem Protokoll
    $ereignisse = @()
    foreach ($lf in @("$LogDatei.alt", $LogDatei)) { if (-not (Test-Path -LiteralPath $lf)) { continue }
        foreach ($z in [IO.File]::ReadAllLines($lf)) { if ($z.Length -lt 22 -or $z[0] -ne '[') { continue }
            $zeit = [datetime]::MinValue; if (-not [datetime]::TryParseExact($z.Substring(1, 19), "yyyy-MM-dd HH:mm:ss", $null, "None", [ref]$zeit)) { continue }
            if ($zeit -lt $von -or $zeit -ge $bis) { continue }; $txt = $z.Substring(22)
            $art = $null; $name = $null; $ark = $false
            if ($txt -match '^Absturz: (.+?) laeuft nicht') { $art = "abstuerze"; $name = $Matches[1]; $ark = $true }
            elseif ($txt -match '^Spiel-Absturz/Autostart: (.+?) laeuft nicht') { $art = "abstuerze"; $name = $Matches[1] }
            elseif ($txt -match '^Haenger: (\S+) antwortet') { $art = "haenger"; $name = $Matches[1]; $ark = $true }
            elseif ($txt -match '^Spiel-Haenger: (.+?) antwortet') { $art = "haenger"; $name = $Matches[1] }
            elseif ($txt -match '^Update: (\S+) fertig') { $art = "updates"; $name = $Matches[1]; $ark = $true }
            elseif ($txt -match '^Update: (\S+) FEHLGESCHLAGEN') { $art = "updateFehler"; $name = $Matches[1]; $ark = $true }
            elseif ($txt -match '^Spiel-Update: (.+?) fertig') { $art = "updates"; $name = $Matches[1] }
            elseif ($txt -match '^Spiel-Update: (.+?) FEHLGESCHLAGEN') { $art = "updateFehler"; $name = $Matches[1] }
            elseif ($txt -match '^RAM-Neustart: (.+?) nutzt') { $art = "ramNeustarts"; $name = $Matches[1] }
            if (-not $art) { continue }
            if ($ark) { $e = & $eintrag "ark:$name" $name "ark" }
            else {   # Spiel-Server (und RAM-Neustart) ueber den Namen finden
                $s = @($SpielServer | Where-Object { $_.name -eq $name })[0]
                if ($s) { $e = & $eintrag ([string]$s.id) $s.name $s.spiel } elseif ($Verwaltet[$name]) { $e = & $eintrag "ark:$name" $name "ark" } else { continue } }
            $e[$art] = [int]$e[$art] + 1
            if ($art -ne "updates") { $ereignisse += [ordered]@{ zeit = $zeit.ToString("s"); art = $art; server = $e.name; text = $txt } } } }
    # Gesamtwerte und Stunden des Tages (durchschnittliche Spieler aller Server)
    $summe = New-Object double[] 24; $anzahl = New-Object int[] 24; $spitze = 0; $spitzeZeit = $null
    foreach ($m in $proMinute.Keys) { $zeit = [datetime]::ParseExact($m, "yyyy-MM-dd HH:mm", $null); $summe[$zeit.Hour] += $proMinute[$m]; $anzahl[$zeit.Hour]++
        if ($proMinute[$m] -gt $spitze) { $spitze = $proMinute[$m]; $spitzeZeit = $zeit.ToString("s") } }
    $stunden = @(for ($h = 0; $h -lt 24; $h++) { if ($anzahl[$h]) { [math]::Round($summe[$h] / $anzahl[$h], 1) } else { 0 } })
    $beste = 0; for ($h = 1; $h -lt 24; $h++) { if ($stunden[$h] -gt $stunden[$beste]) { $beste = $h } }
    $liste = @($srv.Values | ForEach-Object { [ordered]@{ key = $_.key; name = $_.name; spiel = $_.spiel; spitze = $_.spitze; spitzeZeit = $_.spitzeZeit
        spielerStunden = [math]::Round($_.spielerMinuten / 60, 1); onlineStunden = [math]::Round($_.onlineMinuten / 60, 1)
        schnitt = $(if ($_.onlineMinuten) { [math]::Round($_.spielerMinuten / $_.onlineMinuten, 1) } else { 0 })
        abstuerze = $_.abstuerze; haenger = $_.haenger; updates = $_.updates; updateFehler = $_.updateFehler; ramNeustarts = $_.ramNeustarts } } | Sort-Object @{ Expression = { $_.spielerStunden }; Descending = $true }, @{ Expression = { $_.name } })
    # Spieler (ARK): wer war in der Woche da, wer ist neu
    $aktiv = 0; $neu = 0
    if (Test-Path -LiteralPath $SpielerDatei) { try { $sp = Get-Content -LiteralPath $SpielerDatei -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($p in @($sp.PSObject.Properties)) { $zu = [datetime]::MinValue; if ([datetime]::TryParse([string]$p.Value.Zuletzt, [ref]$zu) -and $zu -ge $von) { $aktiv++ }
            $er = [datetime]::MinValue; if ([datetime]::TryParse([string]$p.Value.Erst, [ref]$er) -and $er -ge $von -and $er -lt $bis) { $neu++ } } } catch {} }
    $sh = 0.0; $ab = 0; $ha = 0; $up = 0; foreach ($x in $liste) { $sh += $x.spielerStunden; $ab += $x.abstuerze; $ha += $x.haenger; $up += $x.updates }
    [ordered]@{ von = $von.ToString("s"); bis = $bis.ToString("s"); erstellt = (Get-Date).ToString("s")
        gesamt = [ordered]@{ spielerStunden = [math]::Round($sh, 1); spitze = $spitze; spitzeZeit = $spitzeZeit; besteStunde = $beste
            abstuerze = $ab; haenger = $ha; updates = $up; arkSpieler = $aktiv; arkNeu = $neu }
        stunden = $stunden; server = $liste; ereignisse = @($ereignisse | Select-Object -Last 50) }
}
function Format-WochenberichtText($b) {
    $g = $b.gesamt; $zeilen = @()
    $zeilen += "Spielerstunden: **$($g.spielerStunden)** · Höchststand: **$($g.spitze)** gleichzeitig$(if ($g.spitzeZeit) { ' (' + ([datetime]$g.spitzeZeit).ToString('ddd dd.MM. HH:mm', [Globalization.CultureInfo]'de-DE') + ')' })"
    $zeilen += "Meiste Spieler um $('{0:00}' -f $g.besteStunde) Uhr · ARK: $($g.arkSpieler) Spieler, davon $($g.arkNeu) neu"
    $zeilen += "Abstürze: $($g.abstuerze) · Hänger: $($g.haenger) · Updates: $($g.updates)"
    $zeilen += ""
    foreach ($s in @($b.server | Select-Object -First 15)) { $x = "**$($s.name)**: $($s.spielerStunden) Spielerstunden, max. $($s.spitze), online $($s.onlineStunden) h"
        if ($s.abstuerze) { $x += ", $($s.abstuerze) Abstürze" }; if ($s.haenger) { $x += ", $($s.haenger) Hänger" }; if ($s.updates) { $x += ", $($s.updates) Updates" }; $zeilen += $x }
    $zeilen -join "`n"
}
function Save-Wochenbericht($grund) {
    $bis = (Get-Date).Date.AddHours((Get-Date).Hour); $b = Get-Wochenbericht $bis
    $d = Join-Path $Daten "berichte"; if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
    $datei = Join-Path $d ("{0:yyyy-MM-dd}.json" -f $bis)
    [IO.File]::WriteAllText($datei, (ConvertTo-Json -InputObject $b -Depth 6 -Compress), (New-Object Text.UTF8Encoding $false))
    Get-ChildItem -LiteralPath $d -Filter "*.json" | Sort-Object Name -Descending | Select-Object -Skip 52 | Remove-Item -Force -ErrorAction SilentlyContinue
    Write-Log "Wochenbericht erstellt ($grund)"
    $c = Get-WochenberichtKonfig
    if ($c.discord -and (Test-Pro) -and (Get-Command Send-Discord -ErrorAction SilentlyContinue) -and (Get-DiscordKonfig).url) {
        try { Send-Discord ("Wochenbericht {0:dd.MM.} bis {1:dd.MM.yyyy}" -f ([datetime]$b.von), $bis.AddMinutes(-1)) (Format-WochenberichtText $b) 3447003; return "Bericht erstellt und an Discord gesendet" } catch { Write-Log "Wochenbericht Discord: $($_.Exception.Message)" } }
    "Bericht erstellt"
}
function Invoke-Wochenbericht {
    $c = Get-WochenberichtKonfig; if (-not $c.an) { return }
    $jetzt = Get-Date; if ([int]$jetzt.DayOfWeek -ne [int]$c.tag) { return }
    $zt = [datetime]::MinValue; if (-not [datetime]::TryParseExact("$($jetzt.ToString('yyyy-MM-dd')) $($c.zeit)", "yyyy-MM-dd HH:mm", $null, "None", [ref]$zt)) { return }
    if ($jetzt -lt $zt -or $jetzt -ge $zt.AddHours(2)) { return }
    $schl = $jetzt.ToString("yyyy-MM-dd"); if ([string]$c.letzter -eq $schl) { return }
    Set-Wert $c "letzter" $schl; if (-not $K.PSObject.Properties["Wochenbericht"]) { Set-Wert $K "Wochenbericht" $c }; Save-Konfig
    try { [void](Save-Wochenbericht "Zeitplan") } catch { Write-Log "Wochenbericht Fehler: $($_.Exception.Message)" }
}
function Invoke-WochenberichtApi($ctx, $ich, $darf) {
    if (-not $darf.admin) { Send-Text $ctx 403 "Nur für Admins"; return }
    $d = Join-Path $Daten "berichte"
    if ($ctx.Request.HttpMethod -eq "GET") {
        $c = Get-WochenberichtKonfig
        $alte = @(if (Test-Path -LiteralPath $d) { Get-ChildItem -LiteralPath $d -Filter "*.json" | Sort-Object Name -Descending | ForEach-Object { $_.BaseName } })
        $datum = [string]$ctx.Request.QueryString["datum"]
        $bericht = $null
        if ($c.an) { if ($datum -and $alte -contains $datum) { $bericht = Get-Content -LiteralPath (Join-Path $d "$datum.json") -Raw -Encoding UTF8 | ConvertFrom-Json } else { $bericht = Get-Wochenbericht (Get-Date) } }
        Send-Json $ctx @{ konfig = [ordered]@{ an = [bool]$c.an; tag = [int]$c.tag; zeit = [string]$c.zeit; discord = [bool]$c.discord }; bericht = $bericht; gespeichert = $alte; discordMoeglich = [bool]((Test-Pro) -and (Get-Command Get-DiscordKonfig -ErrorAction SilentlyContinue) -and (Get-DiscordKonfig).url) }; return }
    $b = Read-Body $ctx
    if ($b.aktion -eq "jetzt") { if (-not (Get-WochenberichtKonfig).an) { Send-Text $ctx 400 "Der Wochenbericht ist ausgeschaltet"; return }; Send-Json $ctx @{ meldung = (Save-Wochenbericht "von $ich") }; return }
    $alt = Get-WochenberichtKonfig; $zeit = ([string]$b.zeit).Trim(); if (-not $zeit) { $zeit = [string]$alt.zeit }
    if ($zeit -notmatch '^([01]\d|2[0-3]):[0-5]\d$') { Send-Text $ctx 400 "Uhrzeit bitte als HH:MM"; return }
    $tag = if ($null -ne $b.tag) { [int]$b.tag } else { [int]$alt.tag }; if ($tag -lt 0 -or $tag -gt 6) { Send-Text $ctx 400 "Wochentag ungültig"; return }
    $c = [pscustomobject][ordered]@{ an = $(if ($null -ne $b.an) { [bool]$b.an } else { [bool]$alt.an }); tag = $tag; zeit = $zeit; discord = $(if ($null -ne $b.discord) { [bool]$b.discord } else { [bool]$alt.discord }); letzter = [string]$alt.letzter }
    Set-Wert $K "Wochenbericht" $c; Save-Konfig; Write-Log "Wochenbericht $(if ($c.an) { 'an' } else { 'aus' }) (von $ich)"
    Send-Json $ctx @{ meldung = $(if ($c.an) { "Wochenbericht ist an" } else { "Wochenbericht ist aus" }) }
}
# regelmaessig aus der Hauptschleife (alle 10 s)
function Invoke-FunktionenAufsicht {
    try { Save-SpielZaehlung } catch { Write-Log "Spielerzaehlung Fehler: $($_.Exception.Message)" }
    try { Invoke-RamNeustarts } catch { Write-Log "RAM-Neustart Fehler: $($_.Exception.Message)" }
    try { Invoke-Wochenbericht } catch { Write-Log "Wochenbericht Fehler: $($_.Exception.Message)" }
    if (-not $script:ZaehlAufraeumen -or (Get-Date) -ge $script:ZaehlAufraeumen) { $script:ZaehlAufraeumen = (Get-Date).AddHours(12)
        $d = Join-Path $Daten "zaehlung_spiele"; $grenze = (Get-Date).AddDays(-[math]::Max(14, [int]$K.VerlaufTage))
        if (Test-Path -LiteralPath $d) { Get-ChildItem -LiteralPath $d -File | Where-Object { $_.LastWriteTime -lt $grenze } | Remove-Item -Force -ErrorAction SilentlyContinue } }
}

# ---------- Oeffentliche Schnittstelle: API-Schluessel und /api/v1 (fuer andere Apps, Skripte, Home Assistant, Discord-Bots ...) ----------
# Ein Schluessel gehoert zu einem Benutzer und hat genau dessen Rechte, optional nur lesend. Gespeichert wird nur der SHA-256-Hash.
# Anmeldung per Kopfzeile "Authorization: Bearer nwk_..." oder "X-Api-Key: nwk_...". Browser koennen diese Kopfzeilen fremden Seiten nicht unterschieben.
$ApiSchluesselDatei = Join-Path $Daten "apischluessel.json"
$ApiSchluessel = New-Object System.Collections.ArrayList
if (Test-Path -LiteralPath $ApiSchluesselDatei) { try { foreach ($e in @(Get-Content -LiteralPath $ApiSchluesselDatei -Raw -Encoding UTF8 | ConvertFrom-Json)) { if ($e -and $e.hash) { [void]$ApiSchluessel.Add($e) } } } catch { Write-Log "API-Schlüssel nicht lesbar: $($_.Exception.Message)" } }
function Save-ApiSchluessel { [IO.File]::WriteAllText($ApiSchluesselDatei, (ConvertTo-Json -InputObject @($ApiSchluessel) -Depth 4), (New-Object Text.UTF8Encoding $false)) }
function Get-ApiToken($ctx) {
    $a = [string]$ctx.Request.Headers["Authorization"]; if ($a -match '^\s*Bearer\s+(nwk_[A-Za-z0-9]{20,64})\s*$') { return $Matches[1] }
    $x = ([string]$ctx.Request.Headers["X-Api-Key"]).Trim(); if ($x -match '^nwk_[A-Za-z0-9]{20,64}$') { return $x }
    $null
}
function Get-ApiAngemeldet($ctx) {
    $script:ApiAktiv = $null
    $t = Get-ApiToken $ctx; if (-not $t) { return $null }
    $ip = Get-ClientIp $ctx; $sperre = "api:$ip"
    if (Test-Gesperrt $Fehlversuche $sperre 10) { return $null }
    $h = Get-Hash $t; $e = @($ApiSchluessel | Where-Object { $_.hash -eq $h })[0]
    if (-not $e) { Add-Fehlversuch $Fehlversuche $sperre; Write-Log "API: ungültiger Schlüssel von $ip"; return $null }
    $b = $Benutzer[[string]$e.benutzer]; if (-not $b -or -not $b.aktiv) { return $null }
    $jetzt = Get-Date
    if (-not $e.zuletzt -or ($jetzt - [datetime]$e.zuletzt).TotalMinutes -ge 5 -or [string]$e.zuletztIp -ne $ip) { Set-Wert $e "zuletzt" $jetzt.ToString("s"); Set-Wert $e "zuletztIp" $ip; Save-ApiSchluessel }
    $script:ApiAktiv = $e; [string]$e.benutzer
}
function Invoke-ApiSchluesselApi($ctx, $ich, $darf) {
    $sicht = { param($e) [ordered]@{ id = [string]$e.id; name = [string]$e.name; benutzer = [string]$e.benutzer; anfang = [string]$e.anfang; nurLesen = [bool]$e.nurLesen; erstellt = $e.erstellt; zuletzt = $e.zuletzt; zuletztIp = $e.zuletztIp } }
    if ($ctx.Request.HttpMethod -eq "GET") {
        $l = @($ApiSchluessel | Where-Object { $darf.admin -or [string]$_.benutzer -eq $ich } | ForEach-Object { & $sicht $_ })
        Send-Json $ctx @{ liste = $l; admin = [bool]$darf.admin }; return }
    $b = Read-Body $ctx
    switch ([string]$b.aktion) {
        "neu" {
            $name = ([string]$b.name).Trim(); if (-not $name -or $name.Length -gt 40) { Send-Text $ctx 400 "Bitte einen Namen mit höchstens 40 Zeichen angeben, z. B. Home Assistant"; return }
            if (@($ApiSchluessel | Where-Object { [string]$_.benutzer -eq $ich }).Count -ge 20) { Send-Text $ctx 400 "Höchstens 20 API-Schlüssel je Benutzer"; return }
            $zeichen = [char[]]"ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789"
            $tok = "nwk_" + -join ((New-Zufall 40) | ForEach-Object { $zeichen[$_ % $zeichen.Length] })
            $e = [pscustomobject]@{ id = -join ((New-Zufall 6) | ForEach-Object { $_.ToString("x2") }); name = $name; benutzer = $ich; hash = (Get-Hash $tok); anfang = $tok.Substring(0, 9); nurLesen = [bool]$b.nurLesen; erstellt = (Get-Date).ToString("s"); zuletzt = $null; zuletztIp = $null }
            [void]$ApiSchluessel.Add($e); Save-ApiSchluessel; Write-Log "API-Schlüssel '$name' angelegt (von $ich$(if ($e.nurLesen) { ', nur lesen' }))"
            Send-Json $ctx @{ schluessel = $tok; eintrag = (& $sicht $e); meldung = "API-Schlüssel angelegt" }; return }
        "loeschen" {
            $e = @($ApiSchluessel | Where-Object { [string]$_.id -eq [string]$b.id })[0]
            if (-not $e -or (-not $darf.admin -and [string]$e.benutzer -ne $ich)) { Send-Text $ctx 404 "Schlüssel nicht gefunden"; return }
            $ApiSchluessel.Remove($e); Save-ApiSchluessel; Write-Log "API-Schlüssel '$($e.name)' von $($e.benutzer) gelöscht (von $ich)"
            Send-Json $ctx @{ meldung = "API-Schlüssel gelöscht" }; return }
    }
    Send-Text $ctx 400 "Unbekannte Aktion"
}
# Benutzer weg oder umbenannt -> seine Schluessel mitnehmen (aus der Benutzerverwaltung aufrufbar)
function Remove-ApiSchluesselVon($name) { $alt = @($ApiSchluessel | Where-Object { [string]$_.benutzer -eq $name }); foreach ($e in $alt) { $ApiSchluessel.Remove($e) }; if ($alt.Count) { Save-ApiSchluessel } }

# /api/v1: einheitliche Sicht auf alle Server aller Spiele, englische Feldnamen, Fehler als JSON {"error": "..."}
function Send-ApiFehler($ctx, $code, $text) { Send-Antwort $ctx $code "application/json; charset=utf-8" (ConvertTo-Json -InputObject @{ error = [string]$text } -Compress) }
function Get-ApiServer($darf, [switch]$details) {
    $l = @()
    if ((Test-Modul "ark") -and $darf.ark) { foreach ($s in @(Get-ServerDefinitionen)) { $st = $Status[$s.Name]; $v = $Verwaltet[$s.Name]
        $e = [ordered]@{ id = "ark:$($s.Name)"; game = "ark"; name = $s.Name; online = [bool]($st -and $st.online); players = $(if ($st) { [int]$st.anzahl } else { 0 }); maxPlayers = $s.Max
            state = $(if ($v -and $v.phase) { [string]$v.phase } elseif ($st -and $st.online) { "online" } else { "offline" }); wanted = $(if ($v) { $(if ($v.soll -eq "an") { "on" } else { "off" }) } else { $null }); managed = [bool]$v
            maintenance = (Test-Wartung "ark:$($s.Name)"); ramGB = $(if ($st) { $st.ramGB } else { $null }); cpu = $(if ($st) { $st.cpu } else { $null }); onlineSince = $(if ($st) { $st.seit } else { $null }); map = $s.Map; version = $(if ($st) { $st.version } else { $null }); port = $s.Port }
        if ($details) { $e.playerList = @($(if ($st) { @($st.spieler | ForEach-Object { $p = [ordered]@{ name = $_.name; since = $_.seit }; if ($darf.spieler) { $p.id = $_.id }; $p }) })) }
        $l += $e } }
    foreach ($s in @($SpielServer)) { if (-not (Test-Modul $s.spiel) -or -not $darf[$s.spiel]) { continue }; $lf = Get-SpielLauf $s.id
        $e = [ordered]@{ id = [string]$s.id; game = $s.spiel; name = $s.name; online = [bool]$lf.online; players = @($lf.spieler | Where-Object { $_ }).Count; maxPlayers = $lf.max
            state = $(if ($lf.phase) { [string]$lf.phase } elseif ($lf.online) { "online" } else { "offline" }); wanted = $(if ($s.soll -eq "an") { "on" } else { "off" }); managed = $true
            maintenance = (Test-Wartung $s.id); ramGB = $lf.ramGB; cpu = $null; onlineSince = $(if ($lf.seit) { $lf.seit.ToString("s") } else { $null }); map = $lf.karte; version = $lf.version; port = $s.port }
        if ($details) { $e.playerList = @(@($lf.spieler | Where-Object { $_ }) | ForEach-Object { [ordered]@{ name = [string]$_ } }) }
        $l += $e }
    $l
}
function Invoke-ApiV1($ctx, $pfad, $ich, $darf) {
    $q = $ctx.Request.QueryString; $post = $ctx.Request.HttpMethod -eq "POST"
    $teile = @($pfad.Substring(7).Trim('/') -split '/' | Where-Object { $_ } | ForEach-Object { [Uri]::UnescapeDataString($_) })
    if ($teile.Count -eq 0) {
        Send-Json $ctx ([ordered]@{ product = "Nightwish Servermanager"; version = (Get-ManagerVersion); api = 1; user = $ich; readOnly = [bool]($script:ApiAktiv -and $script:ApiAktiv.nurLesen)
            endpoints = @("GET /api/v1", "GET /api/v1/system", "GET /api/v1/servers", "GET /api/v1/servers/{id}", "GET /api/v1/servers/{id}/history?hours=24", "POST /api/v1/servers/{id}/start", "POST /api/v1/servers/{id}/stop {minutes}", "POST /api/v1/servers/{id}/restart {minutes}", "POST /api/v1/servers/{id}/save", "POST /api/v1/servers/{id}/backup", "POST /api/v1/servers/{id}/update {minutes}", "POST /api/v1/servers/{id}/message {text}", "POST /api/v1/servers/{id}/command {command}")
            docs = "https://github.com/lucal2211/Nightwish-Servermanager/blob/main/API.md" }); return }
    if ($teile[0] -eq "system" -and $teile.Count -eq 1) { if (-not $System) { Update-System }; $x = [ordered]@{}; foreach ($k0 in $System.Keys) { if ($k0 -ne "verlauf") { $x[$k0] = $System[$k0] } }; Send-Json $ctx $x; return }
    if ($teile[0] -ne "servers") { Send-ApiFehler $ctx 404 "Unknown endpoint. See GET /api/v1"; return }
    if ($teile.Count -eq 1) { Send-Json $ctx @{ servers = @(Get-ApiServer $darf) }; return }
    $id = $teile[1]; $srv = @(Get-ApiServer $darf -details | Where-Object { $_.id -eq $id })[0]
    if (-not $srv) { Send-ApiFehler $ctx 404 "Server not found or no permission: $id"; return }
    Set-DarfSpiel $darf $srv.game
    if ($teile.Count -eq 2) { if ($post) { Send-ApiFehler $ctx 405 "Use GET"; return }; Send-Json $ctx $srv; return }
    $aktion = $teile[2].ToLower(); $ark = $srv.game -eq "ark"; $n = if ($ark) { $id.Substring(4) } else { $null }; $s = if ($ark) { $null } else { Get-SpielServer $id }
    if ($aktion -eq "history") {
        $h = 24; if ($q["hours"]) { $h = [math]::Min(24 * 90, [math]::Max(1, [double]$q["hours"])) }
        $pkt = if ($ark) { $v0 = Get-Verlauf $h; @($v0[$n]) } else { @((Get-SpielVerlauf $id $h).punkte) }
        Send-Json $ctx ([ordered]@{ id = $id; hours = $h; points = @($pkt | Where-Object { $_ } | ForEach-Object { [ordered]@{ time = $_[0]; players = $_[1] } }) }); return }
    if (-not $post) { Send-ApiFehler $ctx 405 "Use POST for $aktion"; return }
    $b = Read-Body $ctx; $min = if ($b -and $null -ne $b.minutes) { [math]::Max(0, [math]::Min(30, [int]$b.minutes)) } else { 5 }
    $wer = "API von $ich"
    try {
        $txt = switch ($aktion) {
            { $_ -in "start", "stop", "restart", "save", "backup", "update" } { if (-not $darf.steuern) { Send-ApiFehler $ctx 403 "No permission to control $($srv.game) servers"; return }
                if ($ark -and -not $Verwaltet.ContainsKey($n)) { Send-ApiFehler $ctx 409 "This ARK server is not managed by the Servermanager"; return }
                Write-Log "API-Steuerung: $aktion $($srv.name) (von $ich)" }
            "start" { if ($ark) { Start-EigenerServer $n $wer } else { Start-Spiel $s $wer } }
            "stop" { if ($ark) { Request-EigenerStopp $n $min $wer } else { Request-SpielStopp $s $min $wer } }
            "restart" { if ($ark) { $t0 = Request-EigenerStopp $n $min "Neustart $wer"; if ($t0 -eq "war schon aus") { Start-EigenerServer $n "Neustart $wer" } else { $Verwaltet[$n].danachStart = $true; "Neustart: $t0" } }
                else { if (Get-SpielProzess $s) { Request-SpielStopp $s $min "Neustart $wer" -danachStart } else { Start-Spiel $s $wer } } }
            "save" { if ($ark) { $i = Get-ServerInfo $n; [void](Invoke-Rcon -Port $i.RconPort -Password $i.RconPw -Command "SaveWorld" -TimeoutMs 30000) }
                elseif (Test-SdSpiel $s.spiel) { Save-SdWelt $s } elseif ($s.spiel -eq "subnautica") { Send-NxBefehl $s "save" } elseif ($s.spiel -eq "7d2d") { [void](Invoke-7dTelnet $s "saveworld" 4000) } elseif ($s.spiel -eq "palworld") { [void](Invoke-PalRest $s "save" $null "POST") } else { [void](Invoke-SpielRcon $s "save-all" 30000) }
                "Welt gespeichert" }
            "backup" { if ($ark) { Request-Backup "welt" $n $wer } else { Request-SpielBackup $s $wer } }
            "update" { if ($ark) { Request-EigenesUpdate $n $min $wer } else { Start-SpielUpdate $s $wer } }
            "message" { if (-not $darf.nachricht) { Send-ApiFehler $ctx 403 "No permission to send messages"; return }
                $t1 = ([string]$b.text).Trim() -replace '[\r\n]+', ' '; if (-not $t1 -or $t1.Length -gt 300) { Send-ApiFehler $ctx 400 "text is missing or longer than 300 characters"; return }
                if (-not $srv.online) { Send-ApiFehler $ctx 409 "Server is offline"; return }
                Send-ServerNachricht $id $t1; Write-Log "API-Nachricht an $($srv.name) von ${ich}: $t1"; "Nachricht gesendet" }
            "command" { if (-not ($darf.servermanager -and $darf.steuern)) { Send-ApiFehler $ctx 403 "No permission for console commands"; return }
                $c = ([string]$b.command).Trim().TrimStart('/'); if (-not $c -or $c.Length -gt 500 -or $c -match '[\r\n]') { Send-ApiFehler $ctx 400 "command is missing or invalid"; return }
                Write-Log "API-Befehl $($srv.name) von ${ich}: $c"
                $a = if ($ark) { $i = Get-ServerInfo $n; [string](Invoke-Rcon -Port $i.RconPort -Password $i.RconPw -Command $c -TimeoutMs 15000) } else { [string](Invoke-SpielKonsolenBefehl $s $c) }
                Send-Json $ctx ([ordered]@{ ok = $true; response = (($a -replace '§.', '').Trim()) }); return }
            default { Send-ApiFehler $ctx 404 "Unknown action '$aktion'. See GET /api/v1"; return }
        }
        Send-Json $ctx ([ordered]@{ ok = $true; message = [string](@($txt) -join " ") })
    } catch { Send-ApiFehler $ctx 400 $_.Exception.Message }
}

# ---------- Routen dieser Datei (nach der Anmeldung). $true = beantwortet ----------
function Invoke-FunktionenApi($ctx, $pfad, $ich, $darf) {
    if ($pfad -eq "/api/v1" -or $pfad -like "/api/v1/*") { try { Invoke-ApiV1 $ctx $pfad $ich $darf } catch { Send-ApiFehler $ctx 500 $_.Exception.Message }; return $true }
    switch ($pfad) {
        "/api/apischluessel" { Invoke-ApiSchluesselApi $ctx $ich $darf; return $true }
        "/api/aktionen" { if (-not $darf.admin) { Send-Text $ctx 403 "Nur für Admins"; return $true }
            $n = [math]::Max(10, [math]::Min(2000, [int]$ctx.Request.QueryString["n"])); if (-not [int]$ctx.Request.QueryString["n"]) { $n = 300 }
            Send-Json $ctx @{ liste = @(Get-Aktionen $n ([string]$ctx.Request.QueryString["filter"])) }; return $true }
        "/api/2fa" { Invoke-ZweiFaktorApi $ctx $ich; return $true }
        "/api/ports" { try { Invoke-PortApi $ctx $ich $darf } catch { Send-Text $ctx 400 $_.Exception.Message }; return $true }
        "/api/statusseite" { Invoke-StatusSeitenApi $ctx $ich $darf; return $true }
        "/api/pflege" { Invoke-PflegeApi $ctx $ich $darf; return $true }
        "/api/wochenbericht" { Invoke-WochenberichtApi $ctx $ich $darf; return $true }
    }
    $false
}
