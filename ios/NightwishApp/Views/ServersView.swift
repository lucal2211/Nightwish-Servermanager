import SwiftUI

struct ServersView: View {
    @EnvironmentObject var model: AppModel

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
                            ForEach(list) { s in
                                NavigationLink(value: ServerRoute(id: s.id)) { row(s) }
                            }
                        }
                    }
                }
            }
            .refreshable { await model.refresh() }
            .navigationTitle(L("Servers", "Server"))
            .navigationDestination(for: ServerRoute.self) { r in ServerDetailView(serverID: r.id) }
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.headline)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func row(_ s: GameServer) -> some View {
        HStack(alignment: .top, spacing: 10) {
            StatusDot(server: s).padding(.top, 6)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(s.name).font(.body.weight(.semibold))
                    Spacer()
                    if !s.version.isEmpty && s.online { Text("v\(s.version)").font(.caption).foregroundStyle(.secondary) }
                    if s.updateStatus == "update" { Text(L("Update", "Update")).font(.caption.bold()).foregroundStyle(.orange) }
                    if s.updateStatus == "neustart" { Text(L("Restart needed", "Neustart nötig")).font(.caption.bold()).foregroundStyle(.orange) }
                }
                Text(serverSubtitle(s)).font(.caption).foregroundStyle(.secondary)
                if model.canControl {
                    ServerActions(server: s).padding(.top, 4)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
