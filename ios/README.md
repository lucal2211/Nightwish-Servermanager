# Nightwish Servermanager – iPhone app

A native SwiftUI companion app for the Nightwish Servermanager.

- **Servers tab:** every server of every enabled game with status, players, version/update state and uptime; start, stop (with player warning) and restart
- **Manager tab:** the full web interface inside the app, signed in automatically
- **Settings:** Face ID lock, sign out
- Password stored in the iPhone keychain; the app signs in again by itself when the session expires
- English and German (follows the iPhone language)

Requirements: iOS 16 or newer, a Mac with Xcode 15 or newer, and a server manager reachable from the phone via **HTTPS** (e.g. through your own reverse proxy).

## Install on your iPhone (free Apple ID)

1. Copy the `ios` folder to your Mac (or clone the repository there).
2. Open `ios/NightwishApp.xcodeproj` in Xcode.
3. Select the project → target **NightwishApp** → **Signing & Capabilities** → choose your **Team** (your Apple ID; add it under *Xcode → Settings → Accounts* if needed).
   If Xcode complains about the bundle identifier, change `de.lucania.nightwish-servermanager` to something unique.
4. Connect your iPhone via USB, enable **Developer Mode** on the phone (*Settings → Privacy & Security → Developer Mode*), select the phone as run destination and press **Run** (▶).
5. On the phone: *Settings → General → VPN & Device Management* → trust your developer certificate.

With a free Apple ID the app has to be re-installed from Xcode every 7 days. With a paid Apple Developer account it can be distributed via TestFlight and stays installed.

## Planned

- Push notifications (server crashed, update available, players online) – requires an Apple Developer account for APNs.
