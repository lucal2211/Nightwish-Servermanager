import SwiftUI

/// All ARK players the monitor has seen: who is online where, play time, last seen; tap for the sessions.
struct PlayersTab: View {
    @EnvironmentObject var model: AppModel

    @State private var players: [JSON] = []
    @State private var search = ""
    @State private var onlyOnline = false
    @State private var error: String?
    @State private var loading = true

    private var shown: [JSON] {
        players.filter { p in
            (!onlyOnline || !str(p["online"]).isEmpty) &&
            (search.isEmpty || str(p["name"]).localizedCaseInsensitiveContains(search) || strings(p["namen"]).contains { $0.localizedCaseInsensitiveContains(search) })
        }
    }

    var body: some View {
        NavigationStack {
            ProGate(feature: L("the player overview", "die Spielerübersicht")) {
                List {
                    if let e = error { ErrorRow(text: e) }
                    Toggle(L("Only online", "Nur online"), isOn: $onlyOnline)
                    Section(L("\(shown.count) players", "\(shown.count) Spieler")) {
                        if shown.isEmpty && !loading { Text(L("No players", "Keine Spieler")).foregroundStyle(.secondary) }
                        ForEach(shown.indices, id: \.self) { i in
                            let p = shown[i]
                            NavigationLink { SessionsView(playerID: str(p["id"]), name: str(p["name"])) } label: { row(p) }
                        }
                    }
                }
                .searchable(text: $search, prompt: L("Name", "Name"))
                .refreshable { await load() }
            }
            .navigationTitle(L("Players", "Spieler"))
            .task { await load() }
        }
    }

    private func row(_ p: JSON) -> some View {
        let on = str(p["online"])
        return HStack(spacing: 10) {
            Circle().fill(on.isEmpty ? Color.gray.opacity(0.4) : .green).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 2) {
                Text(str(p["name"])).font(.body.weight(.medium))
                Text(on.isEmpty ? L("last seen \(dateText(p["zuletzt"])) · \(str(p["server"]))", "zuletzt \(dateText(p["zuletzt"])) · \(str(p["server"]))")
                                : L("online on \(on)", "online auf \(on)"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(str(p["stunden"])) h").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }

    private func load() async {
        guard model.permissions.has("ark") && model.permissions.canSeePlayers else {
            error = L("You need the rights ARK and players.", "Dafür brauchst du die Rechte ARK und Spieler.")
            loading = false
            return
        }
        do {
            players = try await model.getList("api/spieler")
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}

struct SessionsView: View {
    @EnvironmentObject var model: AppModel
    let playerID: String
    let name: String

    @State private var sessions: [JSON] = []
    @State private var error: String?

    var body: some View {
        List {
            if let e = error { ErrorRow(text: e) }
            Section {
                LabeledContent("ID", value: playerID).textSelection(.enabled)
                LabeledContent(L("Total", "Gesamt"), value: "\(sessions.reduce(0) { $0 + (int($1["minuten"]) ?? 0) } / 60) h")
            }
            Section(L("Sessions", "Sitzungen")) {
                ForEach(sessions.indices.reversed(), id: \.self) { i in
                    let s = sessions[i]
                    VStack(alignment: .leading, spacing: 2) {
                        Text(str(s["server"])).font(.subheadline.weight(.medium))
                        Text("\(str(s["beginn"])) – \(str(s["ende"])) · \(str(s["minuten"])) min").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(name)
        .task {
            do { sessions = try await model.getList("api/sessions?id=\(q(playerID))") } catch { self.error = error.localizedDescription }
        }
    }
}
