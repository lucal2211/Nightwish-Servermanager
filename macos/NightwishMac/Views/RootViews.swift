import SwiftUI

struct MacRootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Group {
            if !model.signedIn {
                MacLoginView()
            } else if model.locked {
                MacLockView()
            } else {
                MainView()
            }
        }
        .task { if model.signedIn && !model.locked { await model.refresh(); model.startAutoRefresh() } }
    }
}

/// Sign-in window content: Mac-style form with labels on the left.
struct MacLoginView: View {
    @EnvironmentObject var model: AppModel
    @State private var url = ""
    @State private var user = ""
    @State private var password = ""
    @State private var code = ""
    @FocusState private var codeFocused: Bool

    private var canSubmit: Bool {
        !url.isEmpty && !user.isEmpty && !password.isEmpty && !model.loading && (!model.needsCode || code.count == 6)
    }

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 8) {
                Image("Logo").resizable().scaledToFit().frame(width: 96, height: 96).clipShape(Circle())
                    .shadow(radius: 4, y: 2)
                Text("Nightwish Servermanager").font(.title.weight(.semibold))
                Text(L("Sign in to your Servermanager.", "Melde dich bei deinem Servermanager an.")).foregroundStyle(.secondary)
            }

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 12) {
                GridRow {
                    Text(L("Server:", "Server:")).gridColumnAlignment(.trailing)
                    TextField("", text: $url, prompt: Text("https://example.com"))
                }
                GridRow {
                    Text(L("Username:", "Benutzername:"))
                    TextField("", text: $user).textContentType(.username)
                }
                GridRow {
                    Text(L("Password:", "Passwort:"))
                    SecureField("", text: $password).textContentType(.password)
                }
                if model.needsCode {
                    GridRow {
                        Text(L("Code:", "Code:"))
                        TextField("", text: $code, prompt: Text(L("6 digits from your authenticator app", "6 Ziffern aus der Authenticator-App")))
                            .textContentType(.oneTimeCode)
                            .font(.body.monospacedDigit())
                            .focused($codeFocused)
                            .onChange(of: code) { _, v in
                                code = String(v.filter(\.isNumber).prefix(6))
                                if code.count == 6 && !model.loading { submit() }
                            }
                    }
                }
            }
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .frame(width: 420)

            if let e = model.lastError {
                Label(e, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .frame(maxWidth: 420)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                if model.loading { ProgressView().controlSize(.small) }
                Button(L("Sign in", "Anmelden")) { submit() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSubmit)
            }

            Text(L("The address under which your Servermanager is reachable via HTTPS. The password is stored in your Mac's keychain.",
                   "Die Adresse, unter der dein Servermanager per HTTPS erreichbar ist. Das Passwort wird im Schlüsselbund deines Macs gespeichert."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(width: 420)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        .onAppear {
            if url.isEmpty { url = model.serverURL }
            if user.isEmpty { user = model.userName }
            if password.isEmpty && model.needsCode { password = model.storedPassword }
            if model.needsCode { codeFocused = true }
        }
        .onChange(of: model.needsCode) { _, on in if on { code = ""; codeFocused = true } }
        .onChange(of: user) { _, _ in if model.needsCode && user != model.userName { model.needsCode = false } }
    }

    private func submit() {
        guard canSubmit else { return }
        Task {
            await model.signIn(url: url, user: user, password: password, code: code)
            if model.needsCode && model.lastError != nil { code = "" }
        }
    }
}

/// Shown while the app is locked (Touch ID or the Mac's password).
struct MacLockView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(.secondary)
            Text(L("Nightwish Servermanager is locked", "Nightwish Servermanager ist gesperrt")).font(.title2.weight(.semibold))
            Button { Task { await model.unlock() } } label: {
                Label(L("Unlock with Touch ID", "Mit Touch ID entsperren"), systemImage: "touchid")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await model.unlock() }
    }
}

/// Signed in: sidebar on the left, the chosen page on the right (like the web interface).
struct MainView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: Navigator

    var body: some View {
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 320)
        } detail: {
            NavigationStack(path: $nav.path) {
                page
                    .navigationDestination(for: ServerRoute.self) { r in MacServerDetail(serverID: r.id) }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var page: some View {
        switch nav.section ?? .dashboard {
        case .dashboard: DashboardView()
        case .game(let g): ServerTable(game: g)
        case .arkHistory: HistoryView()
        case .arkPlayers: MacPlayersView()
        case .arkMessage: BroadcastView()
        case .arkManage: ArkManageView()
        case .users: ProGate(feature: L("Users", "Benutzer")) { UsersView() }
        case .rootRestart: ProGate(feature: L("Root restart", "Root-Neustart")) { RootRestartView() }
        case .maintenance: MaintenanceView()
        case .weeklyReport: WeeklyReportView()
        case .updates: UpdateView()
        case .apiKeys: ApiKeysView()
        }
    }
}

struct Sidebar: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: Navigator

    var body: some View {
        let perm = model.permissions
        List(selection: $nav.section) {
            Label("Dashboard", systemImage: "gauge.with.dots.needle.67percent")
                .tag(SidebarItem.dashboard)

            if model.games.contains("ark") {
                Section("ARK: Survival Ascended") {
                    gameRow("ark", title: L("Overview", "Übersicht"))
                    Label(L("History", "Verlauf"), systemImage: "chart.xyaxis.line").tag(SidebarItem.arkHistory)
                    if perm.canSeePlayers("ark") {
                        Label(L("Players", "Spieler"), systemImage: "person.2").tag(SidebarItem.arkPlayers)
                    }
                    if perm.canMessage("ark") {
                        Label(L("Send message", "Nachricht senden"), systemImage: "megaphone").tag(SidebarItem.arkMessage)
                    }
                    if perm.canManage("ark") {
                        Label(L("Management", "Verwaltung"), systemImage: "slider.horizontal.3").tag(SidebarItem.arkManage)
                    }
                }
            }

            let others = model.games.filter { $0 != "ark" }
            if !others.isEmpty {
                Section(L("Games", "Spiele")) {
                    ForEach(others, id: \.self) { g in gameRow(g, title: Games.title(g)) }
                }
            }

            if perm.isAdmin {
                Section("Admin") {
                    adminRow(L("Users", "Benutzer"), "person.3", .users)
                    adminRow(L("Root restart", "Root-Neustart"), "power", .rootRestart)
                    if model.backend.supports("wartung") {
                        Label(L("Maintenance & RAM", "Wartung & RAM"), systemImage: "wrench.adjustable").tag(SidebarItem.maintenance)
                    }
                    if model.backend.supports("wochenbericht") {
                        Label(L("Weekly report", "Wochenbericht"), systemImage: "calendar.badge.clock").tag(SidebarItem.weeklyReport)
                    }
                }
            }
            Section("App") {
                Label(L("Updates", "Updates"), systemImage: "arrow.down.circle").tag(SidebarItem.updates)
                if model.backend.supports("api") {
                    Label(L("API keys", "API-Schlüssel"), systemImage: "key").tag(SidebarItem.apiKeys)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) { AccountFooter() }
    }

    /// Game entry with the number of servers online as badge.
    private func gameRow(_ g: String, title: String) -> some View {
        let list = model.servers.filter { $0.game == g }
        let online = list.filter(\.online).count
        return Label(title, systemImage: Games.icon(g))
            .badge(list.isEmpty ? 0 : online)
            .help(L("\(online) of \(list.count) servers online", "\(online) von \(list.count) Servern online"))
            .tag(SidebarItem.game(g))
    }

    private func adminRow(_ title: String, _ icon: String, _ item: SidebarItem) -> some View {
        HStack {
            Label(title, systemImage: icon)
            if !model.backend.pro { Spacer(); ProBadge() }
        }
        .tag(item)
    }
}

/// Bottom of the sidebar: who is signed in where, and when the data was loaded.
struct AccountFooter: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(model.lastError == nil ? Color.green : Color.orange).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.userName).font(.callout.weight(.medium))
                Text(URL(string: model.serverURL)?.host ?? model.serverURL)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if model.loading {
                ProgressView().controlSize(.mini)
            } else if let t = model.lastUpdate {
                Text(t.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .help(model.lastError ?? L("Connected", "Verbunden"))
    }
}
