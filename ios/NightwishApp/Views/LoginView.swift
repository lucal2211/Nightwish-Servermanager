import SwiftUI

struct LoginView: View {
    @EnvironmentObject var model: AppModel
    @State private var url = ""
    @State private var user = ""
    @State private var password = ""
    @State private var code = ""
    @FocusState private var codeFocused: Bool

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
                if model.needsCode {
                    Section {
                        TextField(L("6-digit code", "6-stelliger Code"), text: $code)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                            .font(.title3.monospacedDigit())
                            .focused($codeFocused)
                            .onChange(of: code) { _, v in
                                code = String(v.filter(\.isNumber).prefix(6))
                                if code.count == 6 && !model.loading { submit() }
                            }
                    } header: {
                        Text(L("Two-factor sign-in", "Zwei-Faktor-Anmeldung"))
                    } footer: {
                        Text(L("Enter the code from your authenticator app.", "Gib den Code aus deiner Authenticator-App ein."))
                    }
                }
                if let e = model.lastError {
                    Section { Text(e).foregroundStyle(.red) }
                }
                Section {
                    Button {
                        submit()
                    } label: {
                        HStack { Spacer(); if model.loading { ProgressView() } else { Text(L("Sign in", "Anmelden")).bold() }; Spacer() }
                    }
                    .disabled(url.isEmpty || user.isEmpty || password.isEmpty || model.loading || (model.needsCode && code.count < 6))
                }
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .navigationTitle(L("Sign in", "Anmelden"))
            .onAppear {
                if url.isEmpty { url = model.serverURL }
                if user.isEmpty { user = model.userName }
                if password.isEmpty && model.needsCode { password = model.storedPassword }
                if model.needsCode { codeFocused = true }
            }
            .onChange(of: model.needsCode) { _, on in if on { code = ""; codeFocused = true } }
            .onChange(of: user) { _, _ in if model.needsCode && user != model.userName { model.needsCode = false } }
        }
    }

    private func submit() {
        Task {
            await model.signIn(url: url, user: user, password: password, code: code)
            if model.needsCode && model.lastError != nil { code = "" }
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
