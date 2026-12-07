import SwiftUI

/// "More" tab: Pro, administration, account, app settings.
struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var store: Store
    @State private var confirmLogout = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Pro") {
                    if store.isPro {
                        Label(L("Pro is active", "Pro ist aktiv"), systemImage: "checkmark.seal.fill").foregroundStyle(Brand.gold)
                    } else {
                        NavigationLink {
                            PaywallView().navigationTitle("Pro")
                        } label: {
                            HStack { Text(L("Unlock Pro", "Pro freischalten")); Spacer(); ProBadge() }
                        }
                    }
                    Button(L("Restore purchases", "Käufe wiederherstellen")) { Task { await store.restore() } }
                        .disabled(store.busy)
                    #if DEBUG
                    Toggle(L("Test Pro (developer)", "Pro testen (Entwickler)"), isOn: $store.debugPro)
                    #endif
                }

                if model.permissions.isAdmin || (model.permissions.canControl && model.permissions.has("ark")) {
                    Section {
                        if model.permissions.canControl && model.permissions.has("ark") {
                            adminLink(L("All ARK servers", "Alle ARK-Server"), "square.stack.3d.up") { AllServersView() }
                        }
                        if model.permissions.isAdmin {
                            adminLink(L("Users", "Benutzer"), "person.3") { UsersView() }
                            adminLink(L("Root restart", "Root-Neustart"), "power") { RootRestartView() }
                        }
                    } header: {
                        HStack { Text(L("Administration", "Verwaltung")); if !store.isPro { Spacer(); ProBadge() } }
                    }
                }

                Section(L("Account", "Konto")) {
                    LabeledContent(L("Server", "Server"), value: model.serverURL)
                    LabeledContent(L("User", "Benutzer"), value: model.userName)
                    NavigationLink(L("Change password", "Passwort ändern")) { PasswordView() }
                    Toggle(L("Unlock with Face ID", "Mit Face ID entsperren"), isOn: $model.useFaceID)
                    Button(L("Sign out", "Abmelden"), role: .destructive) { confirmLogout = true }
                }

                Section {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–")
                    LabeledContent(L("Interface", "Schnittstelle"), value: model.backend.api > 0 ? "v\(model.backend.api)" : L("old (please update)", "alt (bitte aktualisieren)"))
                    Link("GitHub", destination: URL(string: "https://github.com/lucal2211/Nightwish-Servermanager")!)
                } footer: { Text("Nightwish Servermanager · by Lucania") }
            }
            .navigationTitle(L("More", "Mehr"))
            .confirmationDialog(L("Sign out and remove the stored password?", "Abmelden und gespeichertes Passwort entfernen?"), isPresented: $confirmLogout, titleVisibility: .visible) {
                Button(L("Sign out", "Abmelden"), role: .destructive) { Task { await model.signOut() } }
            }
            .alert(store.errorText ?? "", isPresented: Binding(get: { store.errorText != nil }, set: { if !$0 { store.errorText = nil } })) { Button("OK") {} }
        }
    }

    private func adminLink<D: View>(_ title: String, _ icon: String, @ViewBuilder _ destination: @escaping () -> D) -> some View {
        NavigationLink {
            ProGate(feature: title) { destination() }
        } label: {
            Label(title, systemImage: icon)
        }
    }
}
