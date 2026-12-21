import SwiftUI
import Charts

// Servermanager 1.10: maintenance mode, RAM restart, weekly report, player history of all games,
// and the Servermanager update. Shared by the iPhone and the Mac app.

// MARK: - Maintenance & RAM (admin)

struct MaintenanceView: View {
    @EnvironmentObject var model: AppModel
    @State private var servers: [JSON] = []
    @State private var window = "04-06"
    @State private var ramEdits: [String: String] = [:]
    @State private var error: String?
    @State private var message: String?
    @State private var asking: JSON?
    @State private var maintenanceText = ""

    var body: some View {
        Form {
            if let e = error { ErrorRow(text: e) }
            Section {
                Text(L("Maintenance mode: players get a message in the game and the status page shows \"Maintenance\". While it is on, crash restart, hang detection and RAM restart pause.",
                       "Wartungsmodus: Die Spieler bekommen eine Nachricht im Spiel, die Statusseite zeigt „Wartung“. Solange er an ist, pausieren Absturz-Neustart, Hänger-Erkennung und RAM-Neustart."))
                    .font(.callout).foregroundStyle(.secondary)
                Text(L("RAM restart: if a server uses more memory than its limit, it is restarted. Nobody online: right away. With players: only in the night window, with a 15-minute warning. At most every 6 hours, 0 = off.",
                       "RAM-Neustart: Braucht ein Server mehr Arbeitsspeicher als die Grenze, wird er neu gestartet. Niemand online: sofort. Mit Spielern: nur im Zeitfenster nachts, mit 15 Minuten Vorwarnung. Höchstens alle 6 Stunden, 0 = aus."))
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Text(L("Window for restarts with players", "Zeitfenster bei Spielern"))
                    Spacer()
                    TextField("04-06", text: $window).frame(width: 80).multilineTextAlignment(.trailing).keyboard(.numbersAndPunctuation)
                    Button("OK") { post(["fenster": window]) }
                }
            }
            ForEach(Games.order, id: \.self) { g in
                let list = servers.filter { str($0["spiel"]) == g }
                if !list.isEmpty {
                    Section(Games.title(g)) {
                        ForEach(list.indices, id: \.self) { i in row(list[i]) }
                    }
                }
            }
        }
        .navigationTitle(L("Maintenance & RAM", "Wartung & RAM"))
        .task { await load() }
        .refreshable { await load() }
        .alert(L("Maintenance mode", "Wartungsmodus"), isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } })) {
            TextField(L("Message to the players", "Nachricht an die Spieler"), text: $maintenanceText)
            Button(L("Start", "Starten")) {
                if let s = asking { post(["key": str(s["key"]), "wartung": true, "text": maintenanceText]) }
            }
            Button(L("Cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(L("Empty = default text. Players online get it in the game.", "Leer = Standardtext. Spieler, die online sind, bekommen ihn im Spiel."))
        }
        .messageAlert($message)
    }

    @ViewBuilder private func row(_ s: JSON) -> some View {
        let key = str(s["key"])
        let on = bool(s["wartung"])
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle().fill(on ? Color.orange : bool(s["online"]) ? Color.green : Color.gray.opacity(0.5)).frame(width: 9, height: 9)
                Text(str(s["name"])).font(.body.weight(.medium))
                Spacer()
                if let r = dbl(s["ramGB"]) { Text(String(format: "%.1f GB", r)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
            }
            if on {
                Text(L("Maintenance since \(dateText(s["wartungSeit"]))", "Wartung seit \(dateText(s["wartungSeit"]))") + (str(s["wartungVon"]).isEmpty ? "" : " · \(str(s["wartungVon"]))"))
                    .font(.caption).foregroundStyle(.orange)
            }
            HStack {
                Text(L("RAM restart from", "RAM-Neustart ab")).font(.callout)
                TextField("0", text: Binding(get: { ramEdits[key] ?? ramText(s["ramGrenze"]) }, set: { ramEdits[key] = $0 }))
                    .frame(width: 60).multilineTextAlignment(.trailing).keyboard(.decimalPad)
                Text("GB").font(.callout)
                Button("OK") {
                    let v = Double((ramEdits[key] ?? ramText(s["ramGrenze"])).replacingOccurrences(of: ",", with: ".")) ?? 0
                    post(["key": key, "ramGB": v])
                }
                .controlSize(.small)
                Spacer()
                if on {
                    Button(L("End maintenance", "Wartung beenden")) { post(["key": key, "wartung": false]) }.controlSize(.small)
                } else {
                    Button(L("Maintenance…", "Wartung …")) { maintenanceText = ""; asking = s }.controlSize(.small)
                }
            }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 2)
    }

    private func ramText(_ v: Any?) -> String {
        guard let d = dbl(v), d > 0 else { return "0" }
        return d == d.rounded() ? String(Int(d)) : String(d)
    }

    private func load() async {
        do {
            let r = try await model.getJSON("api/pflege")
            servers = objects(r["server"])
            window = str(r["fenster"]).isEmpty ? "04-06" : str(r["fenster"])
            ramEdits = [:]
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func post(_ body: JSON) {
        Task {
            message = await model.send("api/pflege", body)
            await load()
            await model.refresh()
        }
    }
}

// MARK: - API keys (every user; Servermanager 1.12)

struct ApiKeysView: View {
    @EnvironmentObject var model: AppModel
    @State private var keys: [JSON] = []
    @State private var admin = false
    @State private var name = ""
    @State private var readOnly = false
    @State private var newKey: String?
    @State private var newName = ""
    @State private var error: String?
    @State private var message: String?
    @State private var deleting: JSON?

    var body: some View {
        Form {
            if let e = error { ErrorRow(text: e) }
            Section {
                Text(L("With an API key, other apps, scripts, Home Assistant or a Discord bot can use the Servermanager. A key has exactly your permissions, or read only. Send it with every request as the header \"Authorization: Bearer nwk_…\".",
                       "Mit einem API-Schlüssel können andere Apps, Skripte, Home Assistant oder ein Discord-Bot den Servermanager benutzen. Ein Schlüssel hat genau deine Rechte, auf Wunsch nur zum Lesen. Schick ihn mit jeder Anfrage als Kopfzeile „Authorization: Bearer nwk_…“."))
                    .font(.callout).foregroundStyle(.secondary)
                Link(L("Guide and all endpoints (API.md)", "Anleitung und alle Befehle (API.md)"), destination: URL(string: "https://github.com/lucal2211/Nightwish-Servermanager/blob/main/API.md")!)
            }
            if let k = newKey {
                Section {
                    Text(k).font(.callout.monospaced()).textSelection(.enabled)
                    Button(L("Copy", "Kopieren")) { copyToClipboard(k); message = L("Key copied", "Schlüssel kopiert") }
                } header: {
                    Text(L("New key \"\(newName)\"", "Neuer Schlüssel „\(newName)“"))
                } footer: {
                    Text(L("Copy it now. It is shown only this once.", "Jetzt kopieren. Er wird nur dieses eine Mal angezeigt."))
                }
            }
            Section(L("New key", "Neuer Schlüssel")) {
                TextField(L("Name, e.g. Home Assistant", "Name, z. B. Home Assistant"), text: $name)
                Toggle(L("Read only", "Nur lesen"), isOn: $readOnly)
                Button(L("Create key", "Schlüssel erstellen")) { create() }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Section(L("Keys", "Schlüssel")) {
                if keys.isEmpty { Text(L("No API keys yet.", "Noch keine API-Schlüssel.")).foregroundStyle(.secondary) }
                ForEach(keys.indices, id: \.self) { i in
                    let k = keys[i]
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(str(k["name"])).font(.body.weight(.medium))
                            Text(str(k["anfang"]) + "…").font(.caption.monospaced()).foregroundStyle(.secondary)
                            Text(info(k)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(L("Delete", "Löschen"), role: .destructive) { deleting = k }
                            .buttonStyle(.bordered).controlSize(.small)
                    }
                }
            }
        }
        .navigationTitle(L("API keys", "API-Schlüssel"))
        .task { await load() }
        .refreshable { await load() }
        .confirmationDialog(L("Delete this API key? Apps that use it lose access.", "Diesen API-Schlüssel löschen? Apps, die ihn benutzen, haben danach keinen Zugriff mehr."),
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button(L("Delete", "Löschen"), role: .destructive) {
                if let k = deleting {
                    Task { message = await model.send("api/apischluessel", ["aktion": "loeschen", "id": str(k["id"])]); await load() }
                }
            }
            Button(L("Cancel", "Abbrechen"), role: .cancel) {}
        }
        .messageAlert($message)
    }

    private func info(_ k: JSON) -> String {
        var p: [String] = []
        if admin { p.append(L("user ", "Benutzer ") + str(k["benutzer"])) }
        p.append(bool(k["nurLesen"]) ? L("read only", "nur lesen") : L("same permissions as the user", "Rechte wie der Benutzer"))
        p.append(str(k["zuletzt"]).isEmpty ? L("never used", "noch nie benutzt") : L("last used ", "zuletzt benutzt ") + dateText(k["zuletzt"]))
        return p.joined(separator: " · ")
    }

    private func load() async {
        do {
            let r = try await model.getJSON("api/apischluessel")
            keys = objects(r["liste"])
            admin = bool(r["admin"])
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func create() {
        let n = name.trimmingCharacters(in: .whitespaces)
        Task {
            do {
                let r = try await model.postJSON("api/apischluessel", ["aktion": "neu", "name": n, "nurLesen": readOnly])
                newKey = str(r["schluessel"]); newName = n; name = ""; readOnly = false
            } catch { message = error.localizedDescription }
            await load()
        }
    }
}
// MARK: - Weekly report (admin)

struct WeeklyReportView: View {
    @EnvironmentObject var model: AppModel
    @State private var config: JSON = [:]
    @State private var report: JSON?
    @State private var saved: [String] = []
    @State private var discordPossible = false
    @State private var chosen = ""
    @State private var day = 1
    @State private var time = "09:00"
    @State private var discord = true
    @State private var error: String?
    @State private var message: String?

    private let days = [L("Sunday", "Sonntag"), L("Monday", "Montag"), L("Tuesday", "Dienstag"), L("Wednesday", "Mittwoch"),
                        L("Thursday", "Donnerstag"), L("Friday", "Freitag"), L("Saturday", "Samstag")]

    var body: some View {
        Form {
            if let e = error { ErrorRow(text: e) }
            Section {
                Toggle(L("Weekly report on", "Wochenbericht eingeschaltet"), isOn: Binding(get: { bool(config["an"]) }, set: { v in post(["an": v]) }))
                if bool(config["an"]) {
                    Picker(L("Create automatically on", "Automatisch erstellen am"), selection: $day) {
                        ForEach(0..<7, id: \.self) { Text(days[$0]).tag($0) }
                    }
                    HStack {
                        Text(L("Time", "Uhrzeit"))
                        Spacer()
                        TextField("09:00", text: $time).frame(width: 70).multilineTextAlignment(.trailing).keyboard(.numbersAndPunctuation)
                    }
                    Toggle(L("Also send to Discord", "Auch an Discord senden"), isOn: $discord).disabled(!discordPossible)
                    HStack {
                        Button(L("Save", "Speichern")) { post(["tag": day, "zeit": time, "discord": discord]) }
                        Spacer()
                        Button(L("Create now", "Jetzt erstellen")) { post(["aktion": "jetzt"]) }
                    }
                    .buttonStyle(.bordered)
                }
            } footer: {
                Text(L("Sums up the last 7 days of all servers: player hours, peaks, crashes, hangs and updates. When it is off, nothing is created or sent." + (discordPossible ? "" : " Discord needs Pro and a Discord webhook."),
                       "Fasst die letzten 7 Tage aller Server zusammen: Spielerstunden, Höchststände, Abstürze, Hänger und Updates. Ausgeschaltet wird nichts erstellt und nichts gesendet." + (discordPossible ? "" : " Discord braucht Pro und einen Discord-Webhook.")))
            }
            if bool(config["an"]), let r = report {
                if !saved.isEmpty {
                    Picker(L("Report", "Bericht"), selection: $chosen) {
                        Text(L("Last 7 days", "Letzte 7 Tage")).tag("")
                        ForEach(saved, id: \.self) { Text(L("Report of \($0)", "Bericht vom \($0)")).tag($0) }
                    }
                    .onChange(of: chosen) { _, _ in Task { await load() } }
                }
                reportSections(r)
            }
        }
        .navigationTitle(L("Weekly report", "Wochenbericht"))
        .task { await load() }
        .refreshable { await load() }
        .messageAlert($message)
    }

    @ViewBuilder private func reportSections(_ r: JSON) -> some View {
        let g = r["gesamt"] as? JSON ?? [:]
        Section(L("Period: \(dateText(r["von"])) – \(dateText(r["bis"]))", "Zeitraum: \(dateText(r["von"])) – \(dateText(r["bis"]))")) {
            LabeledContent(L("Player hours", "Spielerstunden"), value: str(g["spielerStunden"]))
            LabeledContent(L("Peak at the same time", "Höchststand gleichzeitig"), value: str(g["spitze"]) + (str(g["spitzeZeit"]).isEmpty ? "" : " · \(dateText(g["spitzeZeit"]))"))
            LabeledContent(L("Most players on average", "Meiste Spieler im Schnitt"), value: L("\(str(g["besteStunde"])):00", "\(str(g["besteStunde"])) Uhr"))
            LabeledContent(L("ARK players this week", "ARK-Spieler in der Woche"), value: str(g["arkSpieler"]) + ((int(g["arkNeu"]) ?? 0) > 0 ? L(" (\(str(g["arkNeu"])) new)", " (\(str(g["arkNeu"])) neu)") : ""))
            LabeledContent(L("Crashes / autostarts", "Abstürze / Autostarts"), value: str(g["abstuerze"]))
            LabeledContent(L("Hangs", "Hänger"), value: str(g["haenger"]))
            LabeledContent("Updates", value: str(g["updates"]))
        }
        let hours = (r["stunden"] as? [Any] ?? []).enumerated().map { ChartValue(id: $0.offset, x: Double($0.offset), y: dbl($0.element) ?? 0) }
        if hours.contains(where: { $0.y > 0 }) {
            Section(L("Players by time of day (average of all servers)", "Spieler im Tagesverlauf (Durchschnitt aller Server)")) {
                Chart(hours) { p in
                    BarMark(x: .value(L("Hour", "Stunde"), p.id), y: .value(L("Players", "Spieler"), p.y))
                }
                .chartXScale(domain: 0...23)
                .frame(height: 160)
            }
        }
        Section(L("Servers", "Server")) {
            ForEach(objects(r["server"]).indices, id: \.self) { i in
                let s = objects(r["server"])[i]
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(str(s["name"])).font(.body.weight(.medium))
                        Spacer()
                        Text(Games.title(str(s["spiel"]))).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(L("\(str(s["spielerStunden"])) player h · peak \(str(s["spitze"])) · Ø \(str(s["schnitt"])) · online \(str(s["onlineStunden"])) h",
                           "\(str(s["spielerStunden"])) Spieler-h · Höchststand \(str(s["spitze"])) · Ø \(str(s["schnitt"])) · online \(str(s["onlineStunden"])) h"))
                        .font(.caption).foregroundStyle(.secondary)
                    let issues = (int(s["abstuerze"]) ?? 0) + (int(s["haenger"]) ?? 0) + (int(s["updateFehler"]) ?? 0)
                    Text(L("Crashes \(str(s["abstuerze"])) · hangs \(str(s["haenger"])) · updates \(str(s["updates"]))", "Abstürze \(str(s["abstuerze"])) · Hänger \(str(s["haenger"])) · Updates \(str(s["updates"]))"))
                        .font(.caption).foregroundStyle(issues > 0 ? Color.orange : Color.secondary)
                }
            }
        }
        let events = objects(r["ereignisse"])
        if !events.isEmpty {
            Section(L("Events", "Ereignisse")) {
                ForEach(events.indices.reversed(), id: \.self) { i in
                    let e = events[i]
                    VStack(alignment: .leading, spacing: 2) {
                        Text(str(e["text"])).font(.caption)
                        Text(dateText(e["zeit"])).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func load() async {
        do {
            let r = try await model.getJSON("api/wochenbericht" + (chosen.isEmpty ? "" : "?datum=\(q(chosen))"))
            config = r["konfig"] as? JSON ?? [:]
            report = r["bericht"] as? JSON
            saved = strings(r["gespeichert"])
            discordPossible = bool(r["discordMoeglich"])
            day = int(config["tag"]) ?? 1
            time = str(config["zeit"]).isEmpty ? "09:00" : str(config["zeit"])
            discord = bool(config["discord"])
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func post(_ body: JSON) {
        Task { message = await model.send("api/wochenbericht", body); await load() }
    }
}

// MARK: - Player history and previous players of the other games

struct GameHistoryView: View {
    @EnvironmentObject var model: AppModel
    let server: GameServer
    @State private var hours = 24
    @State private var points: [TimePoint] = []
    @State private var known: [JSON] = []
    @State private var error: String?

    var body: some View {
        Form {
            if let e = error { ErrorRow(text: e) }
            Section {
                Picker(L("Period", "Zeitraum"), selection: $hours) {
                    Text(L("6 hours", "6 Stunden")).tag(6)
                    Text(L("24 hours", "24 Stunden")).tag(24)
                    Text(L("3 days", "3 Tage")).tag(72)
                    Text(L("7 days", "7 Tage")).tag(168)
                    Text(L("30 days", "30 Tage")).tag(720)
                }
                if points.count > 1 {
                    Chart(points) { p in
                        AreaMark(x: .value(L("Time", "Zeit"), p.time), y: .value(L("Players", "Spieler"), p.value)).opacity(0.15)
                        LineMark(x: .value(L("Time", "Zeit"), p.time), y: .value(L("Players", "Spieler"), p.value))
                    }
                    .frame(height: 200)
                    LabeledContent(L("Peak", "Höchststand"), value: "\(points.map(\.value).max() ?? 0)")
                } else {
                    Text(L("No data yet. The Servermanager records the player count every minute (from version 1.10).",
                           "Noch keine Daten. Der Servermanager zeichnet die Spielerzahl jede Minute auf (ab Version 1.10)."))
                        .font(.callout).foregroundStyle(.secondary)
                }
            } header: { Text(L("Player count", "Spielerzahl")) }
            if model.permissions.canSeePlayers(server.game) {
                Section(L("Previous players (\(known.count))", "Bisherige Spieler (\(known.count))")) {
                    if known.isEmpty {
                        Text(["valheim", "enshrouded", "satisfactory", "vrising"].contains(server.game)
                             ? L("This game only reports the number of players, no names.", "Dieses Spiel meldet nur die Anzahl der Spieler, keine Namen.")
                             : L("Nobody recorded yet.", "Noch niemand aufgezeichnet."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(known.indices, id: \.self) { i in
                        let p = known[i]
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(str(p["name"])).font(.body.weight(.medium))
                                Text(L("last seen \(dateText(p["zuletzt"])) · first \(dateText(p["erst"]))", "zuletzt \(dateText(p["zuletzt"])) · erstmals \(dateText(p["erst"]))"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(str(p["stunden"])) h").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .task(id: hours) { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            let r = try await model.getJSON("api/spiel/verlauf?id=\(q(server.key))&stunden=\(hours)")
            points = (r["punkte"] as? [Any] ?? []).compactMap { e in
                guard let a = e as? [Any], a.count >= 2, let t = parseDate(a[0]) else { return nil }
                return TimePoint(time: t, value: int(a[1]) ?? 0)
            }
            if model.permissions.canSeePlayers(server.game) {
                known = objects((try? await model.getJSON("api/spiel/bekannte?id=\(q(server.key))"))?["liste"])
            }
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}

// MARK: - Updates: the Servermanager on the server, and this app

struct UpdateView: View {
    @EnvironmentObject var model: AppModel
    @State private var info: JSON = [:]
    @State private var status: JSON = [:]
    @State private var appLatest: String?
    @State private var appPage: URL?
    @State private var error: String?
    @State private var message: String?
    @State private var asking = false
    @State private var waiting = false

    private var appVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    var body: some View {
        Form {
            if let e = error { ErrorRow(text: e) }
            if model.permissions.isAdmin {
                Section {
                    LabeledContent(L("Installed", "Installiert"), value: str(info["aktuell"]) + (str(info["edition"]) == "pro" ? " (Pro)" : ""))
                    if !str(info["fehler"]).isEmpty {
                        Label(L("GitHub could not be reached", "GitHub nicht erreichbar"), systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    } else if bool(info["verfuegbar"]) {
                        Label(L("New: \(str(info["neueste"]))", "Neu: \(str(info["neueste"]))"), systemImage: "arrow.down.circle.fill").foregroundStyle(.green)
                        if let u = URL(string: str(info["seite"])), !str(info["seite"]).isEmpty { Link(L("See what's new", "Änderungen ansehen"), destination: u) }
                    } else if !str(info["neueste"]).isEmpty {
                        Label(L("Up to date", "Aktuell"), systemImage: "checkmark.circle").foregroundStyle(.secondary)
                    }
                    if waiting || ["laden", "installieren"].contains(str(status["phase"])) {
                        HStack { ProgressView(); Text(str(status["meldung"]).isEmpty ? L("Updating…", "Wird aktualisiert …") : str(status["meldung"])) }
                    } else if str(status["phase"]) == "fehler" {
                        Label(str(status["meldung"]), systemImage: "xmark.octagon").foregroundStyle(.red)
                    }
                    if bool(info["installierbar"]) && !waiting {
                        Button(L("Update to \(str(info["neueste"])) now", "Jetzt auf \(str(info["neueste"])) aktualisieren")) { asking = true }
                            .buttonStyle(.borderedProminent)
                    } else if bool(info["verfuegbar"]) && str(info["edition"]) == "pro" {
                        Text(L("The Pro setup is not on GitHub. Download it via your purchase link.", "Das Pro-Setup gibt es nicht auf GitHub. Lade es über deinen Kauf-Link."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button(L("Check now", "Jetzt prüfen")) { Task { await load(fresh: true) } }
                } header: {
                    Text("Servermanager")
                } footer: {
                    Text(L("Settings, users and data stay. Running game servers keep running; the Servermanager is not reachable for a minute or two.",
                           "Einstellungen, Benutzer und Daten bleiben erhalten. Laufende Spielserver laufen weiter, der Servermanager ist ein bis zwei Minuten nicht erreichbar."))
                }
            }
            Section {
                LabeledContent(L("This app", "Diese App"), value: appVersion)
                if let latest = appLatest {
                    if isNewer(latest, than: appVersion) {
                        Label(L("Version \(latest) is available", "Version \(latest) ist verfügbar"), systemImage: "arrow.down.circle.fill").foregroundStyle(.green)
                        #if os(macOS)
                        Link(L("Download the new Mac app", "Neue Mac-App herunterladen"), destination: URL(string: "https://github.com/lucal2211/Nightwish-Servermanager/releases/latest/download/NightwishServermanager-macOS.dmg")!)
                        #endif
                        if let p = appPage { Link(L("See what's new", "Änderungen ansehen"), destination: p) }
                    } else {
                        Label(L("Up to date", "Aktuell"), systemImage: "checkmark.circle").foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("App")
            } footer: {
                #if os(macOS)
                Text(L("Open the downloaded file and drag the app into Applications to replace the old one.", "Öffne die geladene Datei und ziehe die App in „Programme“, um die alte zu ersetzen."))
                #else
                Text(L("The iPhone app is updated through the way you installed it.", "Die iPhone-App wird über den Weg aktualisiert, über den du sie installiert hast."))
                #endif
            }
        }
        .navigationTitle(L("Updates", "Updates"))
        .task { await load(fresh: false) }
        .confirmationDialog(L("Update the Servermanager now?", "Servermanager jetzt aktualisieren?"), isPresented: $asking, titleVisibility: .visible) {
            Button(L("Update", "Aktualisieren")) { install() }
        } message: {
            Text(L("It is not reachable for a minute or two. Game servers keep running, but a game server update that is running is stopped.",
                   "Er ist ein bis zwei Minuten nicht erreichbar. Spielserver laufen weiter, ein gerade laufendes Spielserver-Update wird aber abgebrochen."))
        }
        .messageAlert($message)
    }

    private func load(fresh: Bool) async {
        if model.permissions.isAdmin {
            do {
                let r = try await model.getJSON("api/managerupdate" + (fresh ? "?neu=1" : ""))
                info = r["info"] as? JSON ?? [:]
                status = r["status"] as? JSON ?? [:]
                error = nil
            } catch { self.error = error.localizedDescription }
        }
        await checkApp()
    }

    /// Newest release on GitHub (public, no sign-in needed).
    private func checkApp() async {
        guard let url = URL(string: "https://api.github.com/repos/lucal2211/Nightwish-Servermanager/releases/latest") else { return }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let d = try? JSONSerialization.jsonObject(with: data) as? JSON else { return }
        let tag = str(d["tag_name"])
        appLatest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        appPage = URL(string: str(d["html_url"]))
    }

    private func install() {
        let old = str(info["aktuell"])
        waiting = true
        Task {
            message = await model.send("api/managerupdate", ["aktion": "installieren"])
            for _ in 0..<60 {
                try? await Task.sleep(for: .seconds(5))
                if let r = try? await model.getJSON("api/managerupdate") {
                    info = r["info"] as? JSON ?? info
                    status = r["status"] as? JSON ?? status
                    if str(info["aktuell"]) != old && !str(info["aktuell"]).isEmpty { message = L("Updated to \(str(info["aktuell"]))", "Aktualisiert auf \(str(info["aktuell"]))"); break }
                    if str(status["phase"]) == "fehler" { break }
                }
            }
            waiting = false
            await model.refresh()
        }
    }
}

struct ChartValue: Identifiable { let id: Int; let x: Double; let y: Double }
struct TimePoint: Identifiable { var id: Date { time }; let time: Date; let value: Int }

/// true when version a (e.g. "1.10.0") is higher than b.
func isNewer(_ a: String, than b: String) -> Bool {
    let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
    for i in 0..<max(x.count, y.count) {
        let p = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
        if p != r { return p > r }
    }
    return false
}
