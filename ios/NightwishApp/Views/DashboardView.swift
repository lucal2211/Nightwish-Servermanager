import Charts
import SwiftUI

struct LoadPoint: Identifiable {
    let id = UUID()
    let time: Date
    let value: Double
    let series: String
}

/// Overview of the machine: CPU, RAM, drives, network, load history, and players over the last 24 hours.
struct DashboardView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var system: JSON = [:]
    @State private var load: [LoadPoint] = []
    @State private var players: [LoadPoint] = []
    @State private var hours = 24
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ProGate(feature: L("the dashboard", "die Übersicht")) {
                ScrollView {
                    VStack(spacing: 14) {
                        if let e = error { ErrorRow(text: e) }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: sizeClass == .regular ? 4 : 2), spacing: 12) {
                            tile(L("CPU", "CPU"), percent(system["cpu"]), dbl(system["cpu"]).map { $0 / 100 }, "cpu")
                            tile("RAM", "\(str(system["ramBelegtGB"])) / \(str(system["ramGesamtGB"])) GB", dbl(system["ramProzent"]).map { $0 / 100 }, "memorychip")
                            tile(L("Online", "Online"), "\(model.servers.filter(\.online).count) / \(model.servers.count)", nil, "server.rack")
                            tile(L("Players", "Spieler"), "\(model.servers.reduce(0) { $0 + $1.players })", nil, "person.2")
                            if !str(system["netzMbit"]).isEmpty { tile(L("Network", "Netzwerk"), "\(str(system["netzMbit"])) Mbit/s", nil, "network") }
                            if let up = parseDate(system["laufzeitSeit"]) { tile(L("Uptime", "Laufzeit"), uptimeText(up), nil, "clock") }
                            if !str(system["arkRamGB"]).isEmpty { tile(L("ARK RAM", "ARK-RAM"), "\(str(system["arkRamGB"])) GB", nil, "memorychip.fill") }
                        }

                        card(L("Load (last minutes)", "Auslastung (letzte Minuten)")) {
                            Chart(load) { p in
                                LineMark(x: .value("Zeit", p.time), y: .value("%", p.value))
                                    .foregroundStyle(by: .value("", p.series))
                                    .interpolationMethod(.monotone)
                            }
                            .chartYScale(domain: 0...100)
                            .frame(height: 180)
                        }

                        if model.permissions.has("ark") {
                            card(L("Players (ARK)", "Spieler (ARK)")) {
                                Picker("", selection: $hours) {
                                    Text("24 h").tag(24)
                                    Text(L("7 days", "7 Tage")).tag(24 * 7)
                                    Text(L("30 days", "30 Tage")).tag(24 * 30)
                                }
                                .pickerStyle(.segmented)
                                Chart(players) { p in
                                    AreaMark(x: .value("Zeit", p.time), y: .value(L("Players", "Spieler"), p.value))
                                        .foregroundStyle(Brand.gold.opacity(0.35))
                                    LineMark(x: .value("Zeit", p.time), y: .value(L("Players", "Spieler"), p.value))
                                        .foregroundStyle(Brand.gold)
                                }
                                .frame(height: 180)
                            }
                        }

                        let drives = objects(system["platten"])
                        if !drives.isEmpty {
                            card(L("Drives", "Laufwerke")) {
                                ForEach(drives.indices, id: \.self) { i in
                                    let d = drives[i]
                                    let total = dbl(d["gesamtGB"]) ?? 0
                                    let free = dbl(d["freiGB"]) ?? 0
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text("\(str(d["lw"])) \(str(d["name"]))").font(.subheadline.weight(.medium))
                                            Spacer()
                                            Text(L("\(Int(free)) GB free of \(Int(total))", "\(Int(free)) GB frei von \(Int(total))")).font(.caption).foregroundStyle(.secondary)
                                        }
                                        ProgressView(value: total > 0 ? (total - free) / total : 0)
                                            .tint(total > 0 && free / total < 0.1 ? .red : Brand.gold)
                                    }
                                }
                            }
                        }
                    }
                    .padding()
                }
                .refreshable { await loadAll() }
            }
            .navigationTitle(L("Overview", "Übersicht"))
            .task {
                while !Task.isCancelled {
                    await loadSystem()
                    try? await Task.sleep(for: .seconds(10))
                }
            }
            .task(id: hours) { await loadPlayers() }
        }
    }

    private func tile(_ title: String, _ value: String, _ fraction: Double?, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.caption).foregroundStyle(.secondary)
            Text(value.isEmpty ? "–" : value).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
            if let f = fraction { ProgressView(value: min(max(f, 0), 1)).tint(f > 0.85 ? .red : Brand.gold) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 12))
    }

    private func card<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 12))
    }

    private func percent(_ v: Any?) -> String { dbl(v).map { "\(Int($0)) %" } ?? "" }

    private func loadAll() async {
        await model.refresh()
        await loadSystem()
        await loadPlayers()
    }

    private func loadSystem() async {
        do {
            system = try await model.getJSON("api/system")
            var pts: [LoadPoint] = []
            for row in (system["verlauf"] as? [[Any]]) ?? [] where row.count >= 3 {
                guard let t = parseDate(row[0]) else { continue }
                if let c = dbl(row[1]) { pts.append(LoadPoint(time: t, value: c, series: "CPU")) }
                if let r = dbl(row[2]) { pts.append(LoadPoint(time: t, value: r, series: "RAM")) }
            }
            load = pts
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func loadPlayers() async {
        guard model.permissions.has("ark") else { return }
        do {
            let r = try await model.getJSON("api/verlauf?stunden=\(hours)")
            var sums: [Date: Double] = [:]
            for (_, series) in r {
                for row in (series as? [[Any]]) ?? [] where row.count >= 2 {
                    // the servers are counted in the same minute; sum per minute
                    guard let t = parseDate(row[0]) else { continue }
                    let minute = Date(timeIntervalSince1970: (t.timeIntervalSince1970 / 60).rounded(.down) * 60)
                    sums[minute, default: 0] += dbl(row[1]) ?? 0
                }
            }
            players = sums.keys.sorted().map { LoadPoint(time: $0, value: sums[$0] ?? 0, series: "") }
        } catch {
            // players history is optional; ignore
        }
    }
}
