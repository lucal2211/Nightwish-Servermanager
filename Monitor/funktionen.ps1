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
        $liste += [ordered]@{ id = "ark:$n"; spiel = "ARK: Survival Ascended"; name = $n; online = [bool]$x.online; spieler = [int]$x.anzahl; max = $x.max; karte = $x.map; version = $x.version; namen = $(if ($c.namen) { @($x.spieler | ForEach-Object { $_.name }) } else { @() }) } } }
    foreach ($s in @($SpielServer)) { if (-not (Test-Modul $s.spiel) -or $aus -contains $s.id) { continue }; $l = Get-SpielLauf $s.id
        $sn = if (Test-SdSpiel $s.spiel) { $SpielDefs[$s.spiel].name } else { @{ minecraft = "Minecraft"; palworld = "Palworld"; fs25 = "Farming Simulator 25"; "7d2d" = "7 Days to Die"; subnautica = "Subnautica (Nitrox)" }[$s.spiel] }
        $liste += [ordered]@{ id = [string]$s.id; spiel = $sn; name = $s.name; online = [bool]$l.online; spieler = @($l.spieler).Count; max = $l.max; karte = $l.karte; version = $l.version; namen = $(if ($c.namen) { @($l.spieler | Where-Object { $_ -notmatch '^Spieler \d+$' }) } else { @() }) } }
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

# ---------- Routen dieser Datei (nach der Anmeldung). $true = beantwortet ----------
function Invoke-FunktionenApi($ctx, $pfad, $ich, $darf) {
    switch ($pfad) {
        "/api/aktionen" { if (-not $darf.admin) { Send-Text $ctx 403 "Nur für Admins"; return $true }
            $n = [math]::Max(10, [math]::Min(2000, [int]$ctx.Request.QueryString["n"])); if (-not [int]$ctx.Request.QueryString["n"]) { $n = 300 }
            Send-Json $ctx @{ liste = @(Get-Aktionen $n ([string]$ctx.Request.QueryString["filter"])) }; return $true }
        "/api/2fa" { Invoke-ZweiFaktorApi $ctx $ich; return $true }
        "/api/ports" { try { Invoke-PortApi $ctx $ich $darf } catch { Send-Text $ctx 400 $_.Exception.Message }; return $true }
        "/api/statusseite" { Invoke-StatusSeitenApi $ctx $ich $darf; return $true }
    }
    $false
}
