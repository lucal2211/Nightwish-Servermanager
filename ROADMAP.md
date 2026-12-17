# Roadmap

What is planned for the Nightwish Servermanager, in the order it is meant to ship. Dates are targets, not promises. Ideas and votes are welcome in the [issues](https://github.com/lucal2211/Nightwish-Servermanager/issues): add a 👍 to the ideas you want first.

**Guiding rule:** every new feature ships in the web interface **and** in all apps (Windows, Mac, iPhone/iPad) in the same release.

*Last updated: 17 December 2026 · current version: 1.10.0*

## Overview

| Version | Theme | Target | Status |
| --- | --- | --- | --- |
| 1.11 | Apps catch up, app updates | December 2026 | in progress |
| 1.12 | Watching the host | January 2027 | planned |
| 1.13 | Five new games | February 2027 | planned |
| 1.14 | Community features | March 2027 | planned |
| later | Bigger projects | 2027 | ideas |

---

## 1.11 – Apps catch up, app updates *(in progress)*

Everything from 1.10 also in the apps, plus a way to update the apps and the Servermanager from inside them.

| Feature | Windows | Mac | iPhone/iPad |
| --- | --- | --- | --- |
| Maintenance mode on/off with message to the players | ✓ | ✓ | ✓ |
| RAM restart limit and night window per server | ✓ | ✓ | ✓ |
| Weekly report: switch on/off, schedule, read saved reports | ✓ | ✓ | ✓ |
| History tab (player count) for every game, not only ARK | ✓ | ✓ | ✓ |
| Previous players per server (games that report names) | ✓ | ✓ | ✓ |
| "Maintenance" shown in server lists, no crash notification during maintenance | ✓ | ✓ | ✓ |
| Update the Servermanager on the server (admins) | ✓ | ✓ | ✓ |
| App update: checks GitHub, shows "new" | ✓ | ✓ | – |
| App update: download and install with one click | ✓ (silent setup, reopens) | download of the new DMG | via the App Store / TestFlight once available |

## 1.12 – Watching the host *(planned)*

The manager already watches the game servers. 1.12 also watches the machine they run on.

- **Host alerts** (free): warning in the web interface and a notification in the apps when
  - a drive drops below 10 % free space (limit adjustable),
  - RAM stays above 90 % for 10 minutes,
  - the CPU stays at 100 % for 10 minutes.

  With Pro the same alerts also go to Discord (low disk space already does today).
- **Backup check:** every new backup is opened once and its file list compared with the server folder. A broken or empty backup is reported right away instead of when you need it.
- **ARK mod updates:** detect when a CurseForge mod of an ARK server gets an update, warn the players and restart, like the Workshop auto-update for Conan Exiles and Project Zomboid.
- **Weekly report:** host alerts of the week as an extra section.

## 1.13 – Five new games *(planned)*

Each game gets the same set as the existing ones: install via SteamCMD or the official download, start/stop/restart with warnings, crash and hang detection, backups, settings, files, logs, history, maintenance mode and RAM restart.

| Game | Server software | Players / commands | Mods |
| --- | --- | --- | --- |
| Soulmask | SteamCMD (dedicated server) | RCON (kick, ban, broadcast) | Steam Workshop |
| Terraria | official server + TShock | TShock REST API (players, kick, ban, broadcast) | TShock plugins |
| Factorio | official headless server | RCON | Factorio mod portal |
| Core Keeper | SteamCMD | player count via Steam query | – |
| Arma Reforger | SteamCMD | RCON (BattlEye) | Reforger Workshop |

The apps get the new games in the same release.

## 1.14 – Community features *(planned)*

- **Welcome message:** a configurable message in the game when someone joins a server for the first time (games that report player names).
- **Server templates:** save a set-up server (settings, mods, schedule, backups) as a template and create another server from it with one click.
- **Player page:** an optional public page next to the status page where players see their own play time and last sessions, and can request whitelist access. Requests show up for the admins in the web interface and the apps.
- **Schedule calendar:** all restarts, updates, wipes and scheduled commands of all servers on one weekly calendar.

## Later – bigger projects

| Idea | What it needs |
| --- | --- |
| Push notifications on iPhone/iPad (also when the app is closed) | Apple Developer account and a small push relay |
| Signed and notarized Mac app (no "unidentified developer" warning) | Apple Developer account; the build is already prepared ([macos/SIGNING.md](macos/SIGNING.md)) |
| iPhone app in the App Store / TestFlight | Apple Developer account |
| More games by request | open an issue with the game and how its dedicated server is run |

## Done

| Version | Date | Highlights |
| --- | --- | --- |
| 1.10.0 | 17 Dec 2026 | weekly report (switchable), maintenance mode, RAM restart, history and previous players for all games |
| 1.9.0 | 17 Dec 2026 | native Windows app, app download links in the manager |
| 1.8.0 | 16 Dec 2026 | native Mac app, iPhone/iPad app improvements |
| 1.7.0 | 15 Dec 2026 | permission levels per game (view, control, manage) |
| 1.6.0 | 15 Dec 2026 | import existing servers without reinstalling |
| 1.5.0 | 15 Dec 2026 | no dependency on the ASA Dedicated Manager any more |
| 1.4.0 | 14 Dec 2026 | Valheim mods (BepInEx/Thunderstore), Rust plugins (Oxide/uMod) |
| 1.3.0 | 14 Dec 2026 | public status page with design options |
| 1.2.0–1.2.2 | 8–14 Dec 2026 | seven new games, self-update from inside the manager, ARK map Dragontopia |
| 1.0–1.1 | 7 Dec 2026 | first release: ARK, Minecraft, Palworld, FS25, 7 Days to Die, Subnautica |

The full list of changes is on the [releases page](https://github.com/lucal2211/Nightwish-Servermanager/releases).

---

## Deutsch (Kurzfassung)

Jede neue Funktion kommt im selben Release ins Webinterface **und** in alle Apps (Windows, Mac, iPhone/iPad).

- **1.11 (Dezember 2026, in Arbeit):** Wartung & RAM, Wochenbericht, Verlauf und bisherige Spieler für alle Spiele auch in den Apps. Update-Funktion: Die Windows-App aktualisiert sich selbst, die Mac-App lädt die neue Version, alle Apps können den Servermanager aktualisieren.
- **1.12 (Januar 2027):** Warnungen für den Rechner (Festplatte fast voll, RAM oder CPU dauerhaft am Limit) in Weboberfläche und Apps, mit Pro auch auf Discord. Backups werden nach dem Erstellen geprüft. Automatischer Neustart bei Updates von ARK-Mods.
- **1.13 (Februar 2027):** Soulmask, Terraria (TShock), Factorio, Core Keeper und Arma Reforger.
- **1.14 (März 2027):** Begrüßung neuer Spieler, Server-Vorlagen, Spielerseite mit Whitelist-Anfrage, Kalender aller geplanten Neustarts und Updates.
- **Später:** Push-Mitteilungen aufs iPhone, signierte Mac-App, iPhone-App im App Store. Dafür braucht es ein Apple-Entwicklerkonto.
