import SwiftUI

/// Settings of one server. ARK: manager profile + INI files + "managed by the monitor".
/// Other games: their config file (server.properties, PalWorldSettings, serverconfig.xml, ...) and the schedule.
struct ServerSettingsView: View {
    @EnvironmentObject var model: AppModel
    let server: GameServer

    @State private var values: JSON = [:]
    @State private var startValues: JSON = [:]
    @State private var schedule: JSON = [:]
    @State private var managed: Bool?
    @State private var error: String?
    @State private var message: String?
    @State private var loading = true

    private static let scheduleKeys = ["autostart", "neustartAn", "neustartZeit", "neustartZeit2", "warnMinuten", "updateVorNeustart",
                                       "backupAn", "backupStunden", "backupBehalten", "backupVorNeustart", "haenger", "kerne"]

    var body: some View {
        List {
            if let e = error { ErrorRow(text: e) }
            if loading { ProgressView().frame(maxWidth: .infinity) }

            if server.game == "ark" {
                if let m = managed {
                    Section {
                        Toggle(L("Managed by the monitor", "Vom Monitor verwaltet"), isOn: Binding(get: { m }, set: { setManaged($0) }))
                    } footer: {
                        Text(L("Only servers managed by the monitor can be changed here. Others are changed in the ASA Dedicated Manager.",
                               "Ändern geht nur bei Servern, die der Monitor verwaltet. Andere bitte im ASA Dedicated Manager ändern."))
                    }
                }
                Section(L("INI files", "INI-Dateien")) {
                    NavigationLink("GameUserSettings.ini") { iniEditor("gus", "GameUserSettings.ini") }
                    NavigationLink("Game.ini") { iniEditor("game", "Game.ini") }
                }
            } else if !schedule.isEmpty {
                Section {
                    NavigationLink {
                        List {
                            KeyValueEditor(values: schedule) { changes in
                                let m = await model.send("api/spiel/einstellungen", (["id": server.key] as JSON).merging(changes) { a, _ in a })
                                await load()
                                return m
                            }
                        }
                        .navigationTitle(L("Schedule", "Zeitplan"))
                    } label: {
                        Label(L("Restarts, backups, autostart", "Neustarts, Backups, Autostart"), systemImage: "calendar.badge.clock")
                    }
                }
            }

            if !startValues.isEmpty {
                KeyValueEditor(values: startValues) { changes in
                    let m = await model.send("api/spiel/properties", (["id": server.key] as JSON).merging(changes) { a, _ in a })
                    await load()
                    return m
                }
            }

            if !values.isEmpty {
                KeyValueEditor(values: values) { changes in
                    let m: String
                    if server.game == "ark" {
                        m = await model.send("api/profil", ["server": server.key, "werte": changes])
                    } else {
                        m = await model.send("api/spiel/properties", ["id": server.key, "werte": changes])
                    }
                    await load()
                    return m
                }
            }
        }
        .navigationTitle(L("Settings", "Einstellungen"))
        .refreshable { await load() }
        .task { await load() }
        .messageAlert($message)
    }

    private func iniEditor(_ file: String, _ title: String) -> some View {
        TextFileEditor(title: title, load: {
            let r = try await model.getJSON("api/ini?server=\(q(server.key))&datei=\(file)")
            let note = bool(r["laeuft"]) ? L("The server is running: stop it before saving, ARK overwrites the file when it shuts down.",
                                             "Der Server läuft: vor dem Speichern stoppen, ARK überschreibt die Datei beim Beenden.") : nil
            return (str(r["text"]), note)
        }, save: { text in
            await model.send("api/ini", ["server": server.key, "datei": file, "text": text])
        })
    }

    private func load() async {
        do {
            if server.game == "ark" {
                let list = try await model.getList("api/serverdaten")
                let me = list.first { str($0["name"]) == server.key } ?? [:]
                values = me["werte"] as? JSON ?? [:]
                managed = me["verwaltung"] != nil && !(me["verwaltung"] is NSNull)
            } else {
                let r = try await model.getJSON("api/spiel/properties?id=\(q(server.key))")
                values = r["werte"] as? JSON ?? [:]
                var start = JSON()
                for k in ["startArgs", "xms", "xmx"] where r[k] != nil && !(r[k] is NSNull) { start[k] = str(r[k]) }
                startValues = start
                let all = try await model.getList("api/spiel/liste?spiel=\(server.game)")
                let me = all.first { str($0["id"]) == server.key } ?? [:]
                var sched = JSON()
                for k in Self.scheduleKeys where me[k] != nil && !(me[k] is NSNull) { sched[k] = me[k] }
                schedule = sched
            }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    private func setManaged(_ on: Bool) {
        Task {
            message = await model.send("api/verwaltung", ["server": server.key, "an": on])
            await load()
        }
    }
}
