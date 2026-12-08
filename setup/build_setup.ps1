# Baut die Setup.exe mit Inno Setup 6.
#   Free:  .\setup\build_setup.ps1 -Version 1.1.0
#   Pro:   .\setup\build_setup.ps1 -Version 1.1.0 -Edition Pro -Quelle <Ordner mit install.ps1, README.md, Monitor\>
param([string]$Version = "1.0.0", [ValidateSet("Free", "Pro")][string]$Edition = "Free", [string]$Quelle = "", [string]$Iscc = "")
$ErrorActionPreference = "Stop"
if (-not $Quelle) { $Quelle = Split-Path $PSScriptRoot -Parent }
$Quelle = (Resolve-Path $Quelle).Path
if (-not $Iscc) { $Iscc = @("C:\ARK Tools\InnoSetup\ISCC.exe", "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1 }
if (-not $Iscc) { throw "Inno Setup 6 (ISCC.exe) not found: https://jrsoftware.org/isdl.php" }
[IO.File]::WriteAllText((Join-Path $Quelle "Monitor\version.txt"), $Version)   # fuer die Update-Pruefung im Manager
& $Iscc "/DAppVersion=$Version" "/DEdition=$Edition" "/DQuelle=$Quelle" (Join-Path $PSScriptRoot "setup.iss")
if ($LASTEXITCODE -ne 0) { throw "ISCC failed ($LASTEXITCODE)" }
Get-ChildItem (Join-Path $Quelle "release") -Filter "*$Version.exe" | Select-Object FullName, Length
