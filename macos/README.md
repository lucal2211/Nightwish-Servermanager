# Nightwish Servermanager – Mac app

A native Mac app for the Nightwish Servermanager, written in SwiftUI (no web view).
The layout follows the web interface, and the controls are standard macOS controls.

- **Sidebar like the web interface:** Dashboard; ARK with Overview, History, Players, Send message and Management; one entry per enabled game; Admin with users and root restart. The badge on each game shows how many of its servers are online.
- **Server lists as tables:** sortable columns, multiple selection, right-click menu, double-click opens the server. Start, restart and stop are in the toolbar, with the player warning.
- **Server page:** an overview with all actions (save, backup, update, update check, destroy wild dinos, kill), and tabs in the toolbar for Players, Console, Backups, Settings, Mods, Files and Logs. Which tabs appear depends on the game and on your rights.
- **Players:** a table of every ARK player. Select one to see their sessions in the inspector.
- **Menu bar icon:** shows the status of every server and has start, stop and restart, even when the window is closed.
- **Notifications** when a server goes down although the Servermanager should keep it running.
- **Touch ID lock** (optional). The password is stored in the keychain. The app signs in again by itself when the session expires.
- **Keyboard shortcuts:** ⌘R refresh, ⌘1 to ⌘9 switch between sections, ⇧⌘P players, ⇧⌘M message, ⌃⌘L lock, ⌘, settings.
- English and German (follows the system language). Light and dark mode.
- Pro features (users, root restart) follow the license of the connected Servermanager, as in the iPhone app.

Requirements: macOS 14 Sonoma or newer, and a Servermanager reachable via **HTTPS**.

## Install

1. Download `NightwishServermanager-macOS.dmg` from the [latest release](https://github.com/lucal2211/Nightwish-Servermanager/releases/latest).
2. Open it and drag **Nightwish Servermanager** into **Applications**.
3. The first time you open it, macOS warns you because the app is not notarized by Apple.
   - **macOS 15 or newer:** open the app once, then go to *System Settings → Privacy & Security* and click **Open Anyway** next to "Nightwish Servermanager".
   - **macOS 14:** right-click the app and choose **Open**, then **Open** again.

After that, it opens normally.

## Build it yourself

1. Open `macos/NightwishMac.xcodeproj` in **Xcode 16 or newer**.
2. Choose the scheme **NightwishMac** and **My Mac**, then press **Run** (▶).

No Apple account is needed. The project is set to *Sign to Run Locally*.

## Project layout

```
macos/
  NightwishMac/            Mac-only code: app, window, sidebar, tables, menu bar, settings
  NightwishMac.xcodeproj   also compiles ../ios/NightwishApp/Core and ../ios/NightwishApp/Shared
ios/NightwishApp/
  Core/                    API client, models, keychain, app state (iPhone, iPad and Mac)
  Shared/                  screens used by both apps (console, backups, mods, files, logs, users …)
```

Every push that touches these folders is built on GitHub (Actions → "macOS app"). The DMG of each run can be downloaded from the run's page. For release tags, the DMG is attached to the release.
