import SwiftUI

struct ModEntry: Identifiable {
    var id: String { key + "|" + folder + "|" + kind }
    let key: String        // ARK: CurseForge project id; others: file or folder name
    let name: String
    let active: Bool
    let detail: String
    let folder: String     // Minecraft: mods / plugins
    let kind: String       // Palworld: pak / logic / lua
    let url: String
}

/// Mods of one server: switch on/off, remove, add (ARK by CurseForge id, Minecraft via Modrinth search,
/// Conan Exiles and Project Zomboid by Steam Workshop id).
struct ModsView: View {
    @EnvironmentObject var model: AppModel
    let server: GameServer

    @State private var mods: [ModEntry] = []
    @State private var info = ""
    @State private var error: String?
    @State private var message: String?
    @State private var loading = true
    @State private var newID = ""
    @State private var search = ""
    @State private var hits: [JSON] = []
    @State private var removeTarget: ModEntry?
    @State private var workshop = false
    @State private var canDownload = false
    @State private var pzModIDs = ""

    private var isArk: Bool { server.game == "ark" }

    var body: some View {
        List {
            if let e = error { ErrorRow(text: e) }
            if !info.isEmpty { Text(info).font(.footnote).foregroundStyle(.secondary) }

            if isArk {
                Section {
                    HStack {
                        TextField(L("CurseForge mod ID", "CurseForge-Mod-ID"), text: $newID).keyboardType(.numberPad)
                        Button(L("Add", "Hinzufügen")) { arkAction("hinzufuegen", id: newID.trimmingCharacters(in: .whitespaces)) }
                            .disabled(newID.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } footer: {
                    Text(L("Changes apply on the next start.", "Änderungen gelten beim nächsten Start."))
                }
            }

            if workshop {
                Section {
                    HStack {
                        TextField(L("Workshop ID or link", "Workshop-ID oder Link"), text: $newID)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button(L("Add", "Hinzufügen")) { workshopAction("hinzufuegen", ["wert": newID.trimmingCharacters(in: .whitespaces)]) }
                            .disabled(newID.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if canDownload {
                        Button { workshopAction("laden") } label: { Label(L("Download mods", "Mods herunterladen"), systemImage: "arrow.down.circle") }
                    }
                } header: {
                    Text("Steam Workshop")
                } footer: {
                    Text(L("Changes apply on the next start.", "Änderungen gelten beim nächsten Start."))
                }
                if server.game == "pz" {
                    Section {
                        HStack {
                            TextField(L("Mod IDs, separated by ;", "Mod-IDs, getrennt mit ;"), text: $pzModIDs)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                            Button(L("Save", "Speichern")) { workshopAction("modids", ["wert": pzModIDs]) }
                        }
                    } header: {
                        Text(L("Mod IDs", "Mod-IDs"))
                    } footer: {
                        Text(L("Project Zomboid also needs the mod ID from each Workshop description.", "Project Zomboid braucht zusätzlich die Mod-ID aus der Workshop-Beschreibung."))
                    }
                }
            }

            if server.game == "minecraft" && !model.backend.pro {
                Section {
                    Label(L("Mod search is not enabled on the connected Servermanager.", "Die Mod-Suche ist mit dem verbundenen Servermanager nicht freigeschaltet."), systemImage: "lock.fill")
                        .font(.footnote).foregroundStyle(.secondary)
                } header: { HStack { Text(L("Find mods on Modrinth", "Mods auf Modrinth suchen")); Spacer(); ProBadge() } }
            }
            if server.game == "minecraft" && model.backend.pro {
                Section(L("Find mods on Modrinth", "Mods auf Modrinth suchen")) {
                    HStack {
                        TextField(L("Search", "Suchen"), text: $search).onSubmit { runSearch() }
                        Button { runSearch() } label: { Image(systemName: "magnifyingglass") }
                    }
                    ForEach(hits.indices, id: \.self) { i in
                        let h = hits[i]
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(str(h["titel"])).font(.body.weight(.medium))
                                Text(str(h["text"])).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer()
                            Button(L("Install", "Installieren")) { install(str(h["id"])) }.buttonStyle(.bordered)
                        }
                    }
                }
            }

            Section(L("\(mods.count) mods", "\(mods.count) Mods")) {
                if mods.isEmpty && !loading { Text(L("No mods", "Keine Mods")).foregroundStyle(.secondary) }
                ForEach(mods) { m in
                    Toggle(isOn: Binding(get: { m.active }, set: { toggle(m, $0) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.name).font(.body.weight(.medium))
                            if !m.detail.isEmpty { Text(m.detail).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    .disabled(server.game == "fs25" || workshop)
                    .swipeActions {
                        Button(role: .destructive) { removeTarget = m } label: { Label(L("Remove", "Entfernen"), systemImage: "trash") }
                    }
                    .contextMenu {
                        if let u = URL(string: m.url), !m.url.isEmpty { Link(destination: u) { Label(L("Open page", "Seite öffnen"), systemImage: "safari") } }
                        Button(role: .destructive) { removeTarget = m } label: { Label(L("Remove", "Entfernen"), systemImage: "trash") }
                    }
                }
            }
        }
        .navigationTitle("Mods")
        .refreshable { await load() }
        .task { await load() }
        .confirmationDialog(L("Remove this mod?", "Diesen Mod entfernen?"), isPresented: Binding(get: { removeTarget != nil }, set: { if !$0 { removeTarget = nil } }), titleVisibility: .visible) {
            Button(L("Remove", "Entfernen"), role: .destructive) { if let m = removeTarget { remove(m) } }
        }
        .messageAlert($message)
    }

    private func load() async {
        do {
            if isArk {
                let list = try await model.getList("api/serverdaten")
                let me = list.first { str($0["name"]) == server.key } ?? [:]
                mods = objects(me["mods"]).map { o in
                    var d: [String] = []
                    if !str(o["autor"]).isEmpty { d.append(str(o["autor"])) }
                    if bool(o["passiv"]) { d.append(L("passive", "passiv")) }
                    d.append("ID \(str(o["id"]))")
                    return ModEntry(key: str(o["id"]), name: str(o["name"]), active: bool(o["aktiv"]), detail: d.joined(separator: " · "), folder: "", kind: "", url: str(o["url"]))
                }
                info = ""
            } else {
                let r = try await model.getJSON("api/spiel/mods?id=\(q(server.key))")
                workshop = bool(r["workshop"])
                if workshop {
                    canDownload = bool(r["download"])
                    pzModIDs = str(r["modIds"])
                    mods = objects(r["mods"]).map { o in
                        var d = ["ID \(str(o["id"]))"]
                        if let mb = dbl(o["mb"]) { d.append(String(format: "%.1f MB", mb)) }
                        if bool(o["neu"]) { d.append(L("update available", "Update verfügbar")) }
                        if canDownload && !bool(o["geladen"]) { d.append(L("not downloaded", "nicht geladen")) }
                        let title = str(o["titel"])
                        return ModEntry(key: str(o["id"]), name: title.isEmpty ? str(o["id"]) : title, active: true, detail: d.joined(separator: " · "),
                                        folder: "", kind: "", url: "https://steamcommunity.com/sharedfiles/filedetails/?id=\(str(o["id"]))")
                    }
                    info = ""
                    error = nil
                    loading = false
                    return
                }
                mods = objects(r["mods"]).map { o in
                    var d: [String] = []
                    if let mb = dbl(o["mb"]) { d.append(String(format: "%.1f MB", mb)) }
                    if !str(o["version"]).isEmpty { d.append("v" + str(o["version"])) }
                    if !str(o["art"]).isEmpty { d.append(str(o["art"])) }
                    return ModEntry(key: str(o["datei"]), name: str(o["name"]).isEmpty ? str(o["datei"]) : str(o["name"]), active: bool(o["aktiv"]),
                                    detail: d.joined(separator: " · "), folder: str(o["ordner"]), kind: str(o["art"]), url: "")
                }
                if server.game == "minecraft" { info = [str(r["loader"]), str(r["mc"])].filter { !$0.isEmpty }.joined(separator: " ") }
                else { info = L("Stop the server before changing mods.", "Vor dem Ändern der Mods den Server stoppen.") }
            }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    private func toggle(_ m: ModEntry, _ on: Bool) {
        if isArk { arkAction("aktiv", id: m.key, extra: ["aktiv": on]); return }
        Task {
            message = await model.send("api/spiel/mods", ["id": server.key, "aktion": "umschalten", "datei": m.key, "ordner": m.folder, "art": m.kind, "aktiv": m.active])
            await load()
        }
    }

    private func remove(_ m: ModEntry) {
        removeTarget = nil
        if isArk { arkAction("entfernen", id: m.key); return }
        if workshop { workshopAction("entfernen", ["mod": m.key]); return }
        Task {
            message = await model.send("api/spiel/mods", ["id": server.key, "aktion": "loeschen", "datei": m.key, "ordner": m.folder, "art": m.kind])
            await load()
        }
    }

    private func arkAction(_ action: String, id: String, extra: JSON = [:]) {
        Task {
            var body = extra
            body["server"] = server.key; body["id"] = id; body["aktion"] = action
            let text = await model.send("api/mods", body)
            if action != "aktiv" { message = text }
            newID = ""
            await load()
        }
    }

    private func workshopAction(_ action: String, _ extra: JSON = [:]) {
        Task {
            var body = extra
            body["id"] = server.key; body["aktion"] = action
            message = await model.send("api/spiel/mods", body)
            if action == "hinzufuegen" { newID = "" }
            await load()
        }
    }

    private func runSearch() {
        let t = search.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        Task {
            do {
                let r = try await model.getJSON("api/spiel/modsuche?id=\(q(server.key))&q=\(q(t))")
                hits = objects(r["treffer"])
            } catch { message = error.localizedDescription }
        }
    }

    private func install(_ project: String) {
        Task {
            message = await model.send("api/spiel/mods", ["id": server.key, "aktion": "modrinth", "projekt": project])
            await load()
        }
    }
}
