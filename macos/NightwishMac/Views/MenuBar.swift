import AppKit
import SwiftUI
import UserNotifications

/// Menu bar icon: status of every server, start/stop, open the window.
struct MenuBarContent: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: Navigator
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if !model.signedIn {
            Text(L("Not signed in", "Nicht angemeldet"))
        } else if model.locked {
            Text(L("Locked", "Gesperrt"))
        } else {
            let online = model.servers.filter(\.online)
            Text(L("\(online.count) of \(model.servers.count) servers online · \(online.reduce(0) { $0 + $1.players }) players",
                   "\(online.count) von \(model.servers.count) Servern online · \(online.reduce(0) { $0 + $1.players }) Spieler"))
            if let e = model.lastError { Text("⚠︎ \(e)") }
            ForEach(model.games, id: \.self) { g in
                let list = model.servers.filter { $0.game == g }
                if !list.isEmpty {
                    Divider()
                    Text(Games.title(g))
                    ForEach(list) { s in serverMenu(s) }
                }
            }
        }
        Divider()
        Button(L("Open Servermanager", "Servermanager öffnen")) { showWindow() }
            .keyboardShortcut("o")
        Button(L("Refresh", "Aktualisieren")) { Task { await model.refresh() } }
            .keyboardShortcut("r")
            .disabled(!model.signedIn || model.locked)
        SettingsLink { Text(L("Settings…", "Einstellungen …")) }
            .keyboardShortcut(",")
        Divider()
        Button(L("Quit Nightwish", "Nightwish beenden")) { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func dot(_ s: GameServer) -> String {
        if !s.phase.isEmpty { return "🟠" }
        if !s.online { return "⚪️" }
        return s.responding ? "🟢" : "🟠"
    }

    @ViewBuilder private func serverMenu(_ s: GameServer) -> some View {
        let players = s.online ? " – \(s.playersText) " + L("players", "Spieler") : ""
        Menu("\(dot(s)) \(s.name)\(players)") {
            Text(s.statusText + (s.detail.isEmpty ? "" : " · \(s.detail)"))
            if s.online, s.uptimeSince != nil { Text(L("Up for \(uptimeText(s.uptimeSince))", "Läuft seit \(uptimeText(s.uptimeSince))")) }
            if model.permissions.canControl(s.game) && s.phase.isEmpty {
                Divider()
                if s.online {
                    Button(s.players > 0 ? L("Restart (warn 5 min before)", "Neu starten (5 min vorher warnen)") : L("Restart", "Neu starten")) {
                        control(s, "restart", s.players > 0 ? 5 : 0)
                    }
                    Button(s.players > 0 ? L("Stop (warn 5 min before)", "Stoppen (5 min vorher warnen)") : L("Stop", "Stoppen")) {
                        control(s, "stop", s.players > 0 ? 5 : 0)
                    }
                } else {
                    Button(L("Start", "Starten")) { control(s, "start", 0) }
                }
            }
            Divider()
            Button(L("Open…", "Öffnen …")) { nav.open(s); showWindow() }
        }
    }

    private func control(_ s: GameServer, _ action: String, _ minutes: Int) {
        Task {
            let answer = await model.control(s, action: action, warnMinutes: minutes)
            ServerWatcher.post(title: s.name, body: answer)
        }
    }

    /// Brings the main window to the front, or opens it when it was closed.
    private func showWindow() {
        if let w = NSApp.windows.first(where: { $0.canBecomeMain && $0.isVisible }) {
            w.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// Watches the server list and posts a notification when a server goes down by itself.
@MainActor
final class ServerWatcher: ObservableObject {
    private var known: [String: Bool] = [:]
    private weak var model: AppModel?
    private var task: Task<Void, Never>?

    func attach(_ model: AppModel) {
        guard self.model == nil else { return }
        self.model = model
        if UserDefaults.standard.bool(forKey: "notifyServerDown") { requestPermission() }
        task = Task { [weak self] in
            for await servers in model.$servers.values {
                self?.check(servers)
            }
        }
    }

    func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func check(_ servers: [GameServer]) {
        defer { known = Dictionary(servers.map { ($0.id, $0.online) }, uniquingKeysWith: { a, _ in a }) }
        guard !known.isEmpty, UserDefaults.standard.bool(forKey: "notifyServerDown") else { return }
        // only servers the Servermanager should keep running: a stop from the web, the app or the schedule sets them to "aus" first
        for s in servers where known[s.id] == true && !s.online && s.wanted == "an" && !s.maintenance {
            Self.post(title: L("\(s.name) is offline", "\(s.name) ist offline"),
                      body: L("\(Games.title(s.game)) server stopped without being stopped from the Servermanager.",
                              "Der \(Games.title(s.game))-Server ist ausgegangen, ohne dass er über den Servermanager gestoppt wurde."))
        }
    }

    static func post(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}
