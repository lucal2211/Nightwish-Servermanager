# Nightwish Servermanager - weitere Steam-Spiele:
# Valheim, Enshrouded, Satisfactory, Project Zomboid, V Rising, Conan Exiles, Rust (mit Wipe-Planer)
# Wird nach spiele.ps1 und werkzeuge.ps1 per Dot-Source geladen. Die Funktionen in spiele.ps1/werkzeuge.ps1
# fragen am Anfang "Test-SdSpiel" und geben dann an die Funktionen hier ab (Get-SdBefehl, Test-SdAntwort, ...).
#
# Abfrage je Spiel: RCON (Rust, Project Zomboid, Conan), Steam-Abfrage A2S (Valheim, Enshrouded, V Rising),
# HTTPS-API (Satisfactory). Sauberes Beenden ohne RCON ueber Strg+C an die Konsole des Servers.

$SpielDefs = [ordered]@{
    valheim      = @{ name = "Valheim"; kurz = "vh"; app = 896660; port = 2456; schritt = 10; startMin = 15; gb = 1 }
    enshrouded   = @{ name = "Enshrouded"; kurz = "en"; app = 2278520; port = 15636; schritt = 10; startMin = 15; gb = 3 }
    satisfactory = @{ name = "Satisfactory"; kurz = "sf"; app = 1690800; port = 7777; schritt = 10; startMin = 20; gb = 8 }
    pz           = @{ name = "Project Zomboid"; kurz = "pz"; app = 380870; port = 16261; schritt = 10; startMin = 20; gb = 3 }
    vrising      = @{ name = "V Rising"; kurz = "vr"; app = 1829350; port = 9876; schritt = 10; startMin = 15; gb = 2 }
    conan        = @{ name = "Conan Exiles"; kurz = "ce"; app = 443030; port = 7777; schritt = 10; startMin = 20; gb = 5; workshop = 440900 }
    rust         = @{ name = "Rust"; kurz = "ru"; app = 258550; port = 28015; schritt = 10; startMin = 40; gb = 9 }
}
foreach ($k0 in $SpielDefs.Keys) { $SpielAppIds[$k0] = $SpielDefs[$k0].app }
function Test-SdSpiel($spiel) { [bool]($spiel -and $SpielDefs.Contains([string]$spiel)) }
$SdUtf8 = New-Object Text.UTF8Encoding $false
$SysLocal = Join-Path $env:windir "System32\config\systemprofile\AppData\Local"

# ---------- Strg+C an die Konsole eines Servers (eigener Hilfsprozess, damit der Manager nicht mitgetroffen wird) ----------
$StrgCCode = @'
using System; using System.Runtime.InteropServices;
public static class NwStrgC {
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool AttachConsole(uint p);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool FreeConsole();
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool SetConsoleCtrlHandler(IntPtr h, bool add);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool GenerateConsoleCtrlEvent(uint e, uint g);
  public static int Senden(uint pid, uint ereignis) {
    FreeConsole();
    if (!AttachConsole(pid)) return 1000 + Marshal.GetLastWin32Error();
    SetConsoleCtrlHandler(IntPtr.Zero, true);
    bool ok = GenerateConsoleCtrlEvent(ereignis, 0);
    System.Threading.Thread.Sleep(300);
    FreeConsole();
    return ok ? 0 : 2000 + Marshal.GetLastWin32Error();
  }
}
'@
function Send-StrgC([int]$prozessId, [switch]$pause) {
    $ids = @($prozessId); $el = (Get-CimInstance Win32_Process -Filter "ProcessId=$prozessId" -ErrorAction SilentlyContinue).ParentProcessId; if ($el) { $ids += [int]$el }
    foreach ($id in $ids) {
        $skript = "Add-Type -TypeDefinition @'`n$StrgCCode`n'@; exit [NwStrgC]::Senden($id, $(if ($pause) { 1 } else { 0 }))"
        $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($skript))
        $p = Start-Process powershell.exe -ArgumentList "-NoProfile -NonInteractive -EncodedCommand $enc" -WindowStyle Hidden -PassThru -Wait
        if ($p.ExitCode -eq 0) { return $true }
    }
    $false
}

# ---------- Steam-Abfrage (A2S_INFO / A2S_PLAYER ueber UDP) ----------
function Get-A2sAntwort([int]$port, [byte[]]$anfrage, [int]$ms = 1500) {
    $udp = New-Object Net.Sockets.UdpClient; $udp.Client.ReceiveTimeout = $ms
    try {
        $udp.Connect("127.0.0.1", $port); [void]$udp.Send($anfrage, $anfrage.Length); $ep = New-Object Net.IPEndPoint([Net.IPAddress]::Any, 0)
        for ($i = 0; $i -lt 3; $i++) {
            $r = $udp.Receive([ref]$ep)
            if ($r.Length -ge 9 -and $r[4] -eq 0x41) {   # Challenge: Anfrage mit Challenge wiederholen
                $ch = $r[5..8]
                $neu = if ($anfrage[4] -eq 0x55) { [byte[]](@(0xFF, 0xFF, 0xFF, 0xFF, 0x55) + $ch) } else { [byte[]]($anfrage[0..24] + $ch) }
                [void]$udp.Send($neu, $neu.Length); continue
            }
            return $r
        }
    } finally { $udp.Close() }
    $null
}
function Read-A2sText([byte[]]$b, [ref]$i) { $s = $i.Value; while ($i.Value -lt $b.Length -and $b[$i.Value] -ne 0) { $i.Value++ }; $t = [Text.Encoding]::UTF8.GetString($b, $s, $i.Value - $s); $i.Value++; $t }
function Get-A2sInfo([int]$port) {
    $q = [byte[]](@(0xFF, 0xFF, 0xFF, 0xFF, 0x54) + [Text.Encoding]::ASCII.GetBytes("Source Engine Query") + @(0))
    $r = Get-A2sAntwort $port $q; if (-not $r -or $r.Length -lt 6 -or $r[4] -ne 0x49) { throw "keine Antwort auf Port $port" }
    $i = 6; $name = Read-A2sText $r ([ref]$i); $karte = Read-A2sText $r ([ref]$i); [void](Read-A2sText $r ([ref]$i)); [void](Read-A2sText $r ([ref]$i)); $i += 2
    $spieler = [int]$r[$i]; $max = [int]$r[$i + 1]; $i += 7; $ver = if ($i -lt $r.Length) { Read-A2sText $r ([ref]$i) } else { "" }
    @{ name = $name; karte = $karte; spieler = $spieler; max = $max; version = $ver }
}
function Get-A2sSpieler([int]$port) {
    $r = Get-A2sAntwort $port ([byte[]](0xFF, 0xFF, 0xFF, 0xFF, 0x55, 0xFF, 0xFF, 0xFF, 0xFF)); if (-not $r -or $r.Length -lt 6 -or $r[4] -ne 0x44) { return @() }
    $n = [int]$r[5]; $i = 6; $l = @()
    for ($k = 0; $k -lt $n -and $i -lt $r.Length; $k++) { $i++; $name = Read-A2sText $r ([ref]$i); $i += 8; if ($name) { $l += $name } }
    $l
}

# ---------- Satisfactory: HTTPS-API (selbst signiertes Zertifikat, nur fuer 127.0.0.1 akzeptiert) ----------
if (-not ("NwTls" -as [type])) {
    Add-Type -TypeDefinition @'
using System; using System.Net; using System.Net.Security; using System.Security.Cryptography.X509Certificates;
public static class NwTls {
  public static bool Pruefen(object sender, X509Certificate c, X509Chain ch, SslPolicyErrors e) {
    if (e == SslPolicyErrors.None) return true;
    HttpWebRequest r = sender as HttpWebRequest;
    return r != null && (r.RequestUri.Host == "127.0.0.1" || r.RequestUri.Host == "localhost");
  }
  public static void Einschalten() { ServicePointManager.ServerCertificateValidationCallback = Pruefen; }
}
'@
}
[NwTls]::Einschalten()
function Invoke-SfApi($s, $funktion, $daten = @{}, [switch]$ohneAuth, [switch]$nochmal) {
    $l = Get-SpielLauf $s.id; $h = @{}
    if (-not $ohneAuth) { if (-not $l.sfToken) { Connect-SfApi $s }; $h["Authorization"] = "Bearer $($l.sfToken)" }
    $body = ConvertTo-Json -InputObject @{ function = $funktion; data = $daten } -Depth 8 -Compress
    try { $r = Invoke-RestMethod -Uri "https://127.0.0.1:$($s.port)/api/v1" -Method Post -Headers $h -ContentType "application/json" -Body $body -TimeoutSec 10 }
    catch {
        $code = 0; try { $code = [int]$_.Exception.Response.StatusCode } catch {}
        if (-not $ohneAuth -and -not $nochmal -and $code -in 401, 403) { $l.sfToken = $null; return (Invoke-SfApi $s $funktion $daten -nochmal) }
        $text = if ($_.ErrorDetails -and $_.ErrorDetails.Message) { try { ($_.ErrorDetails.Message | ConvertFrom-Json).errorMessage } catch { $_.ErrorDetails.Message } } else { $_.Exception.Message }
        throw "Satisfactory-API $funktion : $text"
    }
    if ($r -and $r.PSObject.Properties["data"]) { $r.data } else { $r }
}
function Connect-SfApi($s) {
    $l = Get-SpielLauf $s.id
    if ($s.apiPw) { try { $l.sfToken = (Invoke-SfApi $s "PasswordLogin" @{ MinimumPrivilegeLevel = "Administrator"; Password = [string]$s.apiPw } -ohneAuth).authenticationToken; if ($l.sfToken) { return } } catch {} }
    # Server ist noch nicht beansprucht: erst ohne Passwort anmelden, dann mit eigenem Admin-Passwort beanspruchen
    $t = (Invoke-SfApi $s "PasswordlessLogin" @{ MinimumPrivilegeLevel = "InitialAdmin" } -ohneAuth).authenticationToken
    if (-not $t) { throw "Satisfactory: Anmeldung an der API nicht möglich (Admin-Passwort unbekannt)" }
    $pw = if ($s.apiPw) { [string]$s.apiPw } else { New-ZufallsText 20 }
    $l.sfToken = $t
    $r = Invoke-SfApi $s "ClaimServer" @{ ServerName = $s.name; AdminPassword = $pw } -nochmal
    Set-Wert $s "apiPw" $pw; Save-Spiele; $l.sfToken = $r.authenticationToken; Write-Log "Satisfactory $($s.name): Server beansprucht, Admin-Passwort gesetzt"
}

# ---------- Konfigurationsdateien: INI (mit oder ohne Abschnitte) und JSON (flach als a.b.c) ----------
function Get-IniWerte($f) {
    $w = [ordered]@{}; if (-not (Test-Path -LiteralPath $f)) { return $w }; $sek = ""
    foreach ($z in [IO.File]::ReadAllLines($f)) { if ($z -match '^\s*\[(.+)\]\s*$') { $sek = $Matches[1]; continue }
        if ($z -match '^\s*([^;#=+\-][^=]*?)\s*=(.*)$') { $k = if ($sek) { "[$sek] $($Matches[1])" } else { $Matches[1] }; if (-not $w.Contains($k)) { $w[$k] = $Matches[2].Trim() } } }
    $w
}
function Set-IniWerte($f, $werte) {   # $werte: Schluessel wie bei Get-IniWerte ("[Abschnitt] Name" oder "Name")
    $zeilen = New-Object System.Collections.Generic.List[string]; if (Test-Path -LiteralPath $f) { $zeilen.AddRange([string[]][IO.File]::ReadAllLines($f)) } else { New-Item -ItemType Directory -Force -Path (Split-Path $f) | Out-Null }
    foreach ($k in @($werte.Keys)) {
        $sek = ""; $name = $k; if ($k -match '^\[(.+?)\] (.+)$') { $sek = $Matches[1]; $name = $Matches[2] }
        $akt = ""; $gef = $false; $ende = -1; $inSek = -not $sek
        for ($i = 0; $i -lt $zeilen.Count; $i++) { $z = $zeilen[$i]
            if ($z -match '^\s*\[(.+)\]\s*$') { if ($inSek -and $sek) { break }; $akt = $Matches[1]; $inSek = ($akt -eq $sek); if ($inSek) { $ende = $i }; continue }
            if ($inSek) { if ($z.Trim()) { $ende = $i }; if ($z -match '^\s*([^;#=]+?)\s*=' -and $Matches[1] -eq $name) { $zeilen[$i] = "$name=$($werte[$k])"; $gef = $true; break } } }
        if ($gef) { continue }
        if ($sek -and $ende -lt 0) { if ($zeilen.Count -and $zeilen[$zeilen.Count - 1].Trim()) { $zeilen.Add("") }; $zeilen.Add("[$sek]"); $zeilen.Add("$name=$($werte[$k])") }
        elseif ($sek) { $zeilen.Insert($ende + 1, "$name=$($werte[$k])") } else { $zeilen.Add("$name=$($werte[$k])") }
    }
    [IO.File]::WriteAllLines($f, [string[]]$zeilen.ToArray(), $SdUtf8)
}
function Add-FlachWerte($obj, [string]$praefix, $ziel) {
    if ($obj -is [System.Management.Automation.PSCustomObject]) { foreach ($p in $obj.PSObject.Properties) { Add-FlachWerte $p.Value "$praefix$($p.Name)." $ziel }; return }
    if ($obj -is [System.Collections.IList] -and $obj -isnot [string]) { for ($i = 0; $i -lt $obj.Count; $i++) { Add-FlachWerte $obj[$i] "$praefix$i." $ziel }; return }
    $ziel[$praefix.TrimEnd('.')] = if ($obj -is [bool]) { if ($obj) { "true" } else { "false" } } elseif ($null -eq $obj) { "" } else { [string]$obj }
}
function Get-JsonWerte($f) { $w = [ordered]@{}; if (Test-Path -LiteralPath $f) { Add-FlachWerte ([IO.File]::ReadAllText($f) | ConvertFrom-Json) "" $w }; $w }
function Set-JsonWerte($f, $werte) {
    $o = [IO.File]::ReadAllText($f) | ConvertFrom-Json
    foreach ($k in @($werte.Keys)) {
        $teile = $k.Split('.'); $x = $o
        for ($i = 0; $i -lt $teile.Count - 1; $i++) { $t = $teile[$i]; $x = if ($x -is [System.Collections.IList]) { $x[[int]$t] } else { $x.$t }; if ($null -eq $x) { throw "Unbekannte Einstellung $k" } }
        $n = $teile[-1]; $alt = if ($x -is [System.Collections.IList]) { $x[[int]$n] } else { $x.$n }; $v = [string]$werte[$k]
        $neu = if ($alt -is [bool]) { $v -match '^(true|1|ja)$' } elseif ($alt -is [int] -or $alt -is [long]) { [long]$v } elseif ($alt -is [double] -or $alt -is [decimal]) { [double]::Parse($v.Replace(',', '.'), [Globalization.CultureInfo]::InvariantCulture) } else { $v }
        if ($x -is [System.Collections.IList]) { $x[[int]$n] = $neu } elseif ($x.PSObject.Properties[$n]) { $x.$n = $neu } else { $x | Add-Member -NotePropertyName $n -NotePropertyValue $neu }
    }
    [IO.File]::WriteAllText($f, (ConvertTo-Json -InputObject $o -Depth 30), $SdUtf8)
}

# ---------- Interne Einstellungen (stehen in spiele.json, z. B. Valheim-Welt, Rust-Seed) ----------
function Get-SdInternStandard($s) {
    switch ($s.spiel) {
        "valheim" { return [ordered]@{ Servername = $s.name; Welt = "Nightwish"; Passwort = ""; Oeffentlich = "true"; Crossplay = "false"; Preset = ""; Speicherintervall = "1800"; Sicherungen = "4" } }
        "satisfactory" { return [ordered]@{ Sitzungsname = "Nightwish" } }
        "rust" { return [ordered]@{ Hostname = $s.name; Beschreibung = ""; MaxSpieler = "50"; Weltgroesse = "3500"; Seed = "12345"; Karte = "Procedural Map"; Url = ""; Bild = "" } }
        "vrising" { return [ordered]@{ Spielstand = "world1" } }
        "pz" { return [ordered]@{ Servername = "nightwish" } }
    }
    [ordered]@{}
}
function Get-SdIntern($s) { $w = Get-SdInternStandard $s; if ($s.werte) { foreach ($p in $s.werte.PSObject.Properties) { if ($w.Contains($p.Name)) { $w[$p.Name] = [string]$p.Value } } }; $w }
function Set-SdIntern($s, $neu) { $w = Get-SdIntern $s; foreach ($k in $neu.Keys) { if ($w.Contains($k)) { $w[$k] = [string]$neu[$k] } }; Set-Wert $s "werte" ([pscustomobject]$w); Save-Spiele }

# Konfigurationsdateien je Spiel (rel = relativ zum Serverordner, daten = relativ zum Datenordner)
function Get-SdKonfigDateien($s) {
    switch ($s.spiel) {
        "enshrouded" { return @(@{ kurz = "enshrouded_server.json"; pfad = (Join-Path $s.pfad "enshrouded_server.json"); format = "json" }) }
        "vrising" { $d = Join-Path $s.pfad "save-data\Settings"; return @(@{ kurz = "ServerHostSettings"; pfad = (Join-Path $d "ServerHostSettings.json"); format = "json" }, @{ kurz = "ServerGameSettings"; pfad = (Join-Path $d "ServerGameSettings.json"); format = "json" }) }
        "conan" { $d = Join-Path $s.pfad "ConanSandbox\Saved\Config\WindowsServer"; return @(@{ kurz = "ServerSettings.ini"; pfad = (Join-Path $d "ServerSettings.ini"); format = "ini" }, @{ kurz = "Engine.ini"; pfad = (Join-Path $d "Engine.ini"); format = "ini" }, @{ kurz = "Game.ini"; pfad = (Join-Path $d "Game.ini"); format = "ini" }) }
        "satisfactory" { $d = Join-Path $s.pfad "FactoryGame\Saved\Config\WindowsServer"; return @(@{ kurz = "Game.ini"; pfad = (Join-Path $d "Game.ini"); format = "ini" }, @{ kurz = "Engine.ini"; pfad = (Join-Path $d "Engine.ini"); format = "ini" }) }
        "pz" { return @(@{ kurz = "Server.ini"; pfad = (Get-PzIni $s); format = "ini" }) }
    }
    @()
}
$SdGeheim = '(?i)pass|rcon|secret|token|adminpw'
function Get-SdWerte($s, [bool]$admin) {
    $w = [ordered]@{}; $in = Get-SdIntern $s
    foreach ($k in $in.Keys) { if ($admin -or $k -notmatch $SdGeheim) { $w[$k] = $in[$k] } }
    if ($s.spiel -eq "satisfactory" -and $admin -and $s.apiPw) { $w["Admin-Passwort (nur Anzeige)"] = [string]$s.apiPw }
    $dateien = @(Get-SdKonfigDateien $s)
    foreach ($d in $dateien) {
        $x = if ($d.format -eq "json") { Get-JsonWerte $d.pfad } else { Get-IniWerte $d.pfad }
        foreach ($k in $x.Keys) { if (-not $admin -and $k -match $SdGeheim) { continue }; $w["$($d.kurz) / $k"] = $x[$k] }
    }
    $w
}
function Set-SdWerte($s, $neu, [bool]$admin) {
    $intern = [ordered]@{}; $jeDatei = @{}; $dateien = @(Get-SdKonfigDateien $s); $geaendert = @()
    foreach ($k in @($neu.Keys)) {
        if ([string]$neu[$k] -match "[\r\n]") { throw "Zeilenumbrüche sind in Werten nicht erlaubt ($k)" }
        if (-not $admin -and $k -match $SdGeheim) { throw "Passwörter darf nur ein Admin ändern" }
        if ($k -like "Admin-Passwort (nur Anzeige)") { continue }
        $i = $k.IndexOf(" / ")
        if ($i -lt 0) { $intern[$k] = $neu[$k]; $geaendert += $k; continue }
        $kurz = $k.Substring(0, $i); $d = $dateien | Where-Object { $_.kurz -eq $kurz } | Select-Object -First 1; if (-not $d) { throw "Unbekannte Datei $kurz" }
        if (-not $jeDatei[$kurz]) { $jeDatei[$kurz] = [ordered]@{} }; $jeDatei[$kurz][$k.Substring($i + 3)] = $neu[$k]; $geaendert += $k
    }
    if ($intern.Count) { if ($s.spiel -eq "valheim" -and $intern.Contains("Passwort") -and $intern["Passwort"] -and $intern["Passwort"].Length -lt 5) { throw "Das Valheim-Passwort braucht mindestens 5 Zeichen" }; Set-SdIntern $s $intern }
    foreach ($kurz in $jeDatei.Keys) { $d = $dateien | Where-Object { $_.kurz -eq $kurz } | Select-Object -First 1
        if ($d.format -eq "json") { if (-not (Test-Path -LiteralPath $d.pfad)) { throw "$kurz gibt es noch nicht. Bitte den Server einmal starten." }; Set-JsonWerte $d.pfad $jeDatei[$kurz] } else { Set-IniWerte $d.pfad $jeDatei[$kurz] } }
    $geaendert
}

# ---------- Pfade, Prozess, Startbefehl ----------
function Get-PzIni($s) { Join-Path $s.datenPfad ("Server\{0}.ini" -f (Get-SdIntern $s)["Servername"]) }
function Get-RustIdentitaet($s) { Join-Path $s.pfad "server\nightwish" }
function Get-SdExe($s) {
    switch ($s.spiel) {
        "valheim" { Join-Path $s.pfad "valheim_server.exe" }
        "enshrouded" { Join-Path $s.pfad "enshrouded_server.exe" }
        "satisfactory" { Join-Path $s.pfad "FactoryGame\Binaries\Win64\FactoryServer-Win64-Shipping-Cmd.exe" }
        "pz" { Join-Path $s.pfad "jre64\bin\java.exe" }
        "vrising" { Join-Path $s.pfad "VRisingServer.exe" }
        "conan" { Join-Path $s.pfad "ConanSandbox\Binaries\Win64\ConanSandboxServer-Win64-Shipping.exe" }
        "rust" { Join-Path $s.pfad "RustDedicated.exe" }
    }
}
function Get-SdProzess($s) {
    if ($s.spiel -eq "pz") { return (Get-CimInstance Win32_Process -Filter "Name='java.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -like "*-Dnightwish.id=$($s.id) *" } | Select-Object -First 1) }
    $exe = Get-SdExe $s; $name = Split-Path $exe -Leaf
    Get-CimInstance Win32_Process -Filter "Name='$name'" -ErrorAction SilentlyContinue | Where-Object { $_.ExecutablePath -eq $exe } | Select-Object -First 1
}
function Get-SdKonsole($s) {
    switch ($s.spiel) {
        "enshrouded" { Join-Path $s.pfad "logs\enshrouded_server.log" }
        "satisfactory" { Join-Path $s.pfad "FactoryGame\Saved\Logs\FactoryGame.log" }
        "conan" { Join-Path $s.pfad "ConanSandbox\Saved\Logs\ConanSandbox.log" }
        "pz" { Join-Path $s.datenPfad "server-console.txt" }
        default { Join-Path $s.pfad "nightwish_server.log" }
    }
}
function Move-AltesLog($f) { if ($f -and (Test-Path -LiteralPath $f)) { try { Move-Item -LiteralPath $f -Destination "$f.alt" -Force } catch {} } }
function Get-PzJavaArgs($s) {   # aus StartServer64.bat (Speicher, Klassenpfad, Hauptklasse); -Dnightwish.id setzt der Manager selbst davor
    $bat = Join-Path $s.pfad "StartServer64.bat"; if (-not (Test-Path -LiteralPath $bat)) { throw "StartServer64.bat nicht gefunden in $($s.pfad)" }
    $z = Get-Content -LiteralPath $bat | Where-Object { $_ -match 'java\.exe' } | Select-Object -First 1; if (-not $z) { throw "In StartServer64.bat steht kein java.exe-Aufruf" }
    (($z -replace '^.*?java\.exe"?\s*', '') -replace '%\d', '' -replace '\s+', ' ').Trim()
}
function Get-SdBefehl($s) {
    $exe = Get-SdExe $s; if (-not (Test-Path -LiteralPath $exe)) { throw "$(Split-Path $exe -Leaf) nicht gefunden. Ist der Server installiert?" }
    $w = Get-SdIntern $s; $log = Get-SdKonsole $s; $port = [int]$s.port; $extra = [string]$s.startArgs
    switch ($s.spiel) {
        "valheim" { Move-AltesLog $log; Set-Content -LiteralPath (Join-Path $s.pfad "steam_appid.txt") -Value "892970" -Encoding ASCII
            $a = "-nographics -batchmode -name `"$($w.Servername -replace '"', '')`" -port $port -world `"$($w.Welt -replace '"', '')`" -password `"$($w.Passwort -replace '"', '')`" -public $(if ($w.Oeffentlich -match '^(true|1)$') { 1 } else { 0 }) -savedir `"$(Join-Path $s.pfad 'save')`" -logFile `"$log`""
            if ($w.Crossplay -match '^(true|1)$') { $a += " -crossplay" }; if ($w.Preset) { $a += " -preset $($w.Preset -replace '[^\w]', '')" }
            if ([int]$w.Speicherintervall -gt 0) { $a += " -saveinterval $([int]$w.Speicherintervall)" }; if ([int]$w.Sicherungen -gt 0) { $a += " -backups $([int]$w.Sicherungen)" }
            return "cmd.exe /c `"`"$exe`" $a $extra`"" }
        "enshrouded" { Move-AltesLog $log; return "`"$exe`" $extra" }
        "satisfactory" { return "`"$exe`" FactoryGame -Port=$port -ReliablePort=$([int]$s.queryPort) -log -unattended $extra" }
        "pz" { New-Item -ItemType Directory -Force -Path $s.datenPfad | Out-Null; Move-AltesLog $log
            $ja = if ($s.javaArgs) { [string]$s.javaArgs } else { Get-PzJavaArgs $s }
            return "`"$exe`" -Dnightwish.id=$($s.id) $ja -cachedir=`"$($s.datenPfad)`" -servername `"$($w.Servername)`" -adminpassword `"$($s.rconPw)`" $extra" }
        "vrising" { Move-AltesLog $log
            return "cmd.exe /c `"`"$exe`" -persistentDataPath `"$(Join-Path $s.pfad 'save-data')`" -saveName `"$($w.Spielstand -replace '"', '')`" -logFile `"$log`" $extra`"" }
        "conan" { return "`"$exe`" -log -Port=$port -QueryPort=$([int]$s.queryPort) $extra" }
        "rust" { Move-AltesLog $log
            return "`"$exe`" -batchmode -nographics -logfile `"$log`" +server.port $port +server.queryport $([int]$s.queryPort) +server.identity nightwish +server.level `"$($w.Karte -replace '"', '')`" +server.seed $([int]$w.Seed) +server.worldsize $([int]$w.Weltgroesse) +server.maxplayers $([int]$w.MaxSpieler) +server.hostname `"$($w.Hostname -replace '"', '')`" +server.description `"$($w.Beschreibung -replace '"', '')`" +server.url `"$($w.Url -replace '"', '')`" +server.headerimage `"$($w.Bild -replace '"', '')`" +rcon.port $([int]$s.rconPort) +rcon.password `"$($s.rconPw)`" +rcon.web 0 $extra" }
    }
}
function Get-SdStartAnzeige($s) { try { (Get-SdBefehl $s) -replace '(-adminpassword|\+rcon\.password|-password)\s+"[^"]*"', '$1 "***"' } catch { $_.Exception.Message } }
function Get-SdRcon($s) {
    switch ($s.spiel) {
        { $_ -in "rust", "pz", "conan", "vrising" } { if ($s.rconPort -and $s.rconPw) { return @{ port = [int]$s.rconPort; pw = [string]$s.rconPw } } }
    }
    $null
}

# ---------- Abfrage, Nachricht, Stopp ----------
function Test-SdAntwort($s) {
    $l = Get-SpielLauf $s.id
    switch ($s.spiel) {
        "rust" { $j = [string](Invoke-SpielRcon $s "playerlist" 5000); $pl = @(); try { $pl = @($j | ConvertFrom-Json) } catch { throw "RCON antwortet noch nicht" }
            $l.spielerDetails = @($pl | Where-Object { $_ } | ForEach-Object { @{ name = [string]$_.DisplayName; userId = [string]$_.SteamID; ping = $_.Ping } }); $l.spieler = @($l.spielerDetails | ForEach-Object { $_.name })
            if (-not $l.infoZeit -or ((Get-Date) - $l.infoZeit).TotalMinutes -ge 2) { $l.infoZeit = Get-Date; try { $i = [string](Invoke-SpielRcon $s "serverinfo" 5000) | ConvertFrom-Json; $l.max = [int]$i.MaxPlayers; $l.karte = [string]$i.Map } catch {} }
            if (-not $l.max) { $l.max = [int](Get-SdIntern $s)["MaxSpieler"] } }
        "pz" { $a = [string](Invoke-SpielRcon $s "players" 5000); if ($a -notmatch "Players connected") { throw "RCON antwortet noch nicht" }
            $l.spieler = @(($a -split "`n") | Where-Object { $_ -match '^\s*-\s*(.+)$' } | ForEach-Object { ($_ -replace '^\s*-\s*', '').Trim() })
            $l.spielerDetails = @($l.spieler | ForEach-Object { @{ name = $_; userId = $_ } })
            if (-not $l.max) { try { $l.max = [int](Get-IniWerte (Get-PzIni $s))["MaxPlayers"] } catch {} } }
        "conan" { $a = [string](Invoke-SpielRcon $s "listplayers" 5000); if ($a -notmatch "Idx") { throw "RCON antwortet noch nicht" }
            $l.spielerDetails = @(($a -split "`n") | Where-Object { $_ -match '^\s*\d+\s*\|' } | ForEach-Object { $t = @($_ -split '\|' | ForEach-Object { $_.Trim() }); @{ name = $t[1]; konto = $t[2]; userId = $t[1]; steam = $(if ($t.Count -gt 4) { $t[4] } else { "" }) } })
            $l.spieler = @($l.spielerDetails | ForEach-Object { $_.name }); try { $q = Get-A2sInfo ([int]$s.queryPort); $l.max = $q.max; $l.version = $q.version } catch {} }
        "satisfactory" { $st = (Invoke-SfApi $s "QueryServerState").serverGameState
            $n = [int]$st.numConnectedPlayers; $l.spieler = @(if ($n -gt 0) { 1..$n | ForEach-Object { "Spieler $_" } }); $l.max = [int]$st.playerLimit
            $l.karte = [string]$st.activeSessionName; $l.version = $(if ($st.techTier) { "Tier $($st.techTier)" } else { $null })
            if (-not $st.isGameRunning -and -not $st.activeSessionName -and -not $l.sfNeuVersucht) { $l.sfNeuVersucht = $true
                $sn = (Get-SdIntern $s)["Sitzungsname"]; try { [void](Invoke-SfApi $s "CreateNewGame" @{ NewGameData = @{ SessionName = $sn; MapName = "/Game/FactoryGame/Map/GameLevel01/Persistent_Level"; StartingLocation = ""; bSkipOnboarding = $false; AdvancedGameSettings = @{}; CustomOptionsOnlyForModding = @{} } }); Write-Log "Satisfactory $($s.name): neue Sitzung '$sn' angelegt" } catch { Write-Log "Satisfactory $($s.name): neue Sitzung fehlgeschlagen: $($_.Exception.Message)" } } }
        default {
            # A2S (Valheim: Port+1, Enshrouded/V Rising: Query-Port)
            $qp = [int]$s.queryPort
            try { $q = Get-A2sInfo $qp; $l.max = $q.max; if ($q.version) { $l.version = $q.version }; $namen = @(Get-A2sSpieler $qp)
                $l.spieler = @(if ($namen.Count -eq $q.spieler) { $namen } elseif ($q.spieler -gt 0) { 1..$q.spieler | ForEach-Object { if ($_ -le $namen.Count) { $namen[$_ - 1] } else { "Spieler $_" } } }); $l.a2sOk = $true }
            catch {
                # Valheim mit Crossplay antwortet nicht auf A2S: dann reicht "Game server connected" im Log
                if ($l.a2sOk -or -not (Get-SdProzess $s)) { throw }
                $muster = @{ valheim = "Game server connected"; enshrouded = "HostOnline|Server is running|\[Session\].*up"; vrising = "Server started|Startup Completed|Steam Server connected" }[$s.spiel]
                $f = Get-SdKonsole $s; if (-not $muster -or -not (Test-Path -LiteralPath $f)) { throw "lädt noch" }
                if (-not (Select-String -LiteralPath $f -Pattern $muster -Quiet)) { throw "lädt noch" }
                $l.spieler = @()
            }
        }
    }
}
function Send-SdNachricht($s, $text) {
    $t = ($text -replace '"', "'")
    switch ($s.spiel) {
        "rust" { [void](Invoke-SpielRcon $s "say `"$t`"" 3000) }
        "pz" { [void](Invoke-SpielRcon $s "servermsg `"$t`"" 3000) }
        "conan" { [void](Invoke-SpielRcon $s "broadcast $t" 3000) }
        "vrising" { [void](Invoke-SpielRcon $s "announce $t" 3000) }
    }
}
function Save-SdWelt($s) {
    switch ($s.spiel) {
        "rust" { [void](Invoke-SpielRcon $s "server.save" 60000); return "Welt gespeichert" }
        "pz" { [void](Invoke-SpielRcon $s "save" 60000); return "Welt gespeichert" }
        "satisfactory" { $sn = (Get-SpielLauf $s.id).karte; if (-not $sn) { $sn = (Get-SdIntern $s)["Sitzungsname"] }; [void](Invoke-SfApi $s "SaveGame" @{ SaveName = "${sn}_nightwish" }); return "Spielstand ${sn}_nightwish gespeichert" }
    }
    throw "$($SpielDefs[$s.spiel].name) speichert selbst in festen Abständen. Einen Speicherbefehl gibt es nicht."
}
function Stop-SdJetzt($s) {
    $l = Get-SpielLauf $s.id; $proz = Get-SdProzess $s
    switch ($s.spiel) {
        "rust" { try { [void](Invoke-SpielRcon $s "server.save" 60000) } catch {}; Start-Sleep -Seconds 2; try { [void](Invoke-SpielRcon $s "quit" 3000) } catch {}; return }
        "pz" { try { [void](Invoke-SpielRcon $s "save" 60000) } catch {}; Start-Sleep -Seconds 3; try { [void](Invoke-SpielRcon $s "quit" 3000) } catch {}; return }
        "satisfactory" { try { [void](Save-SdWelt $s) } catch { Write-Log "Satisfactory $($s.name): Speichern vor dem Stopp: $($_.Exception.Message)" }; Start-Sleep -Seconds 3
            try { [void](Invoke-SfApi $s "Shutdown"); return } catch {} }
    }
    if ($proz) { if (-not (Send-StrgC ([int]$proz.ProcessId))) { Write-Log "$($s.name): Strg+C ging nicht an, wird nach 3 min hart beendet" } }
}
function Invoke-SdBefehl($s, $cmd) {
    switch ($s.spiel) {
        { $_ -in "rust", "pz", "conan", "vrising" } { return [string](Invoke-SpielRcon $s $cmd 15000) }
        "satisfactory" { $r = Invoke-SfApi $s "RunCommand" @{ Command = $cmd }; return [string]$r.commandResult }
    }
    throw "$($SpielDefs[$s.spiel].name) hat keine Server-Konsole für Befehle"
}

# ---------- Spieler (Kick/Ban) ----------
function Get-SdBans($s) {
    switch ($s.spiel) {
        "rust" { $f = Join-Path (Get-RustIdentitaet $s) "cfg\bans.cfg"; if (Test-Path -LiteralPath $f) { return @(Get-Content -LiteralPath $f | Where-Object { $_ -match '^banid\s+(\d+)' } | ForEach-Object { ($_ -split '\s+')[1] }) } }
        "valheim" { $f = Join-Path $s.pfad "save\bannedlist.txt"; if (Test-Path -LiteralPath $f) { return @(Get-Content -LiteralPath $f | Where-Object { $_ -match '^\d+$' } | ForEach-Object { [string]$_ }) } }
    }
    @()
}
function Invoke-SdSpieler($s, $aktion, $uid) {
    if ($uid -notmatch '^[\w\-. ]{1,64}$') { throw "Ungültige Spieler-ID" }
    $c = switch ("$($s.spiel):$aktion") {
        "rust:kick" { "kick `"$uid`"" } "rust:ban" { "banid $uid `"`" `"Nightwish`"" } "rust:unban" { "unban $uid" }
        "pz:kick" { "kickuser `"$uid`"" } "pz:ban" { "banuser `"$uid`"" } "pz:unban" { "unbanuser `"$uid`"" }
        "conan:kick" { "kickplayer `"$uid`"" } "conan:ban" { "banplayer `"$uid`"" } "conan:unban" { "unbanplayer `"$uid`"" }
        default { $null } }
    if ($s.spiel -eq "valheim" -and $aktion -in "ban", "unban") {   # Valheim: Steam-ID in bannedlist.txt (gilt sofort beim naechsten Verbinden)
        if ($uid -notmatch '^\d{6,20}$') { throw "Für Valheim bitte die Steam-ID (Zahl) angeben" }
        $f = Join-Path $s.pfad "save\bannedlist.txt"; $z = @(if (Test-Path -LiteralPath $f) { Get-Content -LiteralPath $f } else { @("// List banned players ID  ONE per line") })
        $z = @($z | Where-Object { $_.Trim() -ne $uid }); if ($aktion -eq "ban") { $z += $uid }; New-Item -ItemType Directory -Force -Path (Split-Path $f) | Out-Null; [IO.File]::WriteAllLines($f, [string[]]$z, $SdUtf8); return "erledigt"
    }
    if (-not $c) { throw "Kick und Ban gehen bei $($SpielDefs[$s.spiel].name) nicht über den Servermanager" }
    [string](Invoke-SpielRcon $s $c 5000)
}

# ---------- Backup ----------
function Get-SdBackupTeile($s) {
    $w = Get-SdIntern $s
    switch ($s.spiel) {
        "valheim" { return @("save") }
        "enshrouded" { return @("savegame", "enshrouded_server.json") }
        "satisfactory" { return @("SaveGames") }   # Basis = Datenordner
        "pz" { $n = $w.Servername; return @("Saves\Multiplayer\$n", "Server", "db\$n.db") }
        "vrising" { return @("save-data") }
        "conan" { return @("ConanSandbox\Saved\game.db", "ConanSandbox\Saved\Config\WindowsServer", "ConanSandbox\Mods\modlist.txt") }
        "rust" { return @("server\nightwish") }
    }
    @()
}

# ---------- Ports ----------
function Get-SpielPorte($s) {   # fuer Port-Pruefung und freie Ports beim Anlegen; extern = muss von aussen erreichbar sein
    $p = [int]$s.port; $l = @()
    switch ($s.spiel) {
        "valheim" { $l = @(@{ port = $p; proto = "UDP"; zweck = "Spiel" }, @{ port = $p + 1; proto = "UDP"; zweck = "Steam-Abfrage" }) }
        "enshrouded" { $l = @(@{ port = $p; proto = "UDP"; zweck = "Spiel" }, @{ port = [int]$s.queryPort; proto = "UDP"; zweck = "Abfrage" }) }
        "satisfactory" { $l = @(@{ port = $p; proto = "UDP"; zweck = "Spiel" }, @{ port = $p; proto = "TCP"; zweck = "API" }, @{ port = [int]$s.queryPort; proto = "TCP"; zweck = "Zuverlässige Verbindung" }) }
        "pz" { $l = @(@{ port = $p; proto = "UDP"; zweck = "Spiel" }, @{ port = $p + 1; proto = "UDP"; zweck = "Spiel (direkt)" }) }
        "vrising" { $l = @(@{ port = $p; proto = "UDP"; zweck = "Spiel" }, @{ port = [int]$s.queryPort; proto = "UDP"; zweck = "Abfrage" }) }
        "conan" { $l = @(@{ port = $p; proto = "UDP"; zweck = "Spiel" }, @{ port = $p + 1; proto = "UDP"; zweck = "Spiel (Rohdaten)" }, @{ port = [int]$s.queryPort; proto = "UDP"; zweck = "Abfrage" }) }
        "rust" { $l = @(@{ port = $p; proto = "UDP"; zweck = "Spiel" }, @{ port = [int]$s.queryPort; proto = "UDP"; zweck = "Abfrage" }, @{ port = $p + 67; proto = "TCP"; zweck = "Rust+ App" }) }
        "minecraft" { $l = @(@{ port = $(if ($p) { $p } else { [int](Get-McProps $s)["server-port"] }); proto = "TCP"; zweck = "Spiel" }) }
        "palworld" { $l = @(@{ port = $p; proto = "UDP"; zweck = "Spiel" }) }
        "7d2d" { $l = @(@{ port = $p; proto = "TCP"; zweck = "Spiel" }, @{ port = $p; proto = "UDP"; zweck = "Spiel" }, @{ port = $p + 1; proto = "UDP"; zweck = "Spiel" }, @{ port = $p + 2; proto = "UDP"; zweck = "Spiel" }) }
        "subnautica" { $np = 11000; try { $np = [int](Get-NxWerte $s)["ServerPort"] } catch {}; $l = @(@{ port = $np; proto = "UDP"; zweck = "Spiel" }) }
        "fs25" { $l = @(@{ port = $(if ($p) { $p } else { 10823 }); proto = "UDP"; zweck = "Spiel" }, @{ port = $(if ($p) { $p } else { 10823 }); proto = "TCP"; zweck = "Spiel" }) }
    }
    foreach ($x in $l) { $x.extern = $true }
    if ($s.rconPort) { $l += @{ port = [int]$s.rconPort; proto = "TCP"; zweck = "RCON (nur lokal)"; extern = $false } }
    @($l | Where-Object { $_.port -gt 0 })
}
function Get-BelegtePorte {
    $b = New-Object 'System.Collections.Generic.HashSet[int]'
    foreach ($x in @(Get-NetUDPEndpoint -ErrorAction SilentlyContinue)) { [void]$b.Add([int]$x.LocalPort) }
    foreach ($x in @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue)) { [void]$b.Add([int]$x.LocalPort) }
    foreach ($s in @($SpielServer)) { foreach ($x in @(Get-SpielPorte $s)) { [void]$b.Add([int]$x.port) } }
    foreach ($d in @(Get-ServerDefinitionen)) { foreach ($x in @($d.Port, $d.RconPort)) { if ([int]$x) { [void]$b.Add([int]$x); [void]$b.Add([int]$x + 1) } } }
    , $b
}
function Find-FreiePorte($start, $anzahl, $schritt, $belegt) {   # sucht $anzahl aufeinanderfolgende freie Ports ab $start
    for ($p = [int]$start; $p -lt 65000; $p += [int]$schritt) { $frei = $true; for ($i = 0; $i -lt $anzahl; $i++) { if ($belegt.Contains($p + $i)) { $frei = $false; break } }; if ($frei) { return $p } }
    throw "Kein freier Port gefunden"
}

# ---------- Server anlegen / nach der Installation einrichten ----------
function New-SdServer($s, $b, $vorhanden, $ich) {
    $d = $SpielDefs[$s.spiel]; $belegt = Get-BelegtePorte
    $wunsch = [int]$b.port; $port = if ($wunsch -ge 1024) { $wunsch } else { Find-FreiePorte $d.port 3 $d.schritt $belegt }
    if ($wunsch -ge 1024 -and ($belegt.Contains($wunsch) -or $belegt.Contains($wunsch + 1))) { throw "Port $wunsch oder $($wunsch + 1) ist schon belegt (anderer Server oder Programm)" }
    for ($i = 0; $i -lt 3; $i++) { [void]$belegt.Add($port + $i) }
    Set-Wert $s "port" $port
    switch ($s.spiel) {
        "enshrouded" { Set-Wert $s "queryPort" ($port + 1) }
        "satisfactory" { Set-Wert $s "queryPort" (Find-FreiePorte 8888 1 1 $belegt) }
        "vrising" { Set-Wert $s "queryPort" ($port + 1) }
        "conan" { Set-Wert $s "queryPort" (Find-FreiePorte 27015 1 1 $belegt) }
        "rust" { Set-Wert $s "queryPort" ($port + 2) }
        "valheim" { Set-Wert $s "queryPort" ($port + 1) }
    }
    if ($s.queryPort) { [void]$belegt.Add([int]$s.queryPort) }
    if ($s.spiel -in "rust", "pz", "conan", "vrising") { Set-Wert $s "rconPort" $(if ($s.spiel -eq "rust") { $port + 1 } else { Find-FreiePorte 27100 1 1 $belegt }); Set-Wert $s "rconPw" (New-ZufallsText 20) }
    if ($s.spiel -eq "pz") { Set-Wert $s "datenPfad" (Join-Path $s.pfad "Zomboid") }
    if ($s.spiel -eq "satisfactory") { Set-Wert $s "datenPfad" (Join-Path $SysLocal "FactoryGame\Saved") }
    $w = Get-SdInternStandard $s
    if ($s.spiel -eq "valheim") { $w["Passwort"] = New-ZufallsText 8; $w["Welt"] = ($s.name -replace '[^\w]', ''); if (-not $w["Welt"]) { $w["Welt"] = "Nightwish" } }
    if ($s.spiel -eq "rust") { $w["Seed"] = [string](Get-Random -Minimum 1 -Maximum 2147483647) }
    Set-Wert $s "werte" ([pscustomobject]$w); Set-Wert $s "haenger" 10
    [void]$SpielServer.Add($s); Save-Spiele
    if ($vorhanden) { Initialize-SdServer $s }
    else { New-Item -ItemType Directory -Force -Path $s.pfad | Out-Null; Set-Wert $s "neuEinrichten" $true; Save-Spiele; [void](Start-SpielUpdate $s "Neuinstallation von $ich") }
}
function Initialize-SdServer($s) {
    $port = [int]$s.port; $w = Get-SdIntern $s
    switch ($s.spiel) {
        "enshrouded" { $f = Join-Path $s.pfad "enshrouded_server.json"
            if (Test-Path -LiteralPath $f) { $x = Get-JsonWerte $f; $neu = [ordered]@{ name = $s.name }; if ($x.Contains("queryPort")) { $neu["queryPort"] = [string]$s.queryPort }; if ($x.Contains("gamePort")) { $neu["gamePort"] = [string]$port }; Set-JsonWerte $f $neu }
            else { $o = [ordered]@{ name = $s.name; saveDirectory = "./savegame"; logDirectory = "./logs"; ip = "0.0.0.0"; gamePort = $port; queryPort = [int]$s.queryPort; slotCount = 16 }; [IO.File]::WriteAllText($f, (ConvertTo-Json -InputObject $o), $SdUtf8) } }
        "vrising" { $ziel = Join-Path $s.pfad "save-data\Settings"; New-Item -ItemType Directory -Force -Path $ziel | Out-Null
            foreach ($n in "ServerHostSettings.json", "ServerGameSettings.json") { $q = Join-Path $s.pfad "VRisingServer_Data\StreamingAssets\Settings\$n"; if (-not (Test-Path -LiteralPath (Join-Path $ziel $n)) -and (Test-Path -LiteralPath $q)) { Copy-Item -LiteralPath $q -Destination $ziel } }
            $h = Join-Path $ziel "ServerHostSettings.json"
            if (Test-Path -LiteralPath $h) { $o = [IO.File]::ReadAllText($h) | ConvertFrom-Json
                foreach ($kv in @(@("Name", $s.name), @("Port", $port), @("QueryPort", [int]$s.queryPort), @("SaveName", $w.Spielstand))) { if ($o.PSObject.Properties[$kv[0]]) { $o.($kv[0]) = $kv[1] } else { $o | Add-Member -NotePropertyName $kv[0] -NotePropertyValue $kv[1] } }
                $rc = [pscustomobject]@{ Enabled = $true; Port = [int]$s.rconPort; Password = [string]$s.rconPw }; if ($o.PSObject.Properties["Rcon"]) { $o.Rcon = $rc } else { $o | Add-Member -NotePropertyName Rcon -NotePropertyValue $rc }
                [IO.File]::WriteAllText($h, (ConvertTo-Json -InputObject $o -Depth 20), $SdUtf8) } }
        "conan" { $d = Join-Path $s.pfad "ConanSandbox\Saved\Config\WindowsServer"
            Set-IniWerte (Join-Path $d "Engine.ini") ([ordered]@{ "[OnlineSubsystem] ServerName" = $s.name; "[URL] Port" = [string]$port; "[OnlineSubsystemSteam] GameServerQueryPort" = [string]$s.queryPort })
            Set-IniWerte (Join-Path $d "Game.ini") ([ordered]@{ "[RconPlugin] RconEnabled" = "True"; "[RconPlugin] RconPassword" = [string]$s.rconPw; "[RconPlugin] RconPort" = [string]$s.rconPort; "[RconPlugin] RconMaxKarma" = "60" })
            $ss = Join-Path $d "ServerSettings.ini"; if (-not (Get-IniWerte $ss)["[ServerSettings] AdminPassword"]) { Set-IniWerte $ss ([ordered]@{ "[ServerSettings] AdminPassword" = (New-ZufallsText 12) }) } }
        "pz" { Set-Wert $s "javaArgs" (Get-PzJavaArgs $s); $ini = Get-PzIni $s
            $neu = [ordered]@{ RCONPort = [string]$s.rconPort; RCONPassword = [string]$s.rconPw; DefaultPort = [string]$port; UDPPort = [string]($port + 1) }; if (-not (Test-Path -LiteralPath $ini)) { $neu["PublicName"] = $s.name; $neu["Public"] = "false" }
            Set-IniWerte $ini $neu }
        "satisfactory" { $d = Join-Path $s.pfad "FactoryGame\Saved\Config\WindowsServer"; if (-not (Get-IniWerte (Join-Path $d "Game.ini"))["[/Script/Engine.GameSession] MaxPlayers"]) { Set-IniWerte (Join-Path $d "Game.ini") ([ordered]@{ "[/Script/Engine.GameSession] MaxPlayers" = "8" }) } }
        "valheim" { New-Item -ItemType Directory -Force -Path (Join-Path $s.pfad "save") | Out-Null }
    }
    $s.PSObject.Properties.Remove("neuEinrichten"); Save-Spiele; Write-Log "Spiel-Server eingerichtet: $($s.name) ($($s.spiel), Port $port)"
}

# ---------- Status-Zusatz fuer die Oberflaeche ----------
function Get-SdStatusExtra($s) {
    if (-not (Test-SdSpiel $s.spiel)) { return $null }
    $e = [ordered]@{ queryPort = $s.queryPort; rconPort = $s.rconPort; workshop = @($s.workshop | Where-Object { $_ }); workshopAuto = [bool]$s.workshopAuto }
    if ($s.spiel -eq "rust") { $e.wipe = $s.wipe; $e.naechsterWipe = $(try { $n = Get-NaechsterWipe $s; if ($n) { $n.ToString("s") } else { $null } } catch { $null }) }
    $e
}

# ---------- Rust: Wipe (Karte und optional Blueprints) ----------
function Invoke-RustWipe($s, [bool]$blueprints, [bool]$neuerSeed, $grund) {
    if (Get-SdProzess $s) { throw "Bitte den Server zuerst stoppen" }
    $o = Get-RustIdentitaet $s; if (-not (Test-Path -LiteralPath $o)) { return "Noch keine Welt vorhanden" }
    $muster = @("*.map", "*.sav", "*.sav.*", "sv.files.*.db", "player.states.*.db", "player.deaths.*.db"); if ($blueprints) { $muster += "player.blueprints.*.db" }
    $n = 0; foreach ($m in $muster) { foreach ($f in @(Get-ChildItem -LiteralPath $o -Filter $m -File -ErrorAction SilentlyContinue)) { Remove-InPapierkorb $f.FullName; $n++ } }
    if ($neuerSeed) { Set-SdIntern $s ([ordered]@{ Seed = [string](Get-Random -Minimum 1 -Maximum 2147483647) }) }
    $wp = if ($s.wipe) { $s.wipe } else { [pscustomobject]@{} }; Set-Wert $wp "letzter" (Get-Date).ToString("s"); Set-Wert $s "wipe" $wp; Save-Spiele
    $txt = "Wipe $(if ($blueprints) { 'mit Blueprints' } else { 'nur Karte' }): $n Dateien in den Papierkorb$(if ($neuerSeed) { ', neuer Seed ' + (Get-SdIntern $s)['Seed'] })"
    Write-Log "Rust $($s.name): $txt ($grund)"; $txt
}
function Get-NaechsterWipe($s) {
    $w = $s.wipe; if (-not $w -or -not $w.an) { return $null }
    $zt = if ($w.zeit -match '^\d\d:\d\d$') { $w.zeit } else { "20:00" }; $tag = if ($null -ne $w.tag) { [int]$w.tag } else { 4 }
    $jetzt = Get-Date; $letzter = if ($w.letzter) { [datetime]$w.letzter } else { [datetime]::MinValue }
    for ($i = 0; $i -le 62; $i++) {
        $d = [datetime]::ParseExact("$($jetzt.AddDays($i).ToString('yyyy-MM-dd')) $zt", "yyyy-MM-dd HH:mm", $null)
        if ($d -lt $jetzt.AddMinutes(-30) -or [int]$d.DayOfWeek -ne $tag) { continue }
        switch ([string]$w.rhythmus) {
            "monat" { if ($d.Day -gt 7) { continue } }
            "zweiwochen" { if (($d - $letzter).TotalDays -lt 13) { continue } }
        }
        if (($d - $letzter).TotalHours -lt 20) { continue }
        return $d
    }
    $null
}

# ---------- Steam-Workshop (Conan: Download per SteamCMD + modlist.txt; Project Zomboid: WorkshopItems in der ini) ----------
function Get-WorkshopIds($s) {
    if ($s.spiel -eq "pz") { $v = [string](Get-IniWerte (Get-PzIni $s))["WorkshopItems"]; return @($v -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^\d+$' }) }
    @($s.workshop | Where-Object { $_ } | ForEach-Object { [string]$_ })
}
function Get-WorkshopDetails($ids) {
    $ids = @($ids | Where-Object { $_ }); if (-not $ids.Count) { return @() }
    $body = "itemcount=$($ids.Count)"; for ($i = 0; $i -lt $ids.Count; $i++) { $body += "&publishedfileids%5B$i%5D=$($ids[$i])" }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $r = Invoke-RestMethod -Uri "https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/" -Method Post -Body $body -ContentType "application/x-www-form-urlencoded" -TimeoutSec 15
    @($r.response.publishedfiledetails | ForEach-Object { @{ id = [string]$_.publishedfileid; titel = [string]$_.title; aktualisiert = $(if ($_.time_updated) { [DateTimeOffset]::FromUnixTimeSeconds([long]$_.time_updated).LocalDateTime.ToString("s") } else { $null }); zeit = [long]$_.time_updated; mb = [math]::Round([double]$_.file_size / 1MB, 1); ok = ([int]$_.result -eq 1) } })
}
function Set-WorkshopIds($s, $ids) {
    $ids = @($ids | Where-Object { $_ -match '^\d{5,12}$' } | Select-Object -Unique)
    if ($s.spiel -eq "pz") { Set-IniWerte (Get-PzIni $s) ([ordered]@{ WorkshopItems = ($ids -join ';') }) } else { Set-Wert $s "workshop" @($ids); Save-Spiele }
}
function Start-SdWorkshopDownload($s, $grund) {
    $d = $SpielDefs[$s.spiel]; if (-not $d.workshop) { throw "Für dieses Spiel lädt der Server die Mods selbst" }
    $l = Get-SpielLauf $s.id; if (Get-SdProzess $s) { throw "Bitte den Server zuerst stoppen" }
    if ($l.updateProz -and -not $l.updateProz.HasExited) { throw "SteamCMD läuft gerade für diesen Server" }
    if (($SteamInfo.proz -and -not $SteamInfo.proz.HasExited) -or $script:UpdateLauf) { throw "SteamCMD ist gerade mit ARK beschäftigt, bitte gleich nochmal" }
    $ids = @(Get-WorkshopIds $s); if (-not $ids.Count) { Write-ConanModliste $s; return "Keine Mods eingetragen, modlist.txt geleert" }
    $skript = Join-Path $Daten "spiel_update_$($s.id)_skript.txt"; $aus = Join-Path $Daten "spiel_update_$($s.id).txt"
    @("force_install_dir `"$(Join-Path $s.pfad '_workshop')`"", "login anonymous") + @($ids | ForEach-Object { "workshop_download_item $($d.workshop) $_ validate" }) + @("quit") | Set-Content -LiteralPath $skript -Encoding ASCII
    Confirm-SteamCmd
    $l.updateProz = Start-Process $SteamCmdPruef -ArgumentList "+runscript `"$skript`"" -RedirectStandardOutput $aus -PassThru -WindowStyle Hidden
    $l.updateDatei = $aus; $l.updateArt = "workshop"; $l.updateFortschritt = "Mods werden geladen…"; Write-Log "Workshop: $($s.name) lädt $($ids.Count) Mod(s) ($grund)"
    "Mods werden heruntergeladen"
}
function Complete-SdWorkshop($s) {   # aus Update-SpielUpdateStatus, wenn der Workshop-Download fertig ist
    (Get-SpielLauf $s.id).updateArt = $null
    if ($s.spiel -eq "conan") { $n = Write-ConanModliste $s; Write-Log "Workshop $($s.name): modlist.txt mit $n PAK-Datei(en) geschrieben" }
    try { $stand = if ($s.workshopStand) { $s.workshopStand } else { [pscustomobject]@{} }
        foreach ($x in @(Get-WorkshopDetails (Get-WorkshopIds $s) | Where-Object { $_.ok })) { Set-Wert $stand $x.id $x.zeit }; Set-Wert $s "workshopStand" $stand; Save-Spiele } catch {}
}
function Write-ConanModliste($s) {
    $basis = Join-Path $s.pfad "_workshop\steamapps\workshop\content\440900"; $z = @()
    foreach ($id in @(Get-WorkshopIds $s)) { $z += @(Get-ChildItem -LiteralPath (Join-Path $basis $id) -Filter *.pak -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName }) }
    $f = Join-Path $s.pfad "ConanSandbox\Mods\modlist.txt"; New-Item -ItemType Directory -Force -Path (Split-Path $f) | Out-Null; [IO.File]::WriteAllLines($f, [string[]]$z, $SdUtf8)
    $z.Count
}
function Get-SdModListe($s) {
    $ids = @(Get-WorkshopIds $s); $det = @(); try { $det = @(Get-WorkshopDetails $ids) } catch {}
    $stand = $s.workshopStand
    $l = @(foreach ($id in $ids) { $x = $det | Where-Object { $_.id -eq $id } | Select-Object -First 1; $alt = if ($stand -and $stand.PSObject.Properties[$id]) { [long]$stand.$id } else { 0 }
        $da = if ($s.spiel -eq "conan") { [bool](Get-ChildItem -LiteralPath (Join-Path $s.pfad "_workshop\steamapps\workshop\content\440900\$id") -Filter *.pak -File -ErrorAction SilentlyContinue | Select-Object -First 1) } else { $null }
        @{ id = $id; titel = $(if ($x) { $x.titel } else { "" }); aktualisiert = $(if ($x) { $x.aktualisiert } else { $null }); mb = $(if ($x) { $x.mb } else { $null }); neu = [bool]($x -and $alt -and $x.zeit -gt $alt); geladen = $da } })
    $r = @{ workshop = $true; mods = $l; auto = [bool]$s.workshopAuto; minuten = $(if ($s.workshopMinuten) { [int]$s.workshopMinuten } else { 30 }); download = [bool]$SpielDefs[$s.spiel].workshop }
    if ($s.spiel -eq "pz") { $r.modIds = [string](Get-IniWerte (Get-PzIni $s))["Mods"] }
    $r
}
function Invoke-SdMods($ctx, $s, $b, $ich) {
    $ak = [string]$b.aktion
    switch ($ak) {
        "hinzufuegen" { $id = ([string]$b.wert -replace '.*[?&]id=(\d+).*', '$1').Trim(); if ($id -notmatch '^\d{5,12}$') { throw "Bitte die Workshop-ID oder den Workshop-Link angeben" }
            Set-WorkshopIds $s (@(Get-WorkshopIds $s) + $id); Write-Log "Workshop $($s.name): $id hinzugefügt (von $ich)"; return "Mod $id eingetragen$(if ($s.spiel -eq 'conan') { '. Zum Laden auf „Mods herunterladen“ klicken.' } else { '. Der Server lädt ihn beim nächsten Start. Die Mod-ID aus der Workshop-Beschreibung bitte unten bei „Mod-IDs“ eintragen.' })" }
        "entfernen" { $id = [string]$b.mod; Set-WorkshopIds $s @(Get-WorkshopIds $s | Where-Object { $_ -ne $id }); if ($s.spiel -eq "conan") { [void](Write-ConanModliste $s) }; Write-Log "Workshop $($s.name): $id entfernt (von $ich)"; return "Mod $id entfernt" }
        "hoch" { $ids = @(Get-WorkshopIds $s); $i = [array]::IndexOf($ids, [string]$b.mod); if ($i -gt 0) { $t = $ids[$i - 1]; $ids[$i - 1] = $ids[$i]; $ids[$i] = $t; Set-WorkshopIds $s $ids; if ($s.spiel -eq "conan") { [void](Write-ConanModliste $s) } }; return "Reihenfolge geändert" }
        "modids" { if ($s.spiel -ne "pz") { throw "Nur für Project Zomboid" }; $v = ([string]$b.wert).Trim(); if ($v -match "[\r\n]") { throw "Ungültig" }; Set-IniWerte (Get-PzIni $s) ([ordered]@{ Mods = $v }); return "Mod-IDs gespeichert. Gilt beim nächsten Start." }
        "laden" { return (Start-SdWorkshopDownload $s "von $ich") }
        "auto" {
            throw "Automatische Mod-Updates gibt es in der Pro-Version" }
    }
    throw "Unbekannte Aktion"
}

# ---------- Mod-Loader: Valheim (BepInEx + Thunderstore-Mods) und Rust (Oxide + uMod-Plugins) ----------
# Nichts wird von selbst geladen: BepInEx bzw. Oxide installiert der Manager erst, wenn ein Admin auf „Installieren“ klickt.
$MlArt = @{ valheim = "bepinex"; rust = "oxide" }
$MlTsPack = "denikson-BepInExPack_Valheim"
function Get-MlArt($s) { $MlArt[[string]$s.spiel] }
function Invoke-MlJson([string]$url) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-RestMethod $url -Headers @{ "User-Agent" = "Nightwish-Servermanager" } -TimeoutSec 20 -UseBasicParsing
}
function Save-MlDatei([string]$url, [string]$ziel) {
    if ($url -notmatch '^https://(thunderstore\.io|gcdn\.thunderstore\.io|github\.com|objects\.githubusercontent\.com|umod\.org)/') { throw "Unerwartete Download-Adresse: $url" }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; $alt = $ProgressPreference; $ProgressPreference = "SilentlyContinue"
    try { Invoke-WebRequest $url -OutFile $ziel -Headers @{ "User-Agent" = "Nightwish-Servermanager" } -TimeoutSec 300 -UseBasicParsing } finally { $ProgressPreference = $alt }
}
# Entpackt ausgewaehlte Eintraege eines ZIPs. $abbild: Scriptblock, der aus dem Eintragspfad den Zielpfad (relativ zu $basis) macht oder $null (ueberspringen).
function Expand-MlZip([string]$zip, [string]$basis, [scriptblock]$abbild, [switch]$ohneUeberschreiben) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $voll = [IO.Path]::GetFullPath($basis).TrimEnd('\') + '\'; $n = 0
    $a = [IO.Compression.ZipFile]::OpenRead($zip)
    try { foreach ($e in $a.Entries) { if (-not $e.Name) { continue }
            $rel = & $abbild ($e.FullName -replace '\\', '/'); if (-not $rel) { continue }
            $ziel = [IO.Path]::GetFullPath((Join-Path $basis ($rel -replace '/', '\')))
            if (-not $ziel.StartsWith($voll, [StringComparison]::OrdinalIgnoreCase)) { throw "Ungültiger Pfad im Archiv: $($e.FullName)" }
            if ($ohneUeberschreiben -and (Test-Path -LiteralPath $ziel)) { continue }
            New-Item -ItemType Directory -Force -Path (Split-Path $ziel) | Out-Null
            [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $ziel, $true); $n++ } }
    finally { $a.Dispose() }
    $n
}
function Assert-MlGestoppt($s) { if (Get-SdProzess $s) { throw "Bitte den Server zuerst stoppen" } }

# --- Valheim: BepInEx ---
function Get-BepInExStatus($s) {
    $ini = Join-Path $s.pfad "doorstop_config.ini"
    $da = (Test-Path -LiteralPath (Join-Path $s.pfad "winhttp.dll")) -and (Test-Path -LiteralPath (Join-Path $s.pfad "BepInEx\core\BepInEx.dll"))
    $an = $da -and (Test-Path -LiteralPath $ini) -and ([IO.File]::ReadAllText($ini) -match '(?m)^\s*enabled\s*=\s*true')
    @{ installiert = $da; an = $an; version = [string]$s.modloaderVersion }
}
function Install-BepInEx($s, $ich) {
    Assert-MlGestoppt $s
    $p = Invoke-MlJson "https://thunderstore.io/api/experimental/package/denikson/BepInExPack_Valheim/"
    $zip = Join-Path $env:TEMP "nw_bepinex_$($s.id).zip"; Save-MlDatei ([string]$p.latest.download_url) $zip
    try { $n = Expand-MlZip $zip $s.pfad { param($f) if ($f -like "BepInExPack_Valheim/*") { $r = $f.Substring(20); if ($r -like "BepInEx/config/*") { $null } else { $r } } }
        [void](Expand-MlZip $zip $s.pfad { param($f) if ($f -like "BepInExPack_Valheim/BepInEx/config/*") { $f.Substring(20) } } -ohneUeberschreiben) }
    finally { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue }
    Set-BepInExAn $s $true; Set-Wert $s "modloaderVersion" ([string]$p.latest.version_number); Save-Spiele
    Write-Log "BepInEx $($p.latest.version_number) in $($s.name) installiert von $ich ($n Dateien)"
    "BepInEx $($p.latest.version_number) installiert. Mods trägst du jetzt unten ein."
}
function Set-BepInExAn($s, [bool]$an) {
    $ini = Join-Path $s.pfad "doorstop_config.ini"; if (-not (Test-Path -LiteralPath $ini)) { throw "BepInEx ist nicht installiert" }
    $t = [IO.File]::ReadAllText($ini) -replace '(?m)^(\s*enabled\s*=\s*)(true|false)', "`${1}$($an.ToString().ToLower())"
    [IO.File]::WriteAllText($ini, $t, $SdUtf8)
}
function Get-TsPaket([string]$id) {   # "Namespace-Name"
    if ($id -notmatch '^([\w]+)-([\w]+)$') { throw "Ungültige Thunderstore-ID: $id" }
    Invoke-MlJson "https://thunderstore.io/api/experimental/package/$($Matches[1])/$($Matches[2])/"
}
function ConvertTo-TsId([string]$wert) {
    $w = $wert.Trim()
    if ($w -match 'thunderstore\.io/(?:c/valheim/)?(?:p|package)/([\w]+)/([\w]+)') { return "$($Matches[1])-$($Matches[2])" }
    if ($w -match '^([\w]+)-([\w]+?)(-\d+\.\d+\.\d+)?$') { return "$($Matches[1])-$($Matches[2])" }
    throw "Bitte einen Thunderstore-Link (thunderstore.io/c/valheim/p/…) oder Namespace-Name angeben, z. B. ValheimModding-Jotunn"
}
function Get-TsMods($s) { @($s.thunderstore | Where-Object { $_ -and $_.id }) }
function Install-TsMod($s, [string]$id, $ich, [bool]$alsAbh = $false, $schon = $null) {
    if (-not $schon) { $schon = @{} }; if ($schon[$id] -or $id -eq $MlTsPack) { return @() }; $schon[$id] = $true
    $p = Get-TsPaket $id; $v = $p.latest; $fertig = @()
    foreach ($d in @($v.dependencies)) { $did = ([string]$d -replace '-\d+\.\d+\.\d+$', ''); if ($did -and $did -ne $MlTsPack -and -not (Get-TsMods $s | Where-Object { $_.id -eq $did })) { $fertig += Install-TsMod $s $did $ich $true $schon } }
    $zip = Join-Path $env:TEMP ("nw_ts_" + ($id -replace '\W', '_') + ".zip"); Save-MlDatei ([string]$v.download_url) $zip
    $pl = "BepInEx/plugins/$id/"; $pa = "BepInEx/patchers/$id/"
    try { $n = Expand-MlZip $zip $s.pfad {
            param($f)
            if ($f -match '^(?i)BepInEx/(plugins|patchers)/(.+)$') { return $(if ($Matches[1] -ieq "plugins") { $pl } else { $pa }) + $Matches[2] }
            if ($f -match '^(?i)BepInEx/config/(.+)$') { return $null }
            if ($f -match '^(?i)BepInEx/(.+)$') { return "BepInEx/" + $Matches[1] }
            if ($f -match '^(?i)plugins/(.+)$') { return $pl + $Matches[1] }
            if ($f -match '^(?i)patchers/(.+)$') { return $pa + $Matches[1] }
            if ($f -match '^(?i)config/(.+)$') { return $null }
            if ($f -match '^(?i)(icon\.png|readme\.md|changelog\.md|license(\.txt|\.md)?)$') { return $null }
            if ($f -ieq "manifest.json") { return $pl + "manifest.json" }
            $pl + $f }
        [void](Expand-MlZip $zip $s.pfad { param($f) if ($f -match '^(?i)(?:BepInEx/)?config/(.+)$') { "BepInEx/config/" + $Matches[1] } } -ohneUeberschreiben) }
    finally { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue }
    $liste = @(Get-TsMods $s | Where-Object { $_.id -ne $id }); $alt = Get-TsMods $s | Where-Object { $_.id -eq $id } | Select-Object -First 1
    $liste += [pscustomobject][ordered]@{ id = $id; name = [string]$p.name; version = [string]$v.version_number; abh = $(if ($alt) { [bool]$alt.abh -and $alsAbh } else { $alsAbh }); beschreibung = [string]$v.description; stand = (Get-Date).ToString("s") }
    Set-Wert $s "thunderstore" @($liste); Save-Spiele
    Write-Log "Valheim-Mod $id $($v.version_number) in $($s.name) installiert von $ich ($n Dateien)"
    @("$id $($v.version_number)") + $fertig
}
function Remove-TsMod($s, [string]$id, $ich) {
    foreach ($o in "BepInEx\plugins\$id", "BepInEx\patchers\$id") { $p = Join-Path $s.pfad $o; if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force } }
    Set-Wert $s "thunderstore" @(Get-TsMods $s | Where-Object { $_.id -ne $id }); Save-Spiele; Write-Log "Valheim-Mod $id aus $($s.name) entfernt von $ich"
    "$id entfernt. Die Konfiguration unter BepInEx\config bleibt liegen."
}
# --- Rust: Oxide ---
function Get-OxideStatus($s) { @{ installiert = (Test-Path -LiteralPath (Join-Path $s.pfad "RustDedicated_Data\Managed\Oxide.Rust.dll")); an = [bool]$s.modloader; version = [string]$s.modloaderVersion } }
function Install-Oxide($s, $ich, [string]$grund = "") {
    Assert-MlGestoppt $s
    $ver = ""; try { $ver = ([string](Invoke-MlJson "https://api.github.com/repos/OxideMod/Oxide.Rust/releases/latest").tag_name).TrimStart("v") } catch {}
    $zip = Join-Path $env:TEMP "nw_oxide_$($s.id).zip"; Save-MlDatei "https://github.com/OxideMod/Oxide.Rust/releases/latest/download/Oxide.Rust.zip" $zip
    try { $n = Expand-MlZip $zip $s.pfad { param($f) if ($f -like "RustDedicated_Data/*") { $f } } } finally { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue }
    foreach ($o in "oxide\plugins", "oxide\config", "oxide\data") { New-Item -ItemType Directory -Force -Path (Join-Path $s.pfad $o) | Out-Null }
    Set-Wert $s "modloader" $true; if ($ver) { Set-Wert $s "modloaderVersion" $ver }; Save-Spiele
    Write-Log "Oxide $ver in $($s.name) installiert$(if ($grund) { " ($grund)" }) von $ich ($n Dateien)"
    "Oxide $ver installiert. Plugins trägst du jetzt unten ein."
}
function Get-OxidePlugins($s) {
    $o = Join-Path $s.pfad "oxide\plugins"
    @(Get-ChildItem -LiteralPath $o -Filter *.cs -File -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object {
        $kopf = (Get-Content -LiteralPath $_.FullName -TotalCount 80 -ErrorAction SilentlyContinue) -join "`n"
        $ver = if ($kopf -match '\[Info\(\s*"[^"]*"\s*,\s*"[^"]*"\s*,\s*"([^"]+)"') { $Matches[1] } else { "" }
        $titel = if ($kopf -match '\[Info\(\s*"([^"]*)"') { $Matches[1] } else { $_.BaseName }
        $cfg = "oxide/config/$($_.BaseName).json"
        @{ datei = $_.Name; name = $_.BaseName; titel = $titel; version = $ver; stand = $_.LastWriteTime.ToString("s"); konfig = $(if (Test-Path -LiteralPath (Join-Path $s.pfad ($cfg -replace '/', '\'))) { $cfg } else { $null }) } })
}
function Get-UmodPlugin([string]$wert) {   # Slug (gather-manager) oder Plugin-Name (GatherManager)
    if ($wert -match '-' ) { return (Invoke-MlJson "https://umod.org/plugins/$($wert.ToLower()).json") }
    $r = Invoke-MlJson "https://umod.org/plugins/search.json?query=$([uri]::EscapeDataString($wert))&page=1&sort=downloads&sortdir=desc&categories%5B%5D=rust"
    $x = @($r.data) | Where-Object { [string]$_.name -ieq $wert } | Select-Object -First 1
    if ($x) { return (Invoke-MlJson ([string]$x.json_url)) }
    Invoke-MlJson ("https://umod.org/plugins/" + (($wert -creplace '(?<=[a-z0-9])([A-Z])', '-$1').ToLower()) + ".json")
}
function Install-OxidePlugin($s, [string]$wert, $ich) {
    $w = $wert.Trim(); $slug = if ($w -match 'umod\.org/plugins/([\w\-]+)') { $Matches[1] } elseif ($w -match '^[\w\-]+$') { $w } else { throw "Bitte einen uMod-Link (umod.org/plugins/…) oder den Plugin-Namen angeben" }
    $j = Get-UmodPlugin $slug
    if (-not $j.download_url -or [string]$j.name -notmatch '^\w+$') { throw "Plugin $slug nicht gefunden" }
    if (@($j.games_detail | Where-Object { $_.slug -eq "rust" }).Count -eq 0 -and $j.games_detail) { throw "$($j.title) ist kein Rust-Plugin" }
    $o = Join-Path $s.pfad "oxide\plugins"; New-Item -ItemType Directory -Force -Path $o | Out-Null
    Save-MlDatei ([string]$j.download_url) (Join-Path $o "$($j.name).cs")
    Write-Log "Rust-Plugin $($j.name) $($j.latest_release_version) in $($s.name) installiert von $ich"
    "$($j.title) $($j.latest_release_version) installiert. Oxide lädt es sofort, ein Neustart ist nicht nötig."
}
function Remove-OxidePlugin($s, [string]$name, $ich) {
    if ($name -notmatch '^\w+$') { throw "Ungültiger Name" }
    $f = Join-Path $s.pfad "oxide\plugins\$name.cs"; if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force }
    Write-Log "Rust-Plugin $name aus $($s.name) entfernt von $ich"; "$name entfernt. Konfiguration und Daten unter oxide\config und oxide\data bleiben liegen."
}
# --- gemeinsam: Liste fuer die Oberflaeche und Aktionen ---
function Get-MlModListe($s, [switch]$mitUpdates) {
    $art = Get-MlArt $s
    if ($art -eq "bepinex") { $st = Get-BepInExStatus $s
        $mods = @(foreach ($m in Get-TsMods $s) { @{ id = $m.id; name = $m.name; version = $m.version; abh = [bool]$m.abh; beschreibung = $m.beschreibung; neu = $null
            da = (Test-Path -LiteralPath (Join-Path $s.pfad "BepInEx\plugins\$($m.id)")); link = "https://thunderstore.io/c/valheim/p/$($m.id -replace '-', '/')/" } })
        if ($mitUpdates) { foreach ($m in $mods) { try { $p = Get-TsPaket $m.id; if ([version]$p.latest.version_number -gt [version]$m.version) { $m.neu = [string]$p.latest.version_number } } catch {} } }
        return @{ loader = "bepinex"; status = $st; mods = $mods; suche = [bool](Test-Pro) } }
    if ($art -eq "oxide") { $st = Get-OxideStatus $s
        $mods = @(foreach ($p in Get-OxidePlugins $s) { $p.neu = $null; $p.link = "https://umod.org/plugins/$($p.name)"; $p })
        if ($mitUpdates) { foreach ($m in $mods) { try { $j = Get-UmodPlugin $m.name; if ($m.version -and [version]$j.latest_release_version -gt [version]$m.version) { $m.neu = [string]$j.latest_release_version } } catch {} } }
        return @{ loader = "oxide"; status = $st; mods = $mods; suche = [bool](Test-Pro) } }
}
function Invoke-MlMods($s, $b, $ich) {
    $art = Get-MlArt $s; $ak = [string]$b.aktion
    switch ($ak) {
        "loaderinstallieren" { if ($art -eq "bepinex") { return (Install-BepInEx $s $ich) } else { return (Install-Oxide $s $ich) } }
        "loaderan" { if ($art -eq "bepinex") { Assert-MlGestoppt $s; Set-BepInExAn $s ([bool]$b.an) } else { Set-Wert $s "modloader" ([bool]$b.an); Save-Spiele }
            return $(if ($b.an) { "Mod-Loader eingeschaltet" } else { "Mod-Loader ausgeschaltet" + $(if ($art -eq "oxide") { ". Oxide bleibt bis zum nächsten Rust-Update installiert, wird danach aber nicht mehr neu eingespielt." } else { ", Mods werden beim nächsten Start nicht geladen" }) }) }
        "hinzufuegen" { if ($art -eq "bepinex") { Assert-MlGestoppt $s; if (-not (Get-BepInExStatus $s).installiert) { throw "Bitte zuerst BepInEx installieren" }
                $neu = @(Install-TsMod $s (ConvertTo-TsId ([string]$b.wert)) $ich); return "Installiert: $($neu -join ', '). Die meisten Mods müssen auch die Spieler installieren." }
            if (-not (Get-OxideStatus $s).installiert) { throw "Bitte zuerst Oxide installieren" }
            return (Install-OxidePlugin $s ([string]$b.wert) $ich) }
        "entfernen" { if ($art -eq "bepinex") { Assert-MlGestoppt $s; return (Remove-TsMod $s ([string]$b.mod) $ich) } else { return (Remove-OxidePlugin $s ([string]$b.mod) $ich) } }
        "aktualisieren" { $l = Get-MlModListe $s -mitUpdates; $neu = @($l.mods | Where-Object { $_.neu }); if (-not $neu.Count) { return "Alles aktuell" }
            if ($art -eq "bepinex") { Assert-MlGestoppt $s; foreach ($m in $neu) { [void](Install-TsMod $s $m.id $ich ([bool]$m.abh)) } } else { foreach ($m in $neu) { [void](Install-OxidePlugin $s $m.name $ich) } }
            return "Aktualisiert: " + (($neu | ForEach-Object { "$($_.name) $($_.neu)" }) -join ", ") }
        "updatespruefen" { return $null }
    }
    throw "Unbekannte Aktion"
}
# Nach einem Rust-Update ueberschreibt SteamCMD die Oxide-Dateien: Oxide neu einspielen, wenn es eingeschaltet ist.
function Repair-MlNachUpdate($s) {
    if ($s.spiel -eq "rust" -and $s.modloader) { try { [void](Install-Oxide $s "Servermanager" "nach Rust-Update") } catch { (Get-SpielLauf $s.id).meldung = "Oxide konnte nach dem Update nicht neu installiert werden: $($_.Exception.Message)"; Write-Log "Oxide $($s.name): $($_.Exception.Message)" } }
}

# ---------- Zusatz-Schritte nach dem Stopp (Kette vor dem Neustart) und Zeitplaene ----------
function Invoke-SdKette($s, $l) {   # $true = diesmal noch nicht starten
    if ($l.wipeNachStopp) { $l.wipeNachStopp = $false; try { $w = $s.wipe; [void](Invoke-RustWipe $s ([bool]$w.blueprints) ([bool]$w.neuerSeed) "Wipe-Plan") } catch { $l.meldung = "Wipe fehlgeschlagen: $($_.Exception.Message)"; Write-Log "Rust-Wipe $($s.name): $($_.Exception.Message)" }; return $true }
    if ($l.modsNachStopp) { $l.modsNachStopp = $false; try { [void](Start-SdWorkshopDownload $s "Mod-Update"); $l.wartetUpdate = $true } catch { Write-Log "Mod-Update $($s.name): $($_.Exception.Message)" }; return $true }
    $false
}
function Invoke-SdAufsicht($s, $l, $proz, $jetzt) {
    if (-not (Test-SdSpiel $s.spiel)) { return }
    # Rust: Wipe-Plan
    if ($s.spiel -eq "rust" -and $s.wipe -and $s.wipe.an -and -not $l.phase) {
        $n = Get-NaechsterWipe $s; $warn = if ($null -ne $s.warnMinuten) { [math]::Max(0, [math]::Min(30, [int]$s.warnMinuten)) } else { 15 }
        if ($n -and $jetzt -ge $n.AddMinutes(-$warn) -and $l.wipeGeplant -ne $n) {
            $l.wipeGeplant = $n
            if ($proz) { [void](Request-SpielStopp $s ([math]::Max(0, [math]::Ceiling(($n - $jetzt).TotalMinutes))) "Wipe-Plan" -danachStart); $l.wipeNachStopp = $true; if ($s.wipe.update) { $l.updateNachStopp = $true }; if ($s.backupVorNeustart) { $l.backupNachStopp = $true } }
            else { try { [void](Invoke-RustWipe $s ([bool]$s.wipe.blueprints) ([bool]$s.wipe.neuerSeed) "Wipe-Plan, Server war aus") } catch { $l.meldung = "Wipe fehlgeschlagen: $($_.Exception.Message)" } }
        }
    }
}
