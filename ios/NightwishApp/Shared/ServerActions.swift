import SwiftUI

/// Start / stop / restart buttons with the player-warning dialog. Free for everyone with the "steuern" right.
struct ServerActions: View {
    @EnvironmentObject var model: AppModel
    let server: GameServer
    var large = false

    @State private var pendingAction: String?
    @State private var message: String?
    @State private var running = false

    var body: some View {
        HStack(spacing: 8) {
            if server.online {
                Button(role: .destructive) { pendingAction = "stop" } label: { Label(L("Stop", "Stoppen"), systemImage: "stop.fill") }
                Button { pendingAction = "restart" } label: { Label(L("Restart", "Neustart"), systemImage: "arrow.clockwise") }
            } else if server.phase.isEmpty {
                Button { pendingAction = "start" } label: { Label(L("Start", "Starten"), systemImage: "play.fill") }
            }
            if running { ProgressView().padding(.leading, 4) }
        }
        .labelStyle(.titleAndIcon)
        .buttonStyle(.bordered)
        .controlSize(large ? .large : .small)
        .disabled(!server.phase.isEmpty || running)
        .confirmationDialog(dialogTitle, isPresented: Binding(get: { pendingAction != nil }, set: { if !$0 { pendingAction = nil } }), titleVisibility: .visible) {
            if let action = pendingAction {
                if action == "start" {
                    Button(L("Start", "Starten")) { run(action, 0) }
                } else {
                    ForEach(server.players > 0 ? [5, 15, 0] : [0, 5], id: \.self) { m in
                        Button(m == 0 ? L("Now, without warning", "Sofort, ohne Warnung") : L("Warn players \(m) min before", "Spieler \(m) min vorher warnen"),
                               role: m == 0 && server.players > 0 ? .destructive : nil) { run(action, m) }
                    }
                }
            }
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") {} }
    }

    private var dialogTitle: String {
        let s = server
        let players = s.players > 0 ? L(" – \(s.players) players online", " – \(s.players) Spieler online") : ""
        switch pendingAction {
        case "start": return L("Start \(s.name)?", "\(s.name) starten?")
        case "restart": return L("Restart \(s.name)", "\(s.name) neu starten") + players
        default: return L("Stop \(s.name)", "\(s.name) stoppen") + players
        }
    }

    private func run(_ action: String, _ minutes: Int) {
        pendingAction = nil
        running = true
        Task {
            message = await model.control(server, action: action, warnMinutes: minutes)
            running = false
            feedbackSuccess()
        }
    }
}

/// Coloured status dot: green = running, orange = starting/stopping or not answering, red = off.
struct StatusDot: View {
    let server: GameServer
    var size: CGFloat = 10

    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
    }

    private var color: Color {
        if !server.phase.isEmpty || server.maintenance { return .orange }
        if !server.online { return .red }
        return server.responding ? .green : .orange
    }
}

func serverSubtitle(_ s: GameServer) -> String {
    var parts: [String] = []
    if s.maintenance { parts.append(L("maintenance", "Wartung")) }
    if !s.phase.isEmpty { parts.append(s.phase == "startet" ? L("starting…", "startet …") : L("stopping…", "stoppt …")) }
    if s.online { parts.append("\(s.players)\(s.maxPlayers.map { " / \($0)" } ?? "") " + L("players", "Spieler")) } else if s.phase.isEmpty { parts.append(L("offline", "aus")) }
    if !s.detail.isEmpty { parts.append(s.detail) }
    let up = uptimeText(s.uptimeSince); if !up.isEmpty { parts.append(up) }
    return parts.joined(separator: " · ")
}
