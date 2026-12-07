# Nightwish Servermanager – iPhone & iPad app

A native SwiftUI app for the Nightwish Servermanager, for iPhone and iPad. The app is being rebuilt step by step into a fully native manager; the web view goes away once every page is native.

- **Free:** every server of every enabled game with status, players, version/update state and uptime; start, stop (with player warning) and restart
- **Pro (in-app purchase):** server detail pages (players, console, backups, settings, mods, files), dashboard, user management, push notifications; until those pages are native, Pro also unlocks the full web manager inside the app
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
    Store/                 Pro unlock (StoreKit 2)
    Views/                 screens
  StoreKit/Products.storekit   test products for running from Xcode (no Apple account needed)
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

## Testing the Pro purchase

When the app is started from Xcode, purchases use `StoreKit/Products.storekit` (scheme → Run → Options → StoreKit Configuration). Nothing is charged. In Xcode, *Debug → StoreKit → Manage Transactions* shows and deletes test purchases, so you can test the free version again.
If the scheme does not find the file, pick `ios/StoreKit/Products.storekit` there by hand.

Product IDs: `de.lucania.nightwish.pro.monthly`, `de.lucania.nightwish.pro.yearly` (subscription group "Pro"), `de.lucania.nightwish.pro.lifetime` (one-time). The prices in the test file are placeholders; real prices are set in App Store Connect.

## Planned

- Native pages for players, console, backups, settings, dashboard, mods, files, users
- Push notifications (server crashed, update available, players online) – requires an Apple Developer account for APNs.
