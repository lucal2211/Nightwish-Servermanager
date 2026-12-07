# Nightwish Servermanager – iPhone & iPad app

A fully native SwiftUI app for the Nightwish Servermanager, for iPhone and iPad (no web view).

- The app is free and sells nothing (no in-app purchase).
- **Everything the user's rights allow:** every server of every enabled game with status, players, version/update state and uptime; start, stop (with player warning) and restart; per server: players (kick, ban, ops, whitelist, chat message), live console with commands, backups (create, restore, delete), settings (ARK profile and INI files, game config files, schedule), mods, files, logs, save/backup/update/kill; overview with CPU/RAM/drives and player history; player list with sessions; all ARK servers at once
- **Pro, only when the connected Servermanager has a Pro license** (read from the public `api/info`, fields `pro`, `proBis`, `edition`): users (multiuser), root restart, Modrinth mod search. The app never links to the purchase page (App Store guideline 3.1.3).
- **iPad:** sidebar layout, all orientations, Split View
- Face ID lock, password in the keychain, signs in again by itself when the session expires
- English and German (follows the device language)

Requirements: iOS 17 or newer, a Mac with **Xcode 16 or newer** (Xcode 26 for App Store uploads), and a server manager reachable via **HTTPS**.

## Project layout

```
ios/
  NightwishApp/            all sources; new files in here are picked up by Xcode automatically
    App/                   app entry, colours, DE/EN helper
    Core/                  API client, models, keychain, app state
    Views/                 screens
  NightwishApp.xcodeproj
```

Every push that touches `ios/` is built on GitHub (Actions → "iOS build"), so compile errors show up without a Mac.

## Install on your iPhone or iPad (free Apple ID)

1. Pull the repository on your Mac.
2. Open `ios/NightwishApp.xcodeproj` in Xcode.
3. Select the project → target **NightwishApp** → **Signing & Capabilities** → choose your **Team** (your Apple ID; add it under *Xcode → Settings → Accounts* if needed).
   If Xcode complains about the bundle identifier, change `de.lucania.nightwish-servermanager` to something unique.
4. Connect the device via USB, enable **Developer Mode** on it (*Settings → Privacy & Security → Developer Mode*), select it as run destination and press **Run** (▶).
5. On the device: *Settings → General → VPN & Device Management* → trust your developer certificate.

With a free Apple ID the app has to be re-installed from Xcode every 7 days. With a paid Apple Developer account it can be distributed via TestFlight and stays installed.

## Testing Pro

Pro follows the license of the Servermanager the app is connected to. Sign in to a Servermanager with a Pro license (or the owner's release), and *More → Servermanager* shows whether Pro is enabled.

## Planned

- Push notifications (server crashed, update available, players online) – requires an Apple Developer account for APNs.
