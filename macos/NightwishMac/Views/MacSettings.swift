import AppKit
import SwiftUI

/// App settings (⌘,): general, account, about.
struct MacSettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label(L("General", "Allgemein"), systemImage: "gearshape") }
            AccountSettings().tabItem { Label(L("Account", "Konto"), systemImage: "person.crop.circle") }
            AboutSettings().tabItem { Label(L("About", "Info"), systemImage: "info.circle") }
        }
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct GeneralSettings: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var watcher: ServerWatcher
    @AppStorage("showMenuBarIcon") private var showMenuBarIcon = true
    @AppStorage("notifyServerDown") private var notifyDown = true

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $showMenuBarIcon) {
                    Text(L("Show in the menu bar", "In der Menüleiste anzeigen"))
                    Text(L("Status of all servers and start/stop, also when the window is closed.",
                           "Status aller Server und Start/Stopp, auch wenn das Fenster geschlossen ist.")).foregroundStyle(.secondary)
                }
                Toggle(isOn: $notifyDown) {
                    Text(L("Notify when a server goes down", "Mitteilung, wenn ein Server ausfällt"))
                    Text(L("Only for servers that stop without being stopped by someone.",
                           "Nur für Server, die ausgehen, ohne dass jemand sie gestoppt hat.")).foregroundStyle(.secondary)
                }
                .onChange(of: notifyDown) { _, on in if on { watcher.requestPermission() } }
            }
            Section {
                Toggle(isOn: $model.useFaceID) {
                    Text(L("Lock with Touch ID", "Mit Touch ID sperren"))
                    Text(L("Asks for Touch ID or your Mac password when the app starts. Lock now with ⌃⌘L.",
                           "Fragt beim Start nach Touch ID oder deinem Mac-Passwort. Sofort sperren mit ⌃⌘L.")).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct AccountSettings: View {
    @EnvironmentObject var model: AppModel
    @State private var confirmLogout = false
    @State private var changePassword = false

    var body: some View {
        Form {
            if model.signedIn {
                Section {
                    LabeledContent(L("Servermanager", "Servermanager"), value: model.serverURL)
                    LabeledContent(L("User", "Benutzer"), value: model.userName)
                    LabeledContent(L("Role", "Rolle"), value: model.permissions.isAdmin ? "Admin" : rightsSummary(Array(model.permissions.rights.filter { $0.contains(":") || Games.order.contains($0) })))
                }
                Section {
                    HStack {
                        Button(L("Change password…", "Passwort ändern …")) { changePassword = true }
                        Spacer()
                        Button(L("Sign out…", "Abmelden …"), role: .destructive) { confirmLogout = true }
                    }
                }
            } else {
                Text(L("Not signed in.", "Nicht angemeldet.")).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $changePassword) {
            NavigationStack {
                PasswordView()
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("Done", "Fertig")) { changePassword = false } } }
            }
            .frame(width: 440, height: 300)
        }
        .confirmationDialog(L("Sign out and remove the stored password?", "Abmelden und gespeichertes Passwort entfernen?"), isPresented: $confirmLogout, titleVisibility: .visible) {
            Button(L("Sign out", "Abmelden"), role: .destructive) { Task { await model.signOut() } }
        }
    }
}

private struct AboutSettings: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nightwish Servermanager").font(.title3.weight(.semibold))
                        Text(L("Version \(appVersion) for Mac", "Version \(appVersion) für Mac")).foregroundStyle(.secondary)
                    }
                }
            }
            Section(L("Connected Servermanager", "Verbundener Servermanager")) {
                LabeledContent("Edition", value: model.backend.pro ? "Pro" : (model.backend.edition == "pro" ? "Pro" : "Free"))
                if model.backend.pro, let until = model.backend.proBis {
                    LabeledContent(L("License checked until", "Lizenz geprüft bis"), value: until.formatted(date: .abbreviated, time: .omitted))
                }
                LabeledContent(L("Interface", "Schnittstelle"), value: model.backend.api > 0 ? "v\(model.backend.api)" : L("old (please update)", "alt (bitte aktualisieren)"))
            }
            Section {
                Link("GitHub", destination: URL(string: "https://github.com/lucal2211/Nightwish-Servermanager")!)
            } footer: {
                Text("Nightwish Servermanager · by Lucania")
            }
        }
        .formStyle(.grouped)
    }

    private var appVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–" }
}
