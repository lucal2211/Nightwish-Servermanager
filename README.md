# Nightwish Servermanager

A local, web-based game server manager for Windows. No cloud service, no external dependencies: everything runs on your own machine.
The web interface is available in **English and German**.

by Lucania

![Platform](https://img.shields.io/badge/platform-Windows-blue) ![PowerShell](https://img.shields.io/badge/PowerShell-5.1-blue)

## Supported games

| Game | Installation | Control |
| --- | --- | --- |
| ARK: Survival Ascended | SteamCMD (from the manager) | RCON, CurseForge mods, INI editor, backups, restart schedule |
| Minecraft | Vanilla, Paper, Fabric, Forge, NeoForge or your own JAR (from the manager); Java is downloaded when needed | RCON, mod search via Modrinth |
| Palworld | SteamCMD (from the manager) | REST API and RCON, PAK / UE4SS / Lua mods |
| 7 Days to Die | SteamCMD (from the manager) | Telnet, mods |
| Farming Simulator 25 | Giants dedicated server – requires your own license, [download from Giants](https://eshop.giants-software.com/downloads.php) | Giants web interface, proxied with automatic login |
| Subnautica (Nitrox) | Extract [Nitrox](https://nitrox.rux.gg/download), Subnautica installed via Steam | Console via wrapper |

## Features

- Customizable dashboard with resizable tiles for every server
- Start / stop / restart with in-game player warnings
- Crash and hang detection, autostart after reboot
- Restart schedule (two times, weekdays, backup and update between stop and start)
- ZIP backups with restore, config backups
- File manager with text editor, uploads and ZIP extraction
- Logs, start command view, version and update status
- Move servers to another drive
- Turn whole game modules on or off

## Free and Pro

This repository is the **free version**. Every game is fully manageable with it, with no limit on servers.

The **Pro version** is a separate download that comes with a license key and adds:

| Pro feature | |
| --- | --- |
| Discord notifications | crashes, hangs, updates, backups, restarts and low disk space, sent to a Discord channel via webhook |
| Host restart | planned restart of the Windows host; all servers are warned, saved and stopped, and everything that was running comes back up afterwards |
| Mod search | search and install mods from Modrinth (Minecraft) and look up ARK mods by ID |
| Multiple users | more accounts with per-game permissions, optional invite-code registration |

Licenses are sold through our Discord server. Activate the key in the manager under *Users → Pro version*. The key is checked once a day and keeps working for 14 days without internet. Installing the Pro Setup.exe over the free version keeps all settings and data.

## Roadmap

Planned, roughly in this order. Ideas and votes are welcome in the issues.

**More games**
- [ ] Valheim (BepInEx / Thunderstore mods)
- [ ] Enshrouded
- [ ] Satisfactory (official server API)
- [ ] Project Zomboid (RCON, Steam Workshop mods)
- [ ] V Rising and Conan Exiles (RCON)
- [ ] Rust (WebSocket RCON, uMod plugins, wipe scheduler)
- [ ] Later: Soulmask, Terraria (TShock), Factorio, Core Keeper, Arma Reforger

**Free features**
- [ ] Public status page: servers, players and online status to share or embed on a website
- [ ] Scheduled commands and messages
- [ ] Action log: who started, stopped or changed what and when
- [ ] Two-factor sign-in
- [ ] Port check: tests whether the game ports are reachable from outside

**Pro features**
- [ ] Automatic Steam Workshop mod updates with player warning and restart
- [ ] Discord bot: start, stop and check servers from Discord
- [ ] Off-site backups (NAS, SFTP, S3 / Backblaze)
- [ ] Multiple machines: manage several Windows hosts from one manager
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

### Option 2: PowerShell script

1. Download the repository (*Code → Download ZIP*) and extract it.
2. Open PowerShell **as administrator** in the extracted folder:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\install.ps1
   ```
3. Enter admin name and password.

Options: `-Ziel "D:\Servermanager"` (target folder), `-Port 8090`, `-BackupOrdner`, `-ServerOrdner`, `-WindowsBenutzer`, `-KeineFirewall`, `-KeineVerknuepfung`, `-OhneSteamCmd`.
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
| `Module` | Enabled games (also in the UI under *Users → Modules*) |
| `BackupOrdner`, `ServerOrdner`, `ArkOrdner` | Default folders for backups and new servers |
| `WindowsBenutzer` | Windows account used for FS25 and Nitrox (they need a user session) |
| `OeffentlicheIP` | Optional; e.g. written to Palworld's `PublicIP` |
| `CurseForgeKey` | Optional; CurseForge API key for ARK mod details |
| `ProfileListe` | Optional; server list of an existing ASA Dedicated Manager to take over |

## Project layout

```
install.ps1          install / update / uninstall
setup\               Inno Setup script and build script for the Setup.exe
Monitor\             the application (PowerShell + HTML)
  monitor.ps1        web server, ARK management, users
  spiele.ps1         control of the other games
  werkzeuge.ps1      files, mods, installers, moving servers
  index.html, login.html, i18n.js, bilder\, vorlagen\
  daten\             (created at runtime) users, sessions, server lists – never committed
```

Building the Setup.exe: install [Inno Setup 6](https://jrsoftware.org/isdl.php) and run `setup\build_setup.ps1 -Version x.y.z`.

---

## Deutsch (Kurzfassung)

Lokaler Web-Manager für Gameserver unter Windows (ARK, Minecraft, Palworld, 7 Days to Die, FS25, Subnautica/Nitrox). Installation über die **Setup.exe** aus den Releases oder `install.ps1` (PowerShell als Administrator). Die Oberfläche gibt es auf Deutsch und Englisch, umschaltbar oben rechts. Dieses Repository ist die kostenlose Version, mit der alle Spiele voll verwaltet werden. Die Pro-Version (Discord-Benachrichtigungen, Root-Neustart, Mod-Suche, mehrere Benutzer) gibt es mit Lizenz über unseren Discord-Server. Für FS25 lädst du den Dedicated Server mit deiner Lizenz selbst bei Giants herunter. Zugriff von außen richtest du selbst ein.
