import SwiftUI

/// A start/stop/restart waiting for the user's choice of warning time.
struct PendingControl: Identifiable {
    let id = UUID()
    let action: String
    let servers: [GameServer]

    var players: Int { servers.reduce(0) { $0 + $1.players } }

    var title: String {
        let name = servers.count == 1 ? servers[0].name : L("\(servers.count) servers", "\(servers.count) Server")
        let who = players > 0 ? L(" – \(players) players online", " – \(players) Spieler online") : ""
        switch action {
        case "start": return L("Start \(name)?", "\(name) starten?")
        case "restart": return L("Restart \(name)", "\(name) neu starten") + who
        default: return L("Stop \(name)", "\(name) stoppen") + who
        }
    }
}

extension View {
    /// Asks how long to warn the players, then runs the action on every server and shows the answer.
    func controlDialog(_ pending: Binding<PendingControl?>, model: AppModel, message: Binding<String?>) -> some View {
        confirmationDialog(pending.wrappedValue?.title ?? "", isPresented: Binding(get: { pending.wrappedValue != nil }, set: { if !$0 { pending.wrappedValue = nil } }),
                           titleVisibility: .visible, presenting: pending.wrappedValue) { p in
            if p.action == "start" {
                Button(L("Start", "Starten")) { run(p, 0, model, message) }
            } else {
                ForEach(p.players > 0 ? [5, 15, 0] : [0, 5], id: \.self) { m in
                    Button(m == 0 ? L("Now, without warning", "Sofort, ohne Warnung") : L("Warn players \(m) min before", "Spieler \(m) min vorher warnen"),
                           role: m == 0 && p.players > 0 ? .destructive : nil) { run(p, m, model, message) }
                }
            }
            Button(L("Cancel", "Abbrechen"), role: .cancel) {}
        }
    }
}

@MainActor private func run(_ p: PendingControl, _ minutes: Int, _ model: AppModel, _ message: Binding<String?>) {
    Task {
        var answers: [String] = []
        for s in p.servers {
            let a = await model.control(s, action: p.action, warnMinutes: minutes)
            answers.append(p.servers.count > 1 ? "\(s.name): \(a)" : a)
        }
        message.wrappedValue = answers.joined(separator: "\n")
    }
}

/// All servers of one game as a sortable table. Double-click opens the server.
struct ServerTable: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: Navigator
    let game: String

    @State private var selection: Set<GameServer.ID> = []
    @State private var sortOrder = [KeyPathComparator(\GameServer.name)]
    @State private var search = ""
    @State private var pending: PendingControl?
    @State private var message: String?

    private var servers: [GameServer] {
        model.servers
            .filter { $0.game == game && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.detail.localizedCaseInsensitiveContains(search)) }
            .sorted(using: sortOrder)
    }

    private var selected: [GameServer] { servers.filter { selection.contains($0.id) } }
    private var canControl: Bool { model.permissions.canControl(game) }

    var body: some View {
        let all = model.servers.filter { $0.game == game }
        VStack(spacing: 0) {
            if let e = model.lastError {
                ErrorRow(text: e).padding(10).frame(maxWidth: .infinity, alignment: .leading)
                Divider()
            }
            Table(servers, selection: $selection, sortOrder: $sortOrder) {
                TableColumn(L("Server", "Server"), value: \.name) { s in
                    HStack(spacing: 8) {
                        StatusDot(server: s)
                        Text(s.name).fontWeight(.medium)
                    }
                }
                .width(min: 140, ideal: 200)
                TableColumn("Status") { s in
                    Text(s.statusText).foregroundStyle(s.statusColor)
                }
                .width(min: 80, ideal: 110)
                TableColumn(L("Players", "Spieler"), value: \.players) { s in
                    Text(s.playersText).monospacedDigit()
                }
                .width(min: 60, ideal: 70)
                TableColumn(game == "ark" ? L("Map · Port", "Karte · Port") : L("World · Port", "Welt · Port")) { s in
                    Text(s.detail).foregroundStyle(.secondary)
                }
                .width(min: 120, ideal: 220)
                TableColumn("Version") { s in
                    HStack(spacing: 6) {
                        Text(s.version).foregroundStyle(.secondary)
                        if s.updateStatus == "update" { tag(L("Update", "Update")) }
                        if s.updateStatus == "neustart" { tag(L("Restart needed", "Neustart nötig")) }
                    }
                }
                .width(min: 80, ideal: 140)
                TableColumn(L("Uptime", "Laufzeit")) { s in
                    Text(uptimeText(s.uptimeSince)).foregroundStyle(.secondary).monospacedDigit()
                }
                .width(min: 70, ideal: 100)
            }
            .contextMenu(forSelectionType: GameServer.ID.self) { ids in
                menu(servers.filter { ids.contains($0.id) })
            } primaryAction: { ids in
                if let s = servers.first(where: { ids.contains($0.id) }) { nav.open(s) }
            }
            .overlay {
                if all.isEmpty && !model.loading {
                    ContentUnavailableView(L("No servers", "Keine Server"), systemImage: Games.icon(game),
                                           description: Text(L("Create servers for this game in the web interface.", "Lege Server für dieses Spiel im Webinterface an.")))
                }
            }
        }
        .navigationTitle(game == "ark" ? L("ARK overview", "ARK-Übersicht") : Games.title(game))
        .navigationSubtitle(L("\(all.filter(\.online).count) of \(all.count) online · \(all.reduce(0) { $0 + $1.players }) players",
                              "\(all.filter(\.online).count) von \(all.count) online · \(all.reduce(0) { $0 + $1.players }) Spieler"))
        .searchable(text: $search, placement: .toolbar, prompt: L("Search servers", "Server suchen"))
        .toolbar {
            if canControl {
                ToolbarItemGroup {
                    Button { ask("start") } label: { Label(L("Start", "Starten"), systemImage: "play.fill") }
                        .disabled(!selected.contains { !$0.online && $0.phase.isEmpty })
                        .help(L("Start the selected servers", "Ausgewählte Server starten"))
                    Button { ask("restart") } label: { Label(L("Restart", "Neustart"), systemImage: "arrow.clockwise") }
                        .disabled(!selected.contains(where: \.online))
                        .help(L("Restart the selected servers", "Ausgewählte Server neu starten"))
                    Button { ask("stop") } label: { Label(L("Stop", "Stoppen"), systemImage: "stop.fill") }
                        .disabled(!selected.contains(where: \.online))
                        .help(L("Stop the selected servers", "Ausgewählte Server stoppen"))
                }
            }
            ToolbarItem {
                Button { if let s = selected.first { nav.open(s) } } label: { Label(L("Open", "Öffnen"), systemImage: "info.circle") }
                    .disabled(selected.count != 1)
                    .help(L("Open the server", "Server öffnen"))
            }
        }
        .controlDialog($pending, model: model, message: $message)
        .messageAlert($message)
    }

    private func tag(_ text: String) -> some View {
        Text(text).font(.caption.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(.orange.opacity(0.2), in: Capsule())
            .foregroundStyle(.orange)
    }

    private func ask(_ action: String) {
        let list = selected.filter { action == "start" ? (!$0.online && $0.phase.isEmpty) : $0.online }
        if !list.isEmpty { pending = PendingControl(action: action, servers: list) }
    }

    @ViewBuilder private func menu(_ list: [GameServer]) -> some View {
        if list.count == 1, let s = list.first {
            Button(L("Open", "Öffnen")) { nav.open(s) }
            Divider()
        }
        if canControl && !list.isEmpty {
            let off = list.filter { !$0.online && $0.phase.isEmpty }
            let on = list.filter(\.online)
            if !off.isEmpty { Button(L("Start", "Starten")) { pending = PendingControl(action: "start", servers: off) } }
            if !on.isEmpty {
                Button(L("Restart…", "Neu starten …")) { pending = PendingControl(action: "restart", servers: on) }
                Button(L("Stop…", "Stoppen …")) { pending = PendingControl(action: "stop", servers: on) }
                Divider()
                Button(L("Save world", "Welt speichern")) {
                    for s in on { Task { _ = await model.serverAction(s, s.game == "ark" ? "saveworld" : "save") } }
                }
            }
            Button(L("Backup now", "Jetzt Backup")) {
                Task {
                    var answers: [String] = []
                    for s in list {
                        let a = await model.serverAction(s, "backup")
                        answers.append("\(s.name): \(a)")
                    }
                    message = answers.joined(separator: "\n")
                }
            }
        }
        if list.count == 1, let s = list.first {
            Divider()
            Button(L("Copy name", "Namen kopieren")) { copyToClipboard(s.name) }
        }
    }
}
