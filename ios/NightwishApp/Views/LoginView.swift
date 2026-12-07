import SwiftUI

struct LoginView: View {
    @EnvironmentObject var model: AppModel
    @State private var url = ""
    @State private var user = ""
    @State private var password = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        VStack(spacing: 6) {
                            Image("Logo").resizable().scaledToFit().frame(width: 96, height: 96).clipShape(Circle())
                            Text("Nightwish Servermanager").font(.headline)
                        }
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
                Section {
                    TextField(L("Server address, e.g. https://example.com", "Server-Adresse, z. B. https://example.com"), text: $url)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .textContentType(.URL)
                    TextField(L("Username", "Benutzername"), text: $user)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .textContentType(.username)
                    SecureField(L("Password", "Passwort"), text: $password)
                        .textContentType(.password)
                } footer: {
                    Text(L("Use the address under which your server manager is reachable via HTTPS. The password is stored in the device keychain.",
                           "Die Adresse, unter der dein Servermanager per HTTPS erreichbar ist. Das Passwort wird im Schlüsselbund des Geräts gespeichert."))
                }
                if let e = model.lastError {
                    Section { Text(e).foregroundStyle(.red) }
                }
                Section {
                    Button {
                        Task { await model.signIn(url: url, user: user, password: password) }
                    } label: {
                        HStack { Spacer(); if model.loading { ProgressView() } else { Text(L("Sign in", "Anmelden")).bold() }; Spacer() }
                    }
                    .disabled(url.isEmpty || user.isEmpty || password.isEmpty || model.loading)
                }
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .navigationTitle(L("Sign in", "Anmelden"))
            .onAppear { if url.isEmpty { url = model.serverURL }; if user.isEmpty { user = model.userName } }
        }
    }
}

struct LockView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 20) {
            Image("Logo").resizable().scaledToFit().frame(width: 120, height: 120).clipShape(Circle())
            Text("Nightwish Servermanager").font(.title3.bold())
            Button { Task { await model.unlock() } } label: {
                Label(L("Unlock", "Entsperren"), systemImage: "faceid").padding(.horizontal, 24).padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Brand.background.ignoresSafeArea())
        .task { await model.unlock() }
    }
}
