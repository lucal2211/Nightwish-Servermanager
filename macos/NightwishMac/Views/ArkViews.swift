import Charts
import SwiftUI

// MARK: - History

/// Players per ARK server over time (web interface: "Verlauf").
struct HistoryView: View {
    @EnvironmentObject var model: AppModel
    @State private var hours = 24
    @State private var points: [LoadPoint] = []
    @State private var error: String?
    @State private var loading = true
    @State private var hidden: Set<String> = []

    private var servers: [String] { Array(Set(points.map(\.series))).sorted() }
    private var shown: [LoadPoint] { points.filter { !hidden.contains($0.series) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let e = error { ErrorRow(text: e) }
            GroupBox {
                if points.isEmpty && !loading {
                    ContentUnavailableView(L("No data yet", "Noch keine Daten"), systemImage: "chart.xyaxis.line")
                        .frame(maxWidth: .infinity, minHeight: 300)
                } else {
                    Chart(shown) { p in
                        LineMark(x: .value(L("Time", "Zeit"), p.time), y: .value(L("Players", "Spieler"), p.value))
                            .foregroundStyle(by: .value("Server", p.series))
                            .interpolationMethod(.stepEnd)
                    }
                    .chartLegend(.hidden)
                    .chartYAxis { AxisMarks(position: .leading) }
                    .frame(minHeight: 300)
                    .padding(8)
                }
            }
            if !servers.isEmpty {
                Text(L("Show servers", "Server anzeigen")).font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: 6) {
                    ForEach(servers, id: \.self) { name in
                        Toggle(isOn: Binding(get: { !hidden.contains(name) }, set: { if $0 { hidden.remove(name) } else { hidden.insert(name) } })) {
                            HStack(spacing: 4) {
                                Text(name)
                                if let peak = points.filter({ $0.series == name }).map(\.value).max(), peak > 0 {
                                    Text(L("max \(Int(peak))", "max. \(Int(peak))")).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .navigationTitle(L("History", "Verlauf"))
        .navigationSubtitle(L("Players on the ARK servers", "Spieler auf den ARK-Servern"))
        .toolbar {
            ToolbarItem {
                Picker(L("Period", "Zeitraum"), selection: $hours) {
                    Text("24 h").tag(24)
                    Text(L("7 days", "7 Tage")).tag(24 * 7)
                    Text(L("30 days", "30 Tage")).tag(24 * 30)
                    Text(L("90 days", "90 Tage")).tag(24 * 90)
                }
                .pickerStyle(.segmented)
            }
            ToolbarItem {
                Button { Task { await load() } } label: { Label(L("Refresh", "Aktualisieren"), systemImage: "arrow.clockwise") }
            }
        }
        .task(id: hours) { await load() }
    }

    private func load() async {
        loading = true
        do {
            let r = try await model.getJSON("api/verlauf?stunden=\(hours)")
            var pts: [LoadPoint] = []
            for (name, series) in r {
                for row in (series as? [[Any]]) ?? [] where row.count >= 2 {
                    guard let t = parseDate(row[0]), let v = dbl(row[1]) else { continue }
                    pts.append(LoadPoint(time: t, value: v, series: name))
                }
            }
            points = pts.sorted { $0.time < $1.time }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}

// MARK: - Players

struct PlayerRow: Identifiable {
    let id: String
    let name: String
    let otherNames: [String]
    let onlineOn: String
    let server: String
    let hours: Double
    let last: Date

    var isOnline: Bool { !onlineOn.isEmpty }
    var statusSort: Int { isOnline ? 0 : 1 }
}

/// All ARK players the Servermanager has seen, as a table; the sessions of the selected player in the inspector.
struct MacPlayersView: View {
    @EnvironmentObject var model: AppModel
    @State private var rows: [PlayerRow] = []
    @State private var search = ""
    @State private var onlyOnline = false
    @State private var selection: PlayerRow.ID?
    @State private var sortOrder = [KeyPathComparator(\PlayerRow.statusSort), KeyPathComparator(\PlayerRow.last, order: .reverse)]
    @State private var error: String?
    @State private var loading = true

    private var shown: [PlayerRow] {
        rows.filter { p in
            (!onlyOnline || p.isOnline) &&
            (search.isEmpty || p.name.localizedCaseInsensitiveContains(search) || p.otherNames.contains { $0.localizedCaseInsensitiveContains(search) } || p.id.contains(search))
        }
        .sorted(using: sortOrder)
    }

    private var selected: PlayerRow? { rows.first { $0.id == selection } }

    var body: some View {
        VStack(spacing: 0) {
            if let e = error { ErrorRow(text: e).padding(10).frame(maxWidth: .infinity, alignment: .leading); Divider() }
            Table(shown, selection: $selection, sortOrder: $sortOrder) {
                TableColumn(L("Name", "Name"), value: \.name) { p in
                    HStack(spacing: 8) {
                        Circle().fill(p.isOnline ? Color.green : Color.secondary.opacity(0.4)).frame(width: 8, height: 8)
                        Text(p.name).fontWeight(p.isOnline ? .semibold : .regular)
                    }
                }
                .width(min: 140, ideal: 200)
                TableColumn("Status", value: \.statusSort) { p in
                    Text(p.isOnline ? L("online on \(p.onlineOn)", "online auf \(p.onlineOn)") : L("offline", "offline"))
                        .foregroundStyle(p.isOnline ? .green : .secondary)
                }
                .width(min: 110, ideal: 170)
                TableColumn(L("Last server", "Letzter Server"), value: \.server)
                    .width(min: 90, ideal: 130)
                TableColumn(L("Play time", "Spielzeit"), value: \.hours) { p in
                    Text("\(p.hours.formatted(.number.precision(.fractionLength(0...1)))) h").monospacedDigit()
                }
                .width(min: 70, ideal: 90)
                TableColumn(L("Last seen", "Zuletzt gesehen"), value: \.last) { p in
                    Text(p.last == .distantPast ? "–" : p.last.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                }
                .width(min: 120, ideal: 150)
            }
            .contextMenu(forSelectionType: PlayerRow.ID.self) { ids in
                if let id = ids.first, let p = rows.first(where: { $0.id == id }) {
                    Button(L("Copy name", "Namen kopieren")) { copyToClipboard(p.name) }
                    Button(L("Copy ID", "ID kopieren")) { copyToClipboard(p.id) }
                }
            }
            .overlay {
                if shown.isEmpty && !loading {
                    ContentUnavailableView(L("No players", "Keine Spieler"), systemImage: "person.2")
                }
            }
        }
        .inspector(isPresented: Binding(get: { selection != nil }, set: { if !$0 { selection = nil } })) {
            if let p = selected {
                SessionsView(playerID: p.id, name: p.name)
                    .id(p.id)
                    .inspectorColumnWidth(min: 260, ideal: 320, max: 480)
            }
        }
        .navigationTitle(L("Players", "Spieler"))
        .navigationSubtitle(L("\(rows.filter(\.isOnline).count) online · \(rows.count) known", "\(rows.filter(\.isOnline).count) online · \(rows.count) bekannt"))
        .searchable(text: $search, placement: .toolbar, prompt: L("Name or ID", "Name oder ID"))
        .toolbar {
            ToolbarItem {
                Toggle(isOn: $onlyOnline) { Label(L("Only online", "Nur online"), systemImage: "dot.radiowaves.left.and.right") }
                    .help(L("Show only players who are online", "Nur Spieler zeigen, die online sind"))
            }
            ToolbarItem {
                Button { Task { await load() } } label: { Label(L("Refresh", "Aktualisieren"), systemImage: "arrow.clockwise") }
            }
        }
        .task {
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private func load() async {
        do {
            rows = try await model.getList("api/spieler").map { p in
                PlayerRow(id: str(p["id"]), name: str(p["name"]), otherNames: strings(p["namen"]), onlineOn: str(p["online"]),
                          server: str(p["server"]), hours: dbl(p["stunden"]) ?? 0, last: parseDate(p["zuletzt"]) ?? .distantPast)
            }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}

// MARK: - Message

/// Chat message to the players of one or all ARK servers.
struct BroadcastView: View {
    @EnvironmentObject var model: AppModel
    @State private var target = "alle"
    @State private var text = ""
    @State private var sending = false
    @State private var result: String?

    private var online: [GameServer] { model.servers.filter { $0.game == "ark" && $0.online } }

    var body: some View {
        Form {
            Section {
                Picker(L("To", "An"), selection: $target) {
                    Text(L("All ARK servers online (\(online.count))", "Alle ARK-Server online (\(online.count))")).tag("alle")
                    Divider()
                    ForEach(online) { s in Text("\(s.name) (\(s.players))").tag(s.name) }
                }
                TextField(L("Message", "Nachricht"), text: $text, prompt: Text(L("e.g. Restart in 10 minutes", "z. B. Neustart in 10 Minuten")), axis: .vertical)
                    .lineLimit(3...6)
            } footer: {
                HStack {
                    Text(L("Appears in the in-game chat. At most 300 characters.", "Erscheint im Chat im Spiel. Höchstens 300 Zeichen."))
                    Spacer()
                    Text("\(text.count) / 300").monospacedDigit().foregroundStyle(text.count > 300 ? .red : .secondary)
                }
                .font(.caption)
            }
            Section {
                HStack {
                    Spacer()
                    if sending { ProgressView().controlSize(.small) }
                    Button(L("Send", "Senden")) { send() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || text.count > 300 || sending || online.isEmpty)
                }
            }
            if let r = result {
                Section(L("Result", "Ergebnis")) {
                    Text(r).textSelection(.enabled)
                }
            }
        }
        .navigationTitle(L("Send message", "Nachricht senden"))
        .onChange(of: online.map(\.name)) { _, names in if target != "alle" && !names.contains(target) { target = "alle" } }
    }

    private func send() {
        sending = true
        Task {
            result = await model.send("api/nachricht", ["server": target, "text": text.trimmingCharacters(in: .whitespacesAndNewlines)])
            if !result!.isEmpty { text = "" }
            sending = false
        }
    }
}

// MARK: - Management

/// Actions for all ARK servers at once, and the list of ARK servers to open their settings.
struct ArkManageView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: Navigator
    @State private var pending: String?
    @State private var message: String?

    private var ark: [GameServer] { model.servers.filter { $0.game == "ark" } }

    var body: some View {
        Form {
            Section {
                HStack {
                    Button { pending = "start" } label: { Label(L("Start all", "Alle starten"), systemImage: "play.fill") }
                    Button { pending = "saveworld" } label: { Label(L("Save all", "Alle speichern"), systemImage: "square.and.arrow.down") }
                    Button { pending = "update" } label: { Label(L("Update all", "Alle aktualisieren"), systemImage: "arrow.down.circle") }
                    Spacer()
                    Button(role: .destructive) { pending = "stop" } label: { Label(L("Stop all", "Alle stoppen"), systemImage: "stop.fill") }
                }
                .controlSize(.large)
            } header: {
                Text(L("All ARK servers", "Alle ARK-Server"))
            } footer: {
                Text(L("Stop and update warn the players 5 or 10 minutes before.", "Stopp und Update warnen die Spieler 5 bzw. 10 Minuten vorher."))
            }

            Section(L("Servers", "Server")) {
                ForEach(ark) { s in
                    Button { nav.open(s) } label: {
                        HStack {
                            StatusDot(server: s)
                            Text(s.name).foregroundStyle(.primary)
                            Text(s.detail).foregroundStyle(.secondary)
                            Spacer()
                            if s.updateStatus == "update" { Text(L("Update", "Update")).foregroundStyle(.orange) }
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle(L("Management", "Verwaltung"))
        .confirmationDialog(L("Run this for all ARK servers?", "Das für alle ARK-Server ausführen?"),
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible) {
            Button(L("Run", "Ausführen"), role: pending == "stop" ? .destructive : nil) {
                if let a = pending { Task { message = await model.send("api/alle", ["aktion": a]); await model.refresh() } }
            }
        }
        .messageAlert($message)
    }
}
