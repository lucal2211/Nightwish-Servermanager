import SwiftUI

// Rights since Servermanager 1.7: "admin", or one level per game:
// "<game>" = manage (3), "<game>:steuern" = control (2), "<game>:ansehen" = view (1).

let levelTitles = [L("No access", "Kein Zugriff"), L("View", "Ansehen"), L("Control", "Steuern"), L("Manage", "Verwalten")]

/// Level of one game in a list of rights.
func rightLevel(_ rights: Set<String>, _ game: String) -> Int {
    if rights.contains("admin") || rights.contains(game) { return 3 }
    if rights.contains("\(game):steuern") { return 2 }
    if rights.contains("\(game):ansehen") { return 1 }
    return 0
}

/// Sets the level of one game; keeps all other games.
func settingLevel(_ rights: Set<String>, _ game: String, _ level: Int) -> Set<String> {
    var r = rights.filter { $0 != game && !$0.hasPrefix("\(game):") }
    switch level {
    case 3: r.insert(game)
    case 2: r.insert("\(game):steuern")
    case 1: r.insert("\(game):ansehen")
    default: break
    }
    return r
}

/// Short text for the user list, e.g. "ARK: Manage, Minecraft: View".
func rightsSummary(_ list: [String]) -> String {
    let rights = Set(list)
    if rights.contains("admin") { return "Admin" }
    let parts = Games.order.compactMap { g -> String? in
        let l = rightLevel(rights, g)
        return l > 0 ? "\(Games.title(g)): \(levelTitles[l])" : nil
    }
    return parts.isEmpty ? L("No access", "Kein Zugriff") : parts.joined(separator: ", ")
}

/// Admin switch plus one level per enabled game, like the web interface.
struct RightsEditor: View {
    @EnvironmentObject var model: AppModel
    @Binding var rights: Set<String>

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { rights.contains("admin") }, set: { if $0 { rights.insert("admin") } else { rights.remove("admin") } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Admin")
                    Text(L("Everything, including users and settings", "Alles, auch Benutzer und Einstellungen")).font(.caption).foregroundStyle(.secondary)
                }
            }
        } header: { Text(L("Role", "Rolle")) }
        if !rights.contains("admin") {
            Section {
                ForEach(model.games, id: \.self) { g in
                    Picker(Games.title(g), selection: Binding(get: { rightLevel(rights, g) }, set: { rights = settingLevel(rights, g, $0) })) {
                        ForEach(0..<4, id: \.self) { Text(levelTitles[$0]).tag($0) }
                    }
                }
                HStack {
                    Text(L("Set all", "Alle setzen")).foregroundStyle(.secondary)
                    Spacer()
                    ForEach(0..<4, id: \.self) { l in
                        Button(levelTitles[l]) { for g in model.games { rights = settingLevel(rights, g, l) } }
                            .buttonStyle(.bordered).controlSize(.small)
                    }
                }
            } header: {
                Text(L("Access per game", "Zugriff pro Spiel"))
            } footer: {
                Text(L("View: status and players. Control: also start, stop and messages. Manage: also console, backups, settings, mods and files.",
                       "Ansehen: Status und Spieler. Steuern: zusätzlich Starten, Stoppen und Nachrichten. Verwalten: zusätzlich Konsole, Backups, Einstellungen, Mods und Dateien."))
            }
        }
    }
}

/// User accounts (admin only): unlock, rights, reset password, delete, create.
struct UsersView: View {
    @EnvironmentObject var model: AppModel
    @State private var users: [JSON] = []
    @State private var error: String?
    @State private var message: String?
    @State private var creating = false

    var body: some View {
        List {
            if let e = error { ErrorRow(text: e) }
            ForEach(users.indices, id: \.self) { i in
                let u = users[i]
                NavigationLink { UserEditView(user: u) { await load() } } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(str(u["name"])).font(.body.weight(.medium))
                            if !bool(u["aktiv"]) { Text(L("waiting", "wartet")).font(.caption.bold()).foregroundStyle(.orange) }
                        }
                        Text(rightsSummary(strings(u["rechte"]))).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
        }
        .navigationTitle(L("Users", "Benutzer"))
        .toolbar { Button { creating = true } label: { Image(systemName: "person.badge.plus") } }
        .sheet(isPresented: $creating) {
            NavigationStack { NewUserView { await load() } }
                .frame(minWidth: isMac ? 520 : nil, minHeight: isMac ? 600 : nil)
        }
        .refreshable { await load() }
        .task { await load() }
        .messageAlert($message)
    }

    private func load() async {
        do { users = try await model.getList("api/benutzer"); error = nil } catch { self.error = error.localizedDescription }
    }
}

struct UserEditView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let user: JSON
    let reload: () async -> Void

    @State private var rights: Set<String> = []
    @State private var active = false
    @State private var password = ""
    @State private var message: String?
    @State private var askDelete = false

    private var name: String { str(user["name"]) }

    var body: some View {
        Form {
            Section {
                Toggle(L("Unlocked", "Freigeschaltet"), isOn: $active)
                if !str(user["letzterLogin"]).isEmpty { LabeledContent(L("Last login", "Letzte Anmeldung"), value: dateText(user["letzterLogin"])) }
                if !str(user["startPw"]).isEmpty { LabeledContent(L("Start password", "Startpasswort"), value: str(user["startPw"])).textSelection(.enabled) }
            }
            RightsEditor(rights: $rights)
            Section {
                Button(L("Save", "Speichern")) {
                    Task {
                        message = await model.send("api/benutzer", ["aktion": "speichern", "name": name, "rechte": Array(rights), "aktiv": active])
                        await reload()
                    }
                }
            }
            Section(L("New password", "Neues Passwort")) {
                SecureField(L("At least 8 characters", "Mindestens 8 Zeichen"), text: $password)
                Button(L("Set password", "Passwort setzen")) {
                    Task { message = await model.send("api/benutzer", ["aktion": "passwort", "name": name, "passwort": password]); password = "" }
                }
                .disabled(password.count < 8)
            }
            Section {
                Button(L("Delete user", "Benutzer löschen"), role: .destructive) { askDelete = true }
            }
        }
        .navigationTitle(name)
        .onAppear {
            // the old global rights (before 1.7) are replaced by the levels per game
            rights = Set(strings(user["rechte"])).subtracting(["spieler", "nachricht", "steuern", "servermanager"])
            active = bool(user["aktiv"])
        }
        .confirmationDialog(L("Delete \(name)?", "\(name) löschen?"), isPresented: $askDelete, titleVisibility: .visible) {
            Button(L("Delete", "Löschen"), role: .destructive) {
                Task { message = await model.send("api/benutzer", ["aktion": "loeschen", "name": name]); await reload(); dismiss() }
            }
        }
        .messageAlert($message)
    }
}

struct NewUserView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let reload: () async -> Void

    @State private var name = ""
    @State private var password = ""
    @State private var rights: Set<String> = []
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                TextField(L("Name", "Name"), text: $name).noAutocaps().autocorrectionDisabled()
                SecureField(L("Password (min. 8)", "Passwort (mind. 8)"), text: $password)
            }
            RightsEditor(rights: $rights)
        }
        .navigationTitle(L("New user", "Neuer Benutzer"))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(L("Cancel", "Abbrechen")) { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(L("Create", "Anlegen")) {
                    Task {
                        do {
                            try await model.postJSON("api/benutzer", ["aktion": "anlegen", "name": name, "passwort": password, "rechte": Array(rights)])
                            await reload()
                            dismiss()
                        } catch { message = error.localizedDescription }
                    }
                }
                .disabled(name.count < 3 || password.count < 8)
            }
        }
        .messageAlert($message)
    }
}

/// Restart the whole root server (admin), with a warning time for the players.
struct RootRestartView: View {
    @EnvironmentObject var model: AppModel
    @State private var planned = ""
    @State private var minutes = 10
    @State private var message: String?
    @State private var ask = false

    var body: some View {
        Form {
            if !planned.isEmpty {
                Section {
                    Label(planned, systemImage: "clock.badge.exclamationmark").foregroundStyle(.orange)
                    Button(L("Cancel restart", "Neustart abbrechen")) { post(["aktion": "abbrechen"]) }
                }
            }
            Section {
                Stepper(L("Warn players \(minutes) min before", "Spieler \(minutes) min vorher warnen"), value: $minutes, in: 0...30)
                Button(L("Restart root server", "Root-Server neu starten"), role: .destructive) { ask = true }
            } footer: {
                Text(L("All game servers are saved and stopped, then Windows restarts. Servers with autostart come back by themselves.",
                       "Alle Spielserver werden gespeichert und gestoppt, dann startet Windows neu. Server mit Autostart kommen von selbst wieder."))
            }
        }
        .navigationTitle(L("Root restart", "Root-Neustart"))
        .task { await load() }
        .confirmationDialog(L("Really restart the whole server?", "Wirklich den ganzen Server neu starten?"), isPresented: $ask, titleVisibility: .visible) {
            Button(L("Restart", "Neu starten"), role: .destructive) { post(["minuten": minutes]) }
        }
        .messageAlert($message)
    }

    private func load() async {
        if let r = try? await model.getJSON("api/rootneustart") {
            let g = r["geplant"]
            if let p = g as? JSON {
                let by = str(p["von"])
                planned = L("Planned for \(dateText(p["ab"]))", "Geplant für \(dateText(p["ab"]))") + (by.isEmpty ? "" : L(" by \(by)", " von \(by)"))
            } else {
                planned = ""
            }
        }
    }

    private func post(_ body: JSON) {
        Task { message = await model.send("api/rootneustart", body); await load() }
    }
}

/// Start, stop, save or update all ARK servers at once.
struct AllServersView: View {
    @EnvironmentObject var model: AppModel
    @State private var message: String?
    @State private var pending: String?

    var body: some View {
        Form {
            Section {
                Button { pending = "start" } label: { Label(L("Start all", "Alle starten"), systemImage: "play.fill") }
                Button { pending = "saveworld" } label: { Label(L("Save all", "Alle speichern"), systemImage: "square.and.arrow.down") }
                Button { pending = "update" } label: { Label(L("Update all", "Alle aktualisieren"), systemImage: "arrow.down.circle") }
                Button(role: .destructive) { pending = "stop" } label: { Label(L("Stop all", "Alle stoppen"), systemImage: "stop.fill") }
            } footer: {
                Text(L("Applies to all ARK servers. Stop and update warn the players 5 or 10 minutes before.",
                       "Gilt für alle ARK-Server. Stopp und Update warnen die Spieler 5 bzw. 10 Minuten vorher."))
            }
        }
        .navigationTitle(L("All ARK servers", "Alle ARK-Server"))
        .confirmationDialog(L("Run this for all ARK servers?", "Das für alle ARK-Server ausführen?"), isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible) {
            Button(L("Run", "Ausführen"), role: pending == "stop" ? .destructive : nil) {
                if let a = pending { Task { message = await model.send("api/alle", ["aktion": a]); await model.refresh() } }
            }
        }
        .messageAlert($message)
    }
}

/// Change the own password.
struct PasswordView: View {
    @EnvironmentObject var model: AppModel
    @State private var old = ""
    @State private var new1 = ""
    @State private var new2 = ""
    @State private var message: String?

    var body: some View {
        Form {
            SecureField(L("Current password", "Aktuelles Passwort"), text: $old)
            SecureField(L("New password (min. 8)", "Neues Passwort (mind. 8)"), text: $new1)
            SecureField(L("Repeat new password", "Neues Passwort wiederholen"), text: $new2)
            Button(L("Change password", "Passwort ändern")) {
                Task {
                    do {
                        try await model.postJSON("api/passwort", ["alt": old, "neu": new1])
                        Keychain.save(new1, account: model.userName)
                        message = L("Password changed.", "Passwort geändert.")
                        old = ""; new1 = ""; new2 = ""
                    } catch { message = error.localizedDescription }
                }
            }
            .disabled(old.isEmpty || new1.count < 8 || new1 != new2)
        }
        .navigationTitle(L("Password", "Passwort"))
        .messageAlert($message)
    }
}
