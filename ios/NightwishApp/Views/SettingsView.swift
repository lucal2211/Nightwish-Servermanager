import SwiftUI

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
                Section(L("Server", "Server")) {
                    LabeledContent(L("Address", "Adresse"), value: model.serverURL)
                    LabeledContent(L("User", "Benutzer"), value: model.userName)
                    LabeledContent(L("Interface", "Schnittstelle"), value: model.backend.api > 0 ? "v\(model.backend.api)" : L("old (please update)", "alt (bitte aktualisieren)"))
                }
                Section {
                    Toggle(L("Unlock with Face ID", "Mit Face ID entsperren"), isOn: $model.useFaceID)
                } footer: {
                    Text(L("When enabled, the app locks itself when it goes to the background.", "Ist das an, sperrt sich die App, sobald sie in den Hintergrund geht."))
                }
                Section {
                    Button(L("Sign out", "Abmelden"), role: .destructive) { confirmLogout = true }
                }
                Section {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–")
                    Link("GitHub", destination: URL(string: "https://github.com/lucal2211/Nightwish-Servermanager")!)
                } footer: { Text("Nightwish Servermanager · by Lucania") }
            }
            .navigationTitle(L("Settings", "Einstellungen"))
            .confirmationDialog(L("Sign out and remove the stored password?", "Abmelden und gespeichertes Passwort entfernen?"), isPresented: $confirmLogout, titleVisibility: .visible) {
                Button(L("Sign out", "Abmelden"), role: .destructive) { Task { await model.signOut() } }
            }
            .alert(store.errorText ?? "", isPresented: Binding(get: { store.errorText != nil }, set: { if !$0 { store.errorText = nil } })) { Button("OK") {} }
        }
    }
}
