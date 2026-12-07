import SwiftUI

struct LogKind: Hashable, Identifiable {
    let id: String
    let title: String
}

/// Logs of one server. ARK: monitor log, server log, game log (chat, joins), SteamCMD, last crash.
/// Other games: whatever the backend offers (console, previous run, installation, crash report).
struct LogsView: View {
    @EnvironmentObject var model: AppModel
    let server: GameServer

    @State private var kinds: [LogKind] = []
    @State private var kind = ""
    @State private var lines: [String] = []
    @State private var filter = ""
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            if kinds.count > 1 {
                Picker(L("Log", "Log"), selection: $kind) {
                    ForEach(kinds, id: \.id) { k in Text(k.title).tag(k.id) }
                }
                .pickerStyle(.menu)
                .padding(.horizontal)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let e = error { ErrorRow(text: e).padding(8) }
            LogLinesView(lines: lines, filter: filter)
        }
        .navigationTitle("Logs")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $filter, prompt: L("Filter lines", "Zeilen filtern"))
        .toolbar { Button { Task { await loadLines() } } label: { Image(systemName: "arrow.clockwise") } }
        .task { await loadKinds() }
        .task(id: kind) { await loadLines() }
    }

    private func loadKinds() async {
        if server.game == "ark" {
            var k = [LogKind(id: "monitor", title: L("Monitor (this server)", "Monitor (dieser Server)")), LogKind(id: "server", title: "ShooterGame.log")]
            if model.permissions.canSeePlayers { k.append(LogKind(id: "gamelog", title: L("Game log (chat, joins)", "Game-Log (Chat, Beitritte)"))) }
            k += [LogKind(id: "steamcmd", title: "SteamCMD"), LogKind(id: "absturz", title: L("Last crash", "Letzter Absturz"))]
            kinds = k
        } else {
            do {
                let r = try await model.getJSON("api/spiel/logs?id=\(q(server.key))")
                let a = r["arten"] as? JSON ?? [:]
                let order = ["konsole", "vorher", "servermanager", "update", "absturz"]
                kinds = a.keys.sorted { (order.firstIndex(of: $0) ?? 99) < (order.firstIndex(of: $1) ?? 99) }.map { LogKind(id: $0, title: str(a[$0])) }
            } catch { self.error = error.localizedDescription }
        }
        if kind.isEmpty { kind = kinds.first?.id ?? "" }
    }

    private func loadLines() async {
        guard !kind.isEmpty else { return }
        do {
            let r: JSON
            if server.game == "ark" {
                r = kind == "gamelog" ? try await model.getJSON("api/gamelog?server=\(q(server.key))")
                                      : try await model.getJSON("api/serverlog?server=\(q(server.key))&art=\(kind)")
            } else {
                r = try await model.getJSON("api/spiel/logs?id=\(q(server.key))&art=\(q(kind))")
            }
            lines = strings(r["zeilen"])
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
