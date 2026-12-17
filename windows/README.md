# Nightwish Servermanager for Windows

A native Windows app (WPF on .NET 10 with the Windows 11 Fluent look, no web view) for your Nightwish Servermanager. It talks to the same API as the web interface and shows only what your account's rights allow.

## Install

Download `NightwishServermanager-WindowsApp-Setup.exe` from the [latest release](https://github.com/lucal2211/Nightwish-Servermanager/releases/latest) and run it. It installs for your Windows user only, needs no admin rights and brings its own .NET runtime. Sign in with your Servermanager address (for example `https://example.ddns.net` or `http://localhost:8090`), user name and password. The password is kept in the Windows Credential Manager.

## What it can do

- Dashboard: CPU, RAM, servers and players online, network, uptime, drives, load and player charts, and a list of servers that need attention (should be running but are off, or have an update).
- ARK: server table with search and multi-select start/restart/stop (with an in-game warning), player history, players with sessions, broadcast messages, all-server actions.
- Every other game: the same server table and server page.
- Server page: overview with actions, players (kick, ban, chat), live console with command history, backups (create, restore, delete) and logs with a filter.
- Action log (who did what, when) and, with Pro, user management.
- Tray icon with a start/restart/stop menu per server, notifications when a server goes down and optionally when players join, autostart with Windows.
- Light, dark or system theme, German or English.
- Keyboard: F5 refresh, Ctrl+1–9 pages, Alt+Left back, Ctrl+, settings.

## Build

```powershell
dotnet publish windows/NightwishWin/NightwishWin.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -o publish
iscc /DAppVersion=1.0.0 /DSourceDir=%CD%\publish windows\setup\app.iss
```

The GitHub workflow `windows-app.yml` does this on every change, runs a self-test against a freshly started Servermanager (`--selftest URL USER PASSWORDFILE --out FILE`), takes demo screenshots (`--demo --shot NAME --out DIR --page dashboard`) and attaches the installer to each release.
