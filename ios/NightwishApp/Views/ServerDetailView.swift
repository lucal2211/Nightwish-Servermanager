import SwiftUI
import UIKit

/// Detail page of one server. All of it is free; rights decide what is shown.
struct ServerDetailView: View {
    @EnvironmentObject var model: AppModel
    let serverID: String

    @State private var message: String?
    @State private var updateAsk = false
    @State private var killAsk = false

    var body: some View {
        Group {
            if let s = model.server(serverID) {
                content(s)
            } else {
                ContentUnavailableView(L("Server not found", "Server nicht gefunden"), systemImage: "server.rack")
            }
        }
        .refreshable { await model.refresh() }
        .messageAlert($message)
    }

    @ViewBuilder private func content(_ s: GameServer) -> some View {
        let caps = GameCapabilities.of(s.game)
        let perm = model.permissions
        List {
            Section {
                HStack(spacing: 12) {
                    StatusDot(server: s, size: 14)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Games.title(s.game)).font(.caption).foregroundStyle(.secondary)
                        Text(serverSubtitle(s)).font(.subheadline)
                    }
                }
                if s.maintenance { Label(L("Maintenance mode is on", "Wartungsmodus ist an"), systemImage: "wrench.adjustable").foregroundStyle(.orange) }
                if !s.version.isEmpty { LabeledContent("Version", value: s.version) }
                if s.updateStatus == "update" { Label(L("Update available", "Update verfügbar"), systemImage: "arrow.down.circle").foregroundStyle(.orange) }
                if s.updateStatus == "neustart" { Label(L("Restart needed for the update", "Neustart für das Update nötig"), systemImage: "arrow.clockwise.circle").foregroundStyle(.orange) }
                if perm.canControl {
                    ServerActions(server: s, large: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if perm.canControl {
                Section {
                    quickActions(s)
                } header: { Text(L("Actions", "Aktionen")) }
            }

            Section {
                if caps.players && perm.canSeePlayers { link(L("Players", "Spieler"), "person.2") { PlayersView(server: s) } }
                if s.game != "ark" && model.backend.supports("spielverlauf") { link(L("History", "Verlauf"), "chart.xyaxis.line") { GameHistoryView(server: s).navigationTitle(L("History", "Verlauf")) } }
                if caps.console && perm.canManage { link(L("Console", "Konsole"), "terminal") { ConsoleView(server: s) } }
                if caps.backups && perm.canManage { link("Backups", "externaldrive") { BackupsView(server: s) } }
                if caps.settings && perm.canManage { link(L("Settings", "Einstellungen"), "slider.horizontal.3") { ServerSettingsView(server: s) } }
                if caps.mods && perm.canManage { link("Mods", "puzzlepiece.extension") { ModsView(server: s) } }
                if caps.files && perm.canManage { link(L("Files", "Dateien"), "folder") { FilesView(server: s) } }
                if perm.canManage { link("Logs", "doc.text.magnifyingglass") { LogsView(server: s) } }
            } header: { Text(L("Manage", "Verwalten")) }
        }
        .navigationTitle(s.name)
        .confirmationDialog(L("Update \(s.name)", "\(s.name) aktualisieren"), isPresented: $updateAsk, titleVisibility: .visible) {
            if s.game == "ark" {
                ForEach(s.players > 0 ? [10, 5, 0] : [0, 10], id: \.self) { m in
                    Button(m == 0 ? L("Now", "Sofort") : L("Warn players \(m) min before", "Spieler \(m) min vorher warnen")) {
                        run(s, "update", ["minuten": m])
                    }
                }
            } else {
                Button(L("Update now", "Jetzt aktualisieren")) { run(s, "update") }
            }
        }
        .confirmationDialog(L("Kill \(s.name) without saving?", "\(s.name) hart beenden, ohne zu speichern?"), isPresented: $killAsk, titleVisibility: .visible) {
            Button("Kill", role: .destructive) { run(s, "kill") }
        }
    }

    @ViewBuilder private func quickActions(_ s: GameServer) -> some View {
        let ark = s.game == "ark"
        if s.online {
            Button { run(s, ark ? "saveworld" : "save") } label: { Label(L("Save world", "Welt speichern"), systemImage: "square.and.arrow.down") }
        }
        Button { run(s, "backup") } label: { Label(L("Backup now", "Jetzt Backup"), systemImage: "externaldrive.badge.plus") }
        Button { updateAsk = true } label: { Label(L("Update", "Update"), systemImage: "arrow.down.circle") }
        if ark {
            Button { run(s, "updatecheck") } label: { Label(L("Check for updates", "Nach Updates suchen"), systemImage: "magnifyingglass") }
            if s.online {
                ConfirmButton(title: L("Destroy wild dinos", "Wilddinos löschen"), icon: "tortoise",
                              question: L("Remove all wild dinos? They respawn.", "Alle wilden Dinos löschen? Sie spawnen neu.")) { run(s, "destroy") }
            }
        }
        if s.online {
            Button(role: .destructive) { killAsk = true } label: { Label(L("Kill (without saving)", "Kill (ohne Speichern)"), systemImage: "xmark.octagon") }
        }
    }

    private func run(_ s: GameServer, _ action: String, _ extra: JSON = [:]) {
        Task {
            message = await model.serverAction(s, action, extra: extra)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    private func link<D: View>(_ title: String, _ icon: String, @ViewBuilder _ destination: @escaping () -> D) -> some View {
        NavigationLink {
            destination()
        } label: {
            Label(title, systemImage: icon)
        }
    }
}
