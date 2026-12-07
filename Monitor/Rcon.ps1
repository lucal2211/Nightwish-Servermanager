# Minimaler Source-RCON-Client (wird von monitor.ps1 per Dot-Source geladen)

function Invoke-Rcon {
    param([string]$HostName = "127.0.0.1", [int]$Port, [string]$Password, [string]$Command, [int]$TimeoutMs = 3000)
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $client.BeginConnect($HostName, $Port, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne($TimeoutMs)) { throw "Verbindung zu Port $Port nicht moeglich" }
        $client.EndConnect($iar)
        $client.ReceiveTimeout = $TimeoutMs; $client.SendTimeout = $TimeoutMs
        $s = $client.GetStream()

        function Send-Paket($id, $typ, $text) {
            $body = [Text.Encoding]::UTF8.GetBytes($text)
            $len = 4 + 4 + $body.Length + 2
            $buf = New-Object byte[] (4 + $len)
            [BitConverter]::GetBytes([int]$len).CopyTo($buf, 0)
            [BitConverter]::GetBytes([int]$id).CopyTo($buf, 4)
            [BitConverter]::GetBytes([int]$typ).CopyTo($buf, 8)
            $body.CopyTo($buf, 12)
            $s.Write($buf, 0, $buf.Length)
        }
        function Lies-Bytes($n) {
            $buf = New-Object byte[] $n; $off = 0
            while ($off -lt $n) { $r = $s.Read($buf, $off, $n - $off); if ($r -le 0) { throw "Verbindung getrennt" }; $off += $r }
            $buf
        }
        function Lies-Paket {
            $len = [BitConverter]::ToInt32((Lies-Bytes 4), 0)
            if ($len -lt 10 -or $len -gt 1MB) { throw "Ungueltige RCON-Antwort" }
            $d = Lies-Bytes $len
            [pscustomobject]@{ Id = [BitConverter]::ToInt32($d, 0); Typ = [BitConverter]::ToInt32($d, 4); Text = [Text.Encoding]::UTF8.GetString($d, 8, $len - 10) }
        }

        Send-Paket 1 3 $Password
        $p = Lies-Paket
        if ($p.Typ -eq 0) { $p = Lies-Paket }     # manche Server schicken erst ein leeres Paket
        if ($p.Id -eq -1) { throw "RCON-Passwort falsch" }

        Send-Paket 2 2 $Command
        $antwort = (Lies-Paket).Text
        # weitere Teilpakete einsammeln, falls vorhanden
        $client.ReceiveTimeout = 300
        try { while ($s.DataAvailable) { $antwort += (Lies-Paket).Text } } catch {}
        $antwort
    } finally { $client.Close() }
}

function ConvertFrom-ListPlayers([string]$Text) {
    # ASA: "0. Name, 0002abc...\n1. Name2, ..."  bzw. "No Players Connected"
    $liste = @()
    foreach ($z in ($Text -split "`r?`n")) {
        if ($z -match '^\s*\d+\.\s*(.+),\s*([0-9a-fA-F]{16,})\s*$') {
            $liste += [pscustomobject]@{ Name = $matches[1].Trim(); Id = $matches[2].ToLower() }
        }
    }
    $liste
}
