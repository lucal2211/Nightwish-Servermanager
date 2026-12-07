# Baut die Setup.exe mit Inno Setup 6.  Aufruf:  .\setup\build_setup.ps1 -Version 1.0.0
param([string]$Version = "1.0.0", [string]$Iscc = "")
$ErrorActionPreference = "Stop"
if (-not $Iscc) { $Iscc = @("C:\ARK Tools\InnoSetup\ISCC.exe", "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1 }
if (-not $Iscc) { throw "Inno Setup 6 (ISCC.exe) nicht gefunden: https://jrsoftware.org/isdl.php" }
& $Iscc "/DAppVersion=$Version" (Join-Path $PSScriptRoot "setup.iss")
if ($LASTEXITCODE -ne 0) { throw "ISCC fehlgeschlagen ($LASTEXITCODE)" }
Get-ChildItem (Join-Path $PSScriptRoot "..\release") -Filter "*$Version.exe" | Select-Object FullName, Length
