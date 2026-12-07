import SwiftUI
import WebKit

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Group {
            if !model.signedIn {
                LoginView()
            } else if model.locked {
                LockView()
            } else {
                TabView {
                    ServersView()
                        .tabItem { Label(L("Servers", "Server"), systemImage: "server.rack") }
                    ManagerWebView()
                        .tabItem { Label("Manager", systemImage: "globe") }
                    SettingsView()
                        .tabItem { Label(L("Settings", "Einstellungen"), systemImage: "gearshape") }
                }
            }
        }
        .task { if model.signedIn && !model.locked { await model.refresh(); model.startAutoRefresh() } }
    }
}

// MARK: - Login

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
                    TextField(L("Username", "Benutzername"), text: $user)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField(L("Password", "Passwort"), text: $password)
                } footer: {
                    Text(L("Use the address under which your server manager is reachable via HTTPS. The password is stored in the iPhone keychain.",
                           "Die Adresse, unter der dein Servermanager per HTTPS erreichbar ist. Das Passwort wird im Schlüsselbund des iPhones gespeichert."))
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

// MARK: - Servers (native view)

struct ServersView: View {
    @EnvironmentObject var model: AppModel
    @State private var pending: GameServer?
    @State private var pendingAction = ""
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List {
                if let e = model.lastError {
                    Section { Label(e, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }
                Section {
                    HStack {
                        stat(L("Online", "Online"), "\(model.servers.filter(\.online).count) / \(model.servers.count)")
                        Spacer()
                        stat(L("Players", "Spieler"), "\(model.servers.reduce(0) { $0 + $1.players })")
                        Spacer()
                        stat(L("Updated", "Stand"), model.lastUpdate.map { $0.formatted(date: .omitted, time: .shortened) } ?? "–")
                    }
                }
                ForEach(model.games, id: \.self) { g in
                    let list = model.servers.filter { $0.game == g }
                    if !list.isEmpty {
                        Section(Games.title(g)) {
                            ForEach(list) { s in row(s) }
                        }
                    }
                }
            }
            .refreshable { await model.refresh() }
            .navigationTitle(L("Servers", "Server"))
            .confirmationDialog(dialogTitle, isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible) {
                if let s = pending {
                    if pendingAction == "start" {
                        Button(L("Start", "Starten")) { run(s, "start", 0) }
                    } else {
                        ForEach(s.players > 0 ? [5, 15, 0] : [0, 5], id: \.self) { m in
                            Button(m == 0 ? L("Now, without warning", "Sofort, ohne Warnung") : L("Warn players \(m) min before", "Spieler \(m) min vorher warnen"),
                                   role: m == 0 && s.players > 0 ? .destructive : nil) { run(s, pendingAction, m) }
                        }
                    }
                }
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") {} }
        }
    }

    private var dialogTitle: String {
        guard let s = pending else { return "" }
        switch pendingAction {
        case "start": return L("Start \(s.name)?", "\(s.name) starten?")
        case "restart": return L("Restart \(s.name)", "\(s.name) neu starten") + (s.players > 0 ? L(" – \(s.players) players online", " – \(s.players) Spieler online") : "")
        default: return L("Stop \(s.name)", "\(s.name) stoppen") + (s.players > 0 ? L(" – \(s.players) players online", " – \(s.players) Spieler online") : "")
        }
    }

    private func run(_ s: GameServer, _ action: String, _ minutes: Int) {
        pending = nil
        Task { message = await model.control(s, action: action, warnMinutes: minutes) }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.headline)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func row(_ s: GameServer) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(color(s)).frame(width: 10, height: 10).padding(.top, 6)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(s.name).font(.body.weight(.semibold))
                    Spacer()
                    if !s.version.isEmpty && s.online { Text("v\(s.version)").font(.caption).foregroundStyle(.secondary) }
                    if s.updateStatus == "update" { Text(L("Update", "Update")).font(.caption.bold()).foregroundStyle(.orange) }
                    if s.updateStatus == "neustart" { Text(L("Restart needed", "Neustart nötig")).font(.caption.bold()).foregroundStyle(.orange) }
                }
                Text(subtitle(s)).font(.caption).foregroundStyle(.secondary)
                if model.canControl {
                    HStack(spacing: 8) {
                        if s.online {
                            Button(L("Stop", "Stoppen"), role: .destructive) { pendingAction = "stop"; pending = s }
                            Button(L("Restart", "Neustart")) { pendingAction = "restart"; pending = s }
                        } else if s.phase.isEmpty {
                            Button(L("Start", "Starten")) { pendingAction = "start"; pending = s }
                        }
                    }
                    .buttonStyle(.bordered).controlSize(.small).padding(.top, 4)
                    .disabled(!s.phase.isEmpty)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func subtitle(_ s: GameServer) -> String {
        var parts: [String] = []
        if !s.phase.isEmpty { parts.append(s.phase == "startet" ? L("starting…", "startet …") : L("stopping…", "stoppt …")) }
        if s.online { parts.append("\(s.players)\(s.maxPlayers.map { " / \($0)" } ?? "") " + L("players", "Spieler")) } else if s.phase.isEmpty { parts.append(L("offline", "aus")) }
        if !s.detail.isEmpty { parts.append(s.detail) }
        let up = uptimeText(s.uptimeSince); if !up.isEmpty { parts.append(up) }
        return parts.joined(separator: " · ")
    }

    private func color(_ s: GameServer) -> Color {
        if !s.phase.isEmpty { return .orange }
        if !s.online { return .red }
        return s.responding ? .green : .orange
    }
}

// MARK: - Full web interface inside the app

struct ManagerWebView: View {
    @EnvironmentObject var model: AppModel
    @State private var reloadToken = UUID()

    var body: some View {
        NavigationStack {
            Group {
                if let api = model.api {
                    WebView(url: api.baseURL, cookies: api.cookies).id(reloadToken)
                } else {
                    Text(L("Not signed in", "Nicht angemeldet"))
                }
            }
            .navigationTitle("Manager")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button { reloadToken = UUID() } label: { Image(systemName: "arrow.clockwise") } }
        }
    }
}

struct WebView: UIViewRepresentable {
    let url: URL
    let cookies: [HTTPCookie]

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: config)
        view.allowsBackForwardNavigationGestures = true
        view.isOpaque = false
        view.backgroundColor = UIColor(Brand.background)
        // hand the app's session cookie to the web view, then load the manager
        let store = config.websiteDataStore.httpCookieStore
        let group = DispatchGroup()
        for c in cookies { group.enter(); store.setCookie(c) { group.leave() } }
        group.notify(queue: .main) { view.load(URLRequest(url: url)) }
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirmLogout = false

    var body: some View {
        NavigationStack {
            Form {
                Section(L("Server", "Server")) {
                    LabeledContent(L("Address", "Adresse"), value: model.serverURL)
                    LabeledContent(L("User", "Benutzer"), value: model.userName)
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
        }
    }
}
