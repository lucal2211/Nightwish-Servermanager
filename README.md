# Nightwish Servermanager

A local, web-based game server manager for Windows. No cloud service, no external dependencies: everything runs on your own machine.
The web interface is available in **English and German**.

by Lucania

![Platform](https://img.shields.io/badge/platform-Windows-blue) ![PowerShell](https://img.shields.io/badge/PowerShell-5.1-blue)

## Supported games

| Game | Installation | Control |
| --- | --- | --- |
| ARK: Survival Ascended | SteamCMD (from the manager) | RCON, CurseForge mods, INI editor, backups, restart schedule; all official maps including Dragontopia |
| Minecraft | Vanilla, Paper, Fabric, Forge, NeoForge or your own JAR (from the manager); Java is downloaded when needed | RCON, mod search via Modrinth |
| Palworld | SteamCMD (from the manager) | REST API and RCON, PAK / UE4SS / Lua mods |
| 7 Days to Die | SteamCMD (from the manager) | Telnet, mods |
| Farming Simulator 25 | Giants dedicated server – requires your own license, [download from Giants](https://eshop.giants-software.com/downloads.php) | Giants web interface, proxied with automatic login |
| Subnautica (Nitrox) | Extract [Nitrox](https://nitrox.rux.gg/download), Subnautica installed via Steam | Console via wrapper |
| Valheim | SteamCMD (from the manager) | world, password, crossplay and presets, ban list, Steam query, BepInEx with Thunderstore mods (dependencies included) |
| Enshrouded | SteamCMD (from the manager) | settings editor (enshrouded_server.json), Steam query |
| Satisfactory | SteamCMD (from the manager) | official HTTPS server API: save, commands, clean shutdown |
| Project Zomboid | SteamCMD (from the manager) | RCON, kick / ban, Steam Workshop mods |
| V Rising | SteamCMD (from the manager) | RCON, settings editor |
| Conan Exiles | SteamCMD (from the manager) | RCON, kick / ban, Steam Workshop mods downloaded via SteamCMD |
| Rust | SteamCMD (from the manager) | RCON, kick / ban, wipe planner (map or map + blueprints, new seed), Oxide with uMod plugins (reinstalled after every Rust update) |

## Features

- Customizable dashboard with resizable tiles for every server
- Start / stop / restart with in-game player warnings
- Crash and hang detection, autostart after reboot
- Restart schedule (two times, weekdays, backup and update between stop and start)
- ZIP backups with restore, config backups
- File manager with text editor, uploads and ZIP extraction
- Logs, start command view, version and update status
- Move servers to another drive
- Import existing ARK servers from other managers (ASA Dedicated Manager is detected automatically) or from any server folder, without reinstalling
- Turn whole game modules on or off
- Scheduled commands and chat messages per server (fixed times or intervals)
- Public status page at `/status` (optional, read-only, choose which servers are shown)
- Action log: who started, stopped or changed what and when
- Two-factor sign-in (TOTP, any authenticator app)
- Port check: is the server listening, is the Windows firewall open, create the rule with one click
- Weekly report (can be switched on or off): player hours, peaks, busiest hour, online time, crashes, hangs and updates of all servers, optionally sent to Discord (Pro)
- Maintenance mode per server: in-game message, status page shows "Maintenance", crash restart and hang detection pause
- RAM restart per server: restarts a server that uses more memory than its limit, right away when nobody is online, otherwise at night with a warning
- Player history and previous players for every game, not just ARK

## Apps

Native apps (no web view) that connect to your Servermanager via HTTPS. They are free and show everything your account's rights allow.

| App | |
| --- | --- |
| **Mac** | macOS 14 or newer. Download NightwishServermanager-macOS.dmg from the [latest release](https://github.com/lucal2211/Nightwish-Servermanager/releases/latest). Sidebar like the web interface, server tables, a server page with console, backups, mods, files and logs, a menu bar icon, notifications when a server goes down, and an optional Touch ID lock. See [macos/README.md](macos/README.md). |
| **Windows** | Windows 10 or 11. Download NightwishServermanager-WindowsApp-Setup.exe from the [latest release](https://github.com/lucal2211/Nightwish-Servermanager/releases/latest) (no admin rights, no .NET install needed). Windows 11 look with sidebar, dashboard with load and player charts, a "needs attention" list, server tables, a server page with players, console, backups and logs, the action log, a tray icon with start/stop per server, crash notifications and autostart. See [windows/README.md](windows/README.md). |
| **iPhone and iPad** | iOS 17 or newer, installed from Xcode. See [ios/README.md](ios/README.md). |
## Free and Pro

This repository is the **free version**. Every game is fully manageable with it, with no limit on servers.

The **Pro version** is a separate download that comes with a license key and adds:

| Pro feature | |
| --- | --- |
| Discord notifications | crashes, hangs, updates, backups, restarts and low disk space, sent to a Discord channel via webhook |
| Host restart | planned restart of the Windows host; all servers are warned, saved and stopped, and everything that was running comes back up afterwards |
| Mod search | search and install mods from Modrinth (Minecraft), Thunderstore (Valheim) and uMod (Rust), and look up ARK mods by ID |
| Multiple users | more accounts with per-game permissions, optional invite-code registration |
| Discord bot | slash commands /status, /spieler, /start, /stop, /neustart; control limited to chosen roles or users |
| Off-site backups | copies the newest backup of every server to a folder / NAS, an SFTP server or S3-compatible storage (AWS, Backblaze B2, Wasabi) |
| Multiple machines | see and control the servers of other machines running the manager from one interface |
| Workshop auto-update | checks Steam Workshop mods (Conan Exiles, Project Zomboid), warns players, restarts and updates |
| Status page design | own logo, colors, background image, link buttons (Discord, website), server groups and order, info and copyable connect address per server, compact list layout, page language, custom CSS |

Licenses are sold through our Discord server. Activate the key in the manager under *Settings → Pro version*. The key is checked once a day and keeps working for 14 days without internet. Installing the Pro Setup.exe over the free version keeps all settings and data.

## Roadmap

The detailed plan with versions, target dates and what each release brings is in **[ROADMAP.md](ROADMAP.md)**. Ideas and votes are welcome in the issues.

Already done:

**More games**
- [x] Valheim
- [x] Enshrouded
- [x] Satisfactory (official server API)
- [x] Project Zomboid (RCON, Steam Workshop mods)
- [x] V Rising and Conan Exiles (RCON)
- [x] Rust (RCON, wipe scheduler)
- [x] Valheim mods (BepInEx / Thunderstore) and Rust plugins (uMod / Oxide)
- [ ] 1.13: Soulmask, Terraria (TShock), Factorio, Core Keeper, Arma Reforger

**Free features**
- [x] Public status page: servers, players and online status to share or embed on a website
- [x] Scheduled commands and messages
- [x] Action log: who started, stopped or changed what and when
- [x] Two-factor sign-in
- [x] Port check: listening ports and Windows firewall (router forwarding cannot be seen from inside)
- [x] Self-update from inside the manager (checks GitHub, installs on click, checksum verified)
- [x] HTTP API with API keys for other apps, scripts and Home Assistant ([API.md](API.md))

**Pro features**
- [x] Automatic Steam Workshop mod updates with player warning and restart
- [x] Discord bot: start, stop and check servers from Discord
- [x] Off-site backups (NAS, SFTP, S3 / Backblaze)
- [x] Multiple machines: manage several Windows hosts from one manager
- [x] Customizable status page for large communities: own logo, colors, background, link buttons, server groups and order, info and connect address per server, custom CSS

## Requirements

- Windows 10/11 or Windows Server 2019/2022
- Windows PowerShell 5.1 (built into Windows)
- Administrator rights for installation
- Microsoft Edge (only for the optional app shortcut)

## Installation

### Option 1: Setup.exe (recommended)

1. Download `NightwishServermanager-Setup-x.y.z.exe` from [Releases](../../releases).
2. Run it. The executable is not code-signed, so Windows SmartScreen may warn you: click **More info → Run anyway**.
3. Choose language, folder, admin name, password and port. Done – the manager opens at `http://localhost:8090/`.

Running a newer Setup.exe over an existing installation updates it; configuration, users and data are kept. Uninstall via *Settings → Apps*.

**Updates from inside the manager:** under *Settings → Server manager update* the manager shows your version and checks GitHub every 6 hours for a newer release. Nothing is installed automatically: an admin clicks *Update now*, the manager downloads the Setup.exe from the GitHub release, checks its SHA-256 checksum and installs it silently. The web interface is gone for a minute or two; configuration, users, data and running game servers are not touched.

### Option 2: PowerShell script

1. Download the repository (*Code → Download ZIP*) and extract it.
2. Open PowerShell **as administrator** in the extracted folder:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\install.ps1
   ```
3. Enter admin name and password.

Options: `-Ziel "D:\Servermanager"` (target folder), `-Port 8090`, `-BackupOrdner`, `-ServerOrdner`, `-WindowsBenutzer`, `-KeineFirewall`, `-KeineVerknuepfung`, `-MitSteamCmd` (download SteamCMD right away).

The installation never downloads a game server. Servers, and SteamCMD for the Steam games, are only downloaded when you create a server under *New server*.
Uninstall: `install.ps1 -Entfernen` removes the scheduled task and firewall rule; files and game servers are kept.

## Remote access

The manager only listens on `localhost` and your local network addresses. Access from the internet (reverse proxy with HTTPS, VPN, DNS) is up to you. **Never expose the web interface to the internet without HTTPS.**
Players connect to the game servers via the game ports, which you open in your firewall and router.

## Configuration (`Monitor\config.json`)

See `Monitor\config.example.json`.

| Key | Meaning |
| --- | --- |
| `Port` | Web interface port |
| `ZusatzAdressen` | IP addresses of this machine the web interface also listens on (besides localhost) |
| `Module` | Enabled games (also in the UI under *Settings → Modules*) |
| `BackupOrdner`, `ServerOrdner`, `ArkOrdner` | Default folders for backups and new servers |
| `WindowsBenutzer` | Windows account used for FS25 and Nitrox (they need a user session) |
| `OeffentlicheIP` | Optional; e.g. written to Palworld's `PublicIP` |
| `CurseForgeKey` | Optional; CurseForge API key for ARK mod details |
| `ProfileListe` | Optional; server list of an old ASA Dedicated Manager. Imported once on the next start, then removed from the config; the manager never reads ASA Manager files again |

## Project layout

```
install.ps1          install / update / uninstall
setup\               Inno Setup script and build script for the Setup.exe
Monitor\             the application (PowerShell + HTML)
  monitor.ps1        web server, ARK management, users
  spiele.ps1         control of the other games
  steamspiele.ps1    Valheim, Enshrouded, Satisfactory, Project Zomboid, V Rising, Conan Exiles, Rust
  funktionen.ps1     scheduled commands, action log, two-factor sign-in, port check, status page
  werkzeuge.ps1      files, mods, installers, moving servers
  update.ps1         self-update: downloads the release setup, checks SHA-256, installs silently
  version.txt        installed version (written by the setup build)
  index.html, login.html, status.html, i18n.js, bilder\, vorlagen\
  daten\             (created at runtime) users, sessions, server lists – never committed
macos\               native Mac app (SwiftUI)
ios\                 native iPhone and iPad app (SwiftUI); Core\ and Shared\ are used by the Mac app too
windows\             native Windows app (WPF, .NET 10) and its installer script
```

Building the Setup.exe: install [Inno Setup 6](https://jrsoftware.org/isdl.php) and run `setup\build_setup.ps1 -Version x.y.z`.

---

## Deutsch (Kurzfassung)

Lokaler Web-Manager für Gameserver unter Windows (ARK, Minecraft, Palworld, 7 Days to Die, FS25, Subnautica/Nitrox, Valheim, Enshrouded, Satisfactory, Project Zomboid, V Rising, Conan Exiles, Rust). Dazu kostenlos: geplante Befehle, öffentliche Statusseite, Aktionsprotokoll, Zwei-Faktor-Anmeldung und Port-Prüfung. Installation über die **Setup.exe** aus den Releases oder `install.ps1` (PowerShell als Administrator). Dabei wird kein Spielserver heruntergeladen, erst wenn du unter *Neuer Server* einen anlegst. Die Oberfläche gibt es auf Deutsch und Englisch, umschaltbar oben rechts. Dieses Repository ist die kostenlose Version, mit der alle Spiele voll verwaltet werden. Die Pro-Version (Discord-Benachrichtigungen und Discord-Bot, externe Backups, mehrere Rechner, automatische Workshop-Updates, Root-Neustart, Mod-Suche, mehrere Benutzer) gibt es mit Lizenz über unseren Discord-Server. Für FS25 lädst du den Dedicated Server mit deiner Lizenz selbst bei Giants herunter. Zugriff von außen richtest du selbst ein. Dazu gibt es native Apps für Windows und den Mac (Setup bzw. DMG in den Releases) sowie für iPhone und iPad. Updates des Servermanagers findest du unter *Einstellungen → Servermanager-Update*: Er prüft alle 6 Stunden auf GitHub und installiert eine neue Version erst, wenn ein Admin auf *Aktualisieren* klickt (Prüfsumme wird geprüft, Daten und laufende Server bleiben unberührt).
