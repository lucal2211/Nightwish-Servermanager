import SwiftUI
import UIKit

/// One player as shown in the list. `key` is what kick/ban needs (EOS id, Steam/user id or Minecraft name).
struct PlayerEntry: Identifiable, Hashable {
    let id: String
    let name: String
    let key: String
    let detail: String
}

/// Online players of one server with kick / ban, the ban list, and (Minecraft) ops and whitelist.
struct PlayersView: View {
    @EnvironmentObject var model: AppModel
    let server: GameServer

    @State private var online: [PlayerEntry] = []
    @State private var bans: [String] = []
    @State private var ops: [String] = []
    @State private var whitelist: [String] = []
    @State private var whitelistOn = false
    @State private var error: String?
    @State private var message: String?
    @State private var loading = true
    @State private var addName = ""
    @State private var chat = ""

    private var isMinecraft: Bool { server.game == "minecraft" }
    private var canAct: Bool { model.permissions.canControl }
    private var caps: GameCapabilities { GameCapabilities.of(server.game) }

    var body: some View {
        List {
            if let e = error { ErrorRow(text: e) }

            if model.permissions.canMessage && server.online && caps.message {
                Section(L("Message to all players", "Nachricht an alle Spieler")) {
                    HStack {
                        TextField(L("Text", "Text"), text: $chat)
                        Button { sendChat() } label: { Image(systemName: "paperplane.fill") }
                            .disabled(chat.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }

            Section(L("Online (\(online.count))", "Online (\(online.count))")) {
                if online.isEmpty && !loading {
                    Text(server.online ? L("Nobody online", "Niemand online") : L("Server is off", "Server ist aus")).foregroundStyle(.secondary)
                }
                ForEach(online) { p in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.name).font(.body.weight(.medium))
                        if !p.detail.isEmpty { Text(p.detail).font(.caption).foregroundStyle(.secondary) }
                    }
                    .contextMenu { playerMenu(p) }
                    .swipeActions(edge: .trailing) {
                        if canAct && caps.kick { Button(L("Kick", "Kicken")) { act("kick", p.key, p.name) }.tint(.orange) }
                        if canAct && caps.ban { Button(L("Ban", "Bannen"), role: .destructive) { act("ban", p.key, p.name) } }
                    }
                }
            }

            if isMinecraft {
                listSection(L("Operators", "Operatoren"), ops, remove: "deop", removeLabel: L("Remove op", "Op entfernen"))
                listSection(L("Whitelist", "Whitelist") + (whitelistOn ? "" : L(" (off)", " (aus)")), whitelist, remove: "whitelist-remove", removeLabel: L("Remove", "Entfernen"))
            }
            listSection(L("Banned", "Gebannt"), bans, remove: server.game == "minecraft" ? "pardon" : "unban", removeLabel: L("Unban", "Entbannen"))

            if canAct && caps.ban {
                Section {
                    TextField(isMinecraft ? L("Player name", "Spielername") : server.game == "valheim" ? L("Steam ID (number)", "Steam-ID (Zahl)") : L("Player ID", "Spieler-ID"), text: $addName)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    HStack {
                        if isMinecraft {
                            Button("Op") { act("op", addName, addName) }
                            Button("Whitelist") { act("whitelist-add", addName, addName) }
                        }
                        Button(L("Ban", "Bannen"), role: .destructive) { act("ban", addName, addName) }
                        Button(L("Unban", "Entbannen")) { act(isMinecraft ? "pardon" : "unban", addName, addName) }
                    }
                    .buttonStyle(.bordered)
                    .disabled(addName.trimmingCharacters(in: .whitespaces).isEmpty)
                } header: {
                    Text(L("Player not online", "Spieler, der nicht online ist"))
                } footer: {
                    if server.game == "ark" { Text(L("ARK needs the EOS ID of the player.", "ARK braucht die EOS-ID des Spielers.")) }
                }
            }
        }
        .navigationTitle(L("Players", "Spieler"))
        .refreshable { await load() }
        .task {
            await load()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                await load()
            }
        }
        .messageAlert($message)
    }

    @ViewBuilder private func playerMenu(_ p: PlayerEntry) -> some View {
        if canAct && caps.kick { Button { act("kick", p.key, p.name) } label: { Label(L("Kick", "Kicken"), systemImage: "figure.walk.departure") } }
        if canAct && caps.ban { Button(role: .destructive) { act("ban", p.key, p.name) } label: { Label(L("Ban", "Bannen"), systemImage: "nosign") } }
        if canAct && isMinecraft {
            Button { act("op", p.key, p.name) } label: { Label("Op", systemImage: "star") }
        }
        Button { UIPasteboard.general.string = p.key } label: { Label(L("Copy ID", "ID kopieren"), systemImage: "doc.on.doc") }
    }

    @ViewBuilder private func listSection(_ title: String, _ items: [String], remove: String, removeLabel: String) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items, id: \.self) { n in
                    Text(n)
                        .swipeActions { if canAct && caps.ban { Button(removeLabel) { act(remove, n, n) } } }
                }
            }
        }
    }

    // MARK: Data

    private func load() async {
        do {
            switch server.game {
            case "ark":
                let r = try await model.getJSON("api/arkspieler?server=\(q(server.key))")
                online = objects(r["online"]).map { o in
                    let since = uptimeText(parseDate(o["seit"]))
                    return PlayerEntry(id: str(o["id"]), name: str(o["name"]), key: str(o["id"]),
                                       detail: since.isEmpty ? "" : L("online for \(since)", "seit \(since) online"))
                }
                bans = []
            case "minecraft":
                let r = try await model.getJSON("api/spiel/spieler?id=\(q(server.key))")
                online = strings(r["online"]).map { PlayerEntry(id: $0, name: $0, key: $0, detail: "") }
                ops = strings(r["ops"]); whitelist = strings(r["whitelist"]); bans = strings(r["bans"])
                whitelistOn = bool(r["whitelistAn"])
            default:
                let r = try await model.getJSON("api/spiel/spieler?id=\(q(server.key))")
                online = objects(r["online"]).map { o in
                    var d: [String] = []
                    if !str(o["level"]).isEmpty { d.append("Level \(str(o["level"]))") }
                    if !str(o["ping"]).isEmpty { d.append("Ping \(str(o["ping"])) ms") }
                    return PlayerEntry(id: str(o["userId"]), name: str(o["name"]), key: str(o["userId"]), detail: d.joined(separator: " · "))
                }
                bans = strings(r["bans"])
            }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    private func act(_ action: String, _ key: String, _ name: String) {
        let k = key.trimmingCharacters(in: .whitespaces)
        Task {
            let text: String
            switch server.game {
            case "ark": text = await model.send("api/arkspieler", ["server": server.key, "aktion": action, "userId": k])
            case "minecraft": text = await model.send("api/spiel/spieler", ["id": server.key, "aktion": action, "name": k])
            default: text = await model.send("api/spiel/spieler", ["id": server.key, "aktion": action, "userId": k])
            }
            message = "\(name): \(text)"
            addName = ""
            await load()
        }
    }

    private func sendChat() {
        let t = chat.trimmingCharacters(in: .whitespaces)
        Task {
            if server.game == "ark" {
                message = await model.send("api/nachricht", ["server": server.key, "text": t])
            } else {
                message = await model.serverAction(server, "nachricht", extra: ["text": t])
            }
            chat = ""
        }
    }
}
