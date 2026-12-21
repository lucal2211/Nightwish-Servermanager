import SwiftUI

/// "More" tab: license, administration, account, app settings.
struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirmLogout = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if model.backend.pro {
                        Label(L("Pro is enabled", "Pro ist freigeschaltet"), systemImage: "checkmark.seal.fill").foregroundStyle(Brand.gold)
                        if let until = model.backend.proBis {
                            LabeledContent(L("License checked until", "Lizenz geprüft bis"), value: until.formatted(date: .abbreviated, time: .omitted))
                        }
                    } else {
                        LabeledContent(L("Edition", "Edition"), value: model.backend.edition == "pro" ? "Pro" : "Free")
                    }
                } header: {
                    Text("Servermanager")
                } footer: {
                    if !model.backend.pro {
                        Text(L("Root restart, users and mod search are enabled by the Servermanager's license.",
                               "Root-Neustart, Benutzer und Mod-Suche werden über die Lizenz des Servermanagers freigeschaltet."))
                    }
                }
                if model.permissions.isAdmin || (model.permissions.canControl && model.permissions.has("ark")) {
                    Section {
                        if model.permissions.canControl && model.permissions.has("ark") {
                            NavigationLink { AllServersView() } label: { Label(L("All ARK servers", "Alle ARK-Server"), systemImage: "square.stack.3d.up") }
                        }
                        if model.permissions.isAdmin {
                            adminLink(L("Users", "Benutzer"), "person.3") { UsersView() }
                            adminLink(L("Root restart", "Root-Neustart"), "power") { RootRestartView() }
                            if model.backend.supports("wartung") {
                                NavigationLink { MaintenanceView() } label: { Label(L("Maintenance & RAM", "Wartung & RAM"), systemImage: "wrench.adjustable") }
                            }
                            if model.backend.supports("wochenbericht") {
                                NavigationLink { WeeklyReportView() } label: { Label(L("Weekly report", "Wochenbericht"), systemImage: "calendar.badge.clock") }
                            }
                        }
                    } header: {
                        Text(L("Administration", "Verwaltung"))
                    }
                }

                Section(L("Account", "Konto")) {
                    LabeledContent(L("Server", "Server"), value: model.serverURL)
                    LabeledContent(L("User", "Benutzer"), value: model.userName)
                    NavigationLink(L("Change password", "Passwort ändern")) { PasswordView() }
                    if model.backend.supports("api") {
                        NavigationLink { ApiKeysView() } label: { Label(L("API keys", "API-Schlüssel"), systemImage: "key") }
                    }
                    Toggle(L("Unlock with Face ID", "Mit Face ID entsperren"), isOn: $model.useFaceID)
                    Button(L("Sign out", "Abmelden"), role: .destructive) { confirmLogout = true }
                }

                Section {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–")
                    NavigationLink { UpdateView() } label: { Label(L("Updates", "Updates"), systemImage: "arrow.down.circle") }
                    LabeledContent(L("Interface", "Schnittstelle"), value: model.backend.api > 0 ? "v\(model.backend.api)" : L("old (please update)", "alt (bitte aktualisieren)"))
                    Link("GitHub", destination: URL(string: "https://github.com/lucal2211/Nightwish-Servermanager")!)
                } footer: { Text("Nightwish Servermanager · by Lucania") }
            }
            .navigationTitle(L("More", "Mehr"))
            .confirmationDialog(L("Sign out and remove the stored password?", "Abmelden und gespeichertes Passwort entfernen?"), isPresented: $confirmLogout, titleVisibility: .visible) {
                Button(L("Sign out", "Abmelden"), role: .destructive) { Task { await model.signOut() } }
            }
        }
    }

    private func adminLink<D: View>(_ title: String, _ icon: String, @ViewBuilder _ destination: @escaping () -> D) -> some View {
        NavigationLink {
            ProGate(feature: title) { destination() }
        } label: {
            HStack { Label(title, systemImage: icon); if !model.backend.pro { Spacer(); ProBadge() } }
        }
    }
}
