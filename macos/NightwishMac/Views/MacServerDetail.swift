import SwiftUI

enum DetailTab: String, CaseIterable, Identifiable {
    case overview, history, players, console, backups, settings, mods, files, logs

    var id: Self { self }

    var title: String {
        switch self {
        case .overview: return L("Overview", "Übersicht")
        case .history: return L("History", "Verlauf")
        case .players: return L("Players", "Spieler")
        case .console: return L("Console", "Konsole")
        case .backups: return "Backups"
        case .settings: return L("Settings", "Einstellungen")
        case .mods: return "Mods"
        case .files: return L("Files", "Dateien")
        case .logs: return "Logs"
        }
    }
}

/// One server: overview with actions, and the management pages as tabs in the toolbar.
struct MacServerDetail: View {
    @EnvironmentObject var model: AppModel
    let serverID: String

    @State private var tab: DetailTab = .overview

    var body: some View {
        if let s = model.server(serverID) {
            let tabs = available(s)
            VStack(spacing: 0) {
                // page switcher centred above the content, like the tabs in System Settings
                if tabs.count > 1 {
                    Picker(L("Page", "Seite"), selection: $tab) {
                        ForEach(tabs) { t in Text(t.title).tag(t) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity)
                    Divider()
                }
                page(s, tabs.contains(tab) ? tab : .overview)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .navigationTitle(s.name)
            .navigationSubtitle(s.statusText)
            .id(s.id)
        } else {
            ContentUnavailableView(L("Server not found", "Server nicht gefunden"), systemImage: "server.rack")
        }
    }

    private func available(_ s: GameServer) -> [DetailTab] {
        let caps = GameCapabilities.of(s.game)
        let p = model.permissions
        let manage = p.canManage(s.game)
        return DetailTab.allCases.filter { t in
            switch t {
            case .overview: return true
            case .history: return s.game != "ark" && model.backend.supports("spielverlauf")
            case .players: return caps.players && p.canSeePlayers(s.game)
            case .console: return caps.console && manage
            case .backups: return caps.backups && manage
            case .settings: return caps.settings && manage
            case .mods: return caps.mods && manage
            case .files: return caps.files && manage
            case .logs: return manage
            }
        }
    }

    @ViewBuilder private func page(_ s: GameServer, _ t: DetailTab) -> some View {
        switch t {
        case .overview: ServerOverview(server: s)
        case .history: GameHistoryView(server: s)
        case .players: PlayersView(server: s)
        case .console: ConsoleView(server: s)
        case .backups: BackupsView(server: s)
        case .settings: ServerSettingsView(server: s)
        case .mods: ModsView(server: s)
        case .files: FilesView(server: s)
        case .logs: LogsView(server: s)
        }
    }
}

/// First tab: status, start/stop and the other actions of the web interface.
struct ServerOverview: View {
    @EnvironmentObject var model: AppModel
    let server: GameServer

    @State private var pending: PendingControl?
    @State private var message: String?
    @State private var askKill = false
    @State private var askDestroy = false
    @State private var busy = false

    var body: some View {
        let s = server
        let ark = s.game == "ark"
        let control = model.permissions.canControl(s.game)
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: Games.icon(s.game))
                        .font(.system(size: 26))
                        .foregroundStyle(.tint)
                        .frame(width: 48, height: 48)
                        .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(s.name).font(.title2.weight(.semibold))
                        HStack(spacing: 6) {
                            StatusDot(server: s)
                            Text(s.statusText).foregroundStyle(s.statusColor)
                        }
                    }
                    Spacer()
                    if control {
                        HStack {
                            if s.online {
                                Button { pending = PendingControl(action: "restart", servers: [s]) } label: { Label(L("Restart", "Neustart"), systemImage: "arrow.clockwise") }
                                Button(role: .destructive) { pending = PendingControl(action: "stop", servers: [s]) } label: { Label(L("Stop", "Stoppen"), systemImage: "stop.fill") }
                            } else {
                                Button { pending = PendingControl(action: "start", servers: [s]) } label: { Label(L("Start", "Starten"), systemImage: "play.fill") }
                                    .buttonStyle(.borderedProminent)
                            }
                        }
                        .controlSize(.large)
                        .disabled(!s.phase.isEmpty)
                    }
                }
                .padding(.vertical, 4)
            }

            if s.maintenance {
                Section {
                    Label(L("Maintenance mode is on: crash restart, hang detection and RAM restart pause.", "Wartungsmodus ist an: Absturz-Neustart, Hänger-Erkennung und RAM-Neustart pausieren."), systemImage: "wrench.adjustable")
                        .foregroundStyle(.orange)
                }
            }
            Section(L("Status", "Status")) {
                LabeledContent(L("Game", "Spiel"), value: Games.title(s.game))
                LabeledContent(L("Players", "Spieler"), value: s.playersText)
                if !s.detail.isEmpty { LabeledContent(ark ? L("Map · Port", "Karte · Port") : L("World · Port", "Welt · Port"), value: s.detail) }
                if !s.version.isEmpty { LabeledContent("Version", value: s.version) }
                if s.online { LabeledContent(L("Uptime", "Laufzeit"), value: uptimeText(s.uptimeSince)) }
                if s.updateStatus == "update" {
                    Label(L("An update is available.", "Ein Update ist verfügbar."), systemImage: "arrow.down.circle.fill").foregroundStyle(.orange)
                }
                if s.updateStatus == "neustart" {
                    Label(L("Restart the server to finish the update.", "Starte den Server neu, um das Update abzuschließen."), systemImage: "arrow.clockwise.circle.fill").foregroundStyle(.orange)
                }
            }

            if control {
                Section(L("Actions", "Aktionen")) {
                    if s.online {
                        action(L("Save world", "Welt speichern"), "square.and.arrow.down", L("Saves the world now.", "Speichert die Welt sofort.")) {
                            run(ark ? "saveworld" : "save")
                        }
                    }
                    action(L("Backup now", "Jetzt Backup"), "externaldrive.badge.plus", L("Copies the save game to the backup folder.", "Kopiert den Spielstand in den Backup-Ordner.")) { run("backup") }
                    LabeledContent {
                        Menu(L("Update", "Aktualisieren")) {
                            if ark && s.players > 0 {
                                Button(L("Warn players 10 min before", "Spieler 10 min vorher warnen")) { run("update", ["minuten": 10]) }
                                Button(L("Warn players 5 min before", "Spieler 5 min vorher warnen")) { run("update", ["minuten": 5]) }
                            }
                            Button(L("Now", "Sofort")) { run("update", ark ? ["minuten": 0] : [:]) }
                        }
                        .fixedSize()
                    } label: {
                        Text(L("Update", "Update"))
                        Text(L("Downloads the newest server version via SteamCMD.", "Lädt die neueste Serverversion über SteamCMD.")).font(.caption).foregroundStyle(.secondary)
                    }
                    if ark {
                        action(L("Check for updates", "Nach Updates suchen"), "magnifyingglass", L("Compares the installed version with Steam.", "Vergleicht die installierte Version mit Steam.")) { run("updatecheck") }
                        if s.online {
                            action(L("Destroy wild dinos", "Wilddinos löschen"), "tortoise", L("Removes all wild dinos; they respawn.", "Entfernt alle wilden Dinos, sie spawnen neu.")) { askDestroy = true }
                        }
                    }
                    if s.online {
                        LabeledContent {
                            Button(L("Kill", "Kill"), role: .destructive) { askKill = true }
                        } label: {
                            Text(L("Kill without saving", "Hart beenden ohne Speichern"))
                            Text(L("Only if the server does not react any more.", "Nur wenn der Server nicht mehr reagiert.")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .disabled(busy)
        .controlDialog($pending, model: model, message: $message)
        .confirmationDialog(L("Kill \(s.name) without saving?", "\(s.name) hart beenden, ohne zu speichern?"), isPresented: $askKill, titleVisibility: .visible) {
            Button("Kill", role: .destructive) { run("kill") }
        } message: {
            Text(L("Progress since the last save is lost.", "Fortschritt seit dem letzten Speichern geht verloren."))
        }
        .confirmationDialog(L("Remove all wild dinos on \(s.name)?", "Alle wilden Dinos auf \(s.name) löschen?"), isPresented: $askDestroy, titleVisibility: .visible) {
            Button(L("Destroy wild dinos", "Wilddinos löschen"), role: .destructive) { run("destroy") }
        }
        .messageAlert($message)
    }

    private func action(_ title: String, _ icon: String, _ help: String, _ perform: @escaping () -> Void) -> some View {
        LabeledContent {
            Button(title, action: perform)
        } label: {
            Label {
                Text(title)
                Text(help).font(.caption).foregroundStyle(.secondary)
            } icon: { Image(systemName: icon) }
        }
    }

    private func run(_ action: String, _ extra: JSON = [:]) {
        busy = true
        Task {
            message = await model.serverAction(server, action, extra: extra)
            busy = false
        }
    }
}
