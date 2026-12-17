# Developer ID signing for the Mac app

Without these steps the DMG is signed ad hoc: macOS shows "unidentified developer" and the app has to be opened with right-click → Open. With a Developer ID signature and notarization it opens normally.

The workflow `.github/workflows/macos.yml` signs and notarizes automatically as soon as the secrets below exist. Nothing else has to change.

## 1. Apple Developer Program

Join at https://developer.apple.com/programs/ (99 USD per year). Note the **Team ID** (Account → Membership details).

## 2. Developer ID Application certificate

On a Mac: Xcode → Settings → Accounts → your Apple ID → Manage Certificates → **+** → *Developer ID Application*.
Then in the Keychain Access app: right-click the certificate "Developer ID Application: …" → Export → `.p12` with a password.

Convert it to text for GitHub: `base64 -i cert.p12 | pbcopy`

## 3. API key for notarization

App Store Connect → Users and Access → Integrations → App Store Connect API → **+**, role *Developer*.
Download `AuthKey_XXXX.p8` (only possible once). Note the **Key ID** and the **Issuer ID** shown above the list.

## 4. GitHub secrets

Repository → Settings → Secrets and variables → Actions → New repository secret:

| Secret | Value |
|---|---|
| `MAC_CERT_P12` | the base64 text from step 2 |
| `MAC_CERT_PASSWORD` | the password of the .p12 |
| `APPLE_TEAM_ID` | Team ID from step 1 |
| `APPLE_API_KEY_P8` | the whole content of the .p8 file, including the BEGIN/END lines |
| `APPLE_API_KEY_ID` | Key ID from step 3 |
| `APPLE_API_ISSUER` | Issuer ID from step 3 |

Then start the workflow again (Actions → macOS app → Run workflow) or publish the next release. The run summary says "Developer ID signed and notarized".
