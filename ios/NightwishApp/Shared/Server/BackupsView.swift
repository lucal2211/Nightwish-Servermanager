import SwiftUI

struct BackupEntry: Identifiable {
    var id: String { name }
    let name: String
    let date: Date?
    let size: String
    let detail: String
}

/// Backups of one server: list, create, restore (server must be stopped), delete.
struct BackupsView: View {
    @EnvironmentObject var model: AppModel
    let server: GameServer

    /// ARK has three kinds: world, config (INI files), player profiles.
    @State private var kind = "welt"
    @State private var entries: [BackupEntry] = []
    @State private var folder = ""
    @State private var error: String?
    @State private var message: String?
    @State private var loading = true
    @State private var restoreTarget: BackupEntry?
    @State private var deleteTarget: BackupEntry?

    private var isArk: Bool { server.game == "ark" }

    var body: some View {
        List {
            if isArk {
                Picker(L("Kind", "Art"), selection: $kind) {
                    Text(L("World", "Welt")).tag("welt")
                    Text("Config").tag("config")
                    Text(L("Players", "Spieler")).tag("profil")
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            }
            if let e = error { ErrorRow(text: e) }

            if model.permissions.canControl && kind != "profil" {
                Section {
                    Button { create() } label: { Label(L("Create backup now", "Jetzt Backup erstellen"), systemImage: "plus.circle.fill") }
                }
            }

            Section {
                if entries.isEmpty && !loading { Text(L("No backups", "Keine Backups")).foregroundStyle(.secondary) }
                ForEach(entries) { b in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(b.date.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? b.name).font(.body.weight(.medium))
                        Text([b.detail, b.size].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                        Text(b.name).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { deleteTarget = b } label: { Label(L("Delete", "Löschen"), systemImage: "trash") }
                        Button { restoreTarget = b } label: { Label(L("Restore", "Zurückspielen"), systemImage: "arrow.uturn.backward") }.tint(.blue)
                    }
                    .contextMenu {
                        Button { restoreTarget = b } label: { Label(L("Restore", "Zurückspielen"), systemImage: "arrow.uturn.backward") }
                        Button(role: .destructive) { deleteTarget = b } label: { Label(L("Delete", "Löschen"), systemImage: "trash") }
                    }
                }
            } header: {
                Text(L("\(entries.count) backups", "\(entries.count) Backups"))
            } footer: {
                if !folder.isEmpty { Text(folder).font(.caption2) }
            }
        }
        .navigationTitle("Backups")
        .refreshable { await load() }
        .task(id: kind) { await load() }
        .confirmationDialog(L("Restore this backup? The current state is kept in a safety copy first.", "Dieses Backup zurückspielen? Der aktuelle Stand wird vorher gesichert."),
                            isPresented: Binding(get: { restoreTarget != nil }, set: { if !$0 { restoreTarget = nil } }), titleVisibility: .visible) {
            Button(L("Restore", "Zurückspielen"), role: .destructive) { if let b = restoreTarget { run("wiederherstellen", b) } }
        }
        .confirmationDialog(L("Delete this backup for good?", "Dieses Backup endgültig löschen?"),
                            isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }), titleVisibility: .visible) {
            Button(L("Delete", "Löschen"), role: .destructive) { if let b = deleteTarget { run("loeschen", b) } }
        }
        .messageAlert($message)
    }

    private func load() async {
        do {
            let r: JSON
            if isArk {
                r = try await model.getJSON("api/backups?server=\(q(server.key))&art=\(kind)")
            } else {
                r = try await model.getJSON("api/spiel/backups?id=\(q(server.key))")
            }
            folder = str(r["ordner"])
            entries = objects(r["liste"]).map { o in
                let size: String
                if let gb = dbl(o["gb"]) { size = String(format: "%.2f GB", gb) }
                else if let mb = dbl(o["mb"]) { size = mb >= 1024 ? String(format: "%.2f GB", mb / 1024) : String(format: "%.1f MB", mb) }
                else { size = "" }
                let detail = [str(o["spieler"]), str(o["status"])].filter { !$0.isEmpty }.joined(separator: " · ")
                return BackupEntry(name: str(o["name"]), date: parseDate(o["zeit"]), size: size, detail: detail)
            }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    private func create() {
        Task {
            if isArk {
                message = await model.serverAction(server, kind == "config" ? "configbackup" : "backup")
            } else {
                message = await model.serverAction(server, "backup")
            }
            try? await Task.sleep(for: .seconds(3))
            await load()
        }
    }

    private func run(_ action: String, _ b: BackupEntry) {
        restoreTarget = nil
        deleteTarget = nil
        Task {
            if isArk {
                message = await model.send("api/backups", ["server": server.key, "art": kind, "datei": b.name, "aktion": action])
            } else {
                message = await model.send("api/spiel/backups", ["id": server.key, "datei": b.name, "aktion": action])
            }
            await load()
        }
    }
}
