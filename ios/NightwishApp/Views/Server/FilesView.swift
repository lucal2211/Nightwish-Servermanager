import SwiftUI

/// File browser for one server (not ARK): folders, edit text files, new folder, delete (to the recycle bin).
struct FilesView: View {
    @EnvironmentObject var model: AppModel
    let server: GameServer
    var root: String = "server"
    var path: String = ""

    @State private var entries: [JSON] = []
    @State private var roots: [String] = []
    @State private var error: String?
    @State private var message: String?
    @State private var loading = true
    @State private var newFolder = ""
    @State private var askFolder = false
    @State private var deleteTarget: String?

    var body: some View {
        List {
            if let e = error { ErrorRow(text: e) }
            if path.isEmpty && roots.count > 1 {
                Section(L("Places", "Orte")) {
                    ForEach(roots.filter { $0 != root }, id: \.self) { r in
                        NavigationLink { FilesView(server: server, root: r) } label: { Label(r, systemImage: "externaldrive") }
                    }
                }
            }
            Section(path.isEmpty ? root : path) {
                if entries.isEmpty && !loading { Text(L("Empty folder", "Leerer Ordner")).foregroundStyle(.secondary) }
                ForEach(entries.indices, id: \.self) { i in
                    row(entries[i])
                }
            }
        }
        .navigationTitle(path.isEmpty ? L("Files", "Dateien") : (path as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { askFolder = true } label: { Image(systemName: "folder.badge.plus") }
        }
        .alert(L("New folder", "Neuer Ordner"), isPresented: $askFolder) {
            TextField(L("Name", "Name"), text: $newFolder)
            Button(L("Create", "Anlegen")) { post(["aktion": "neuerordner", "name": newFolder]) }
            Button(L("Cancel", "Abbrechen"), role: .cancel) {}
        }
        .confirmationDialog(L("Move to the recycle bin?", "In den Papierkorb verschieben?"), isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }), titleVisibility: .visible) {
            Button(L("Delete", "Löschen"), role: .destructive) { if let p = deleteTarget { post(["aktion": "loeschen", "pfade": [p]]) } }
        }
        .refreshable { await load() }
        .task { await load() }
        .messageAlert($message)
    }

    private func child(_ name: String) -> String { path.isEmpty ? name : path + "/" + name }

    @ViewBuilder private func row(_ e: JSON) -> some View {
        let name = str(e["name"])
        let p = child(name)
        Group {
            if bool(e["ordner"]) {
                NavigationLink { FilesView(server: server, root: root, path: p) } label: { Label(name, systemImage: "folder.fill") }
            } else if bool(e["text"]) {
                NavigationLink {
                    TextFileEditor(title: name, load: {
                        let r = try await model.getJSON("api/spiel/dateien?id=\(q(server.key))&wurzel=\(q(root))&pfad=\(q(p))&lesen=1")
                        return (str(r["inhalt"]), nil)
                    }, save: { text in
                        await model.send("api/spiel/dateien", ["id": server.key, "wurzel": root, "pfad": p, "aktion": "speichern", "inhalt": text])
                    })
                } label: { fileLabel(name, e, icon: "doc.text") }
            } else {
                fileLabel(name, e, icon: bool(e["zip"]) ? "doc.zipper" : "doc")
            }
        }
        .swipeActions {
            Button(role: .destructive) { deleteTarget = p } label: { Label(L("Delete", "Löschen"), systemImage: "trash") }
            if bool(e["zip"]) { Button(L("Unzip", "Entpacken")) { post(["aktion": "entpacken", "pfad": p]) }.tint(.blue) }
        }
    }

    private func fileLabel(_ name: String, _ e: JSON, icon: String) -> some View {
        HStack {
            Label(name, systemImage: icon)
            Spacer()
            if let size = dbl(e["groesse"]) {
                Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func load() async {
        do {
            let r = try await model.getJSON("api/spiel/dateien?id=\(q(server.key))&wurzel=\(q(root))&pfad=\(q(path))")
            entries = objects(r["eintraege"])
            roots = objects(r["wurzeln"]).map { str($0["id"]) }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    private func post(_ extra: JSON) {
        deleteTarget = nil
        Task {
            var body = extra
            body["id"] = server.key; body["wurzel"] = root
            if body["pfad"] == nil { body["pfad"] = path }
            message = await model.send("api/spiel/dateien", body)
            newFolder = ""
            await load()
        }
    }
}
