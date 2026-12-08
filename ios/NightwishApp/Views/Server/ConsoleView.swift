import SwiftUI

/// Live console: the server's log, refreshed every 3 seconds, and a command line (RCON / server console).
struct ConsoleView: View {
    @EnvironmentObject var model: AppModel
    let server: GameServer

    @State private var lines: [String] = []
    @State private var answers: [String] = []
    @State private var command = ""
    @State private var filter = ""
    @State private var error: String?
    @State private var sending = false
    @State private var paused = false
    @FocusState private var focused: Bool

    private var canSend: Bool { model.permissions.canControl && model.permissions.canManage && GameCapabilities.of(server.game).command }

    var body: some View {
        VStack(spacing: 0) {
            if let e = error { ErrorRow(text: e).padding(8) }
            LogLinesView(lines: lines + answers, filter: filter)
            if canSend {
                HStack(spacing: 8) {
                    TextField(server.game == "ark" ? L("RCON command, e.g. ListPlayers", "RCON-Befehl, z. B. ListPlayers")
                                                   : L("Command", "Befehl"), text: $command)
                        .font(.system(.body, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focused)
                        .submitLabel(.send)
                        .onSubmit { sendCommand() }
                    Button { sendCommand() } label: {
                        if sending { ProgressView() } else { Image(systemName: "paperplane.fill") }
                    }
                    .disabled(command.trimmingCharacters(in: .whitespaces).isEmpty || sending)
                }
                .padding(10)
                .background(.bar)
            }
        }
        .navigationTitle(L("Console", "Konsole"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $filter, prompt: L("Filter lines", "Zeilen filtern"))
        .toolbar {
            Button { paused.toggle() } label: { Image(systemName: paused ? "play.fill" : "pause.fill") }
        }
        .task {
            while !Task.isCancelled {
                if !paused { await load() }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func load() async {
        do {
            let r: JSON
            if server.game == "ark" {
                r = try await model.getJSON("api/serverlog?server=\(q(server.key))&art=server")
            } else {
                r = try await model.getJSON("api/spiel/konsole?id=\(q(server.key))")
            }
            lines = strings(r["zeilen"])
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func sendCommand() {
        let cmd = command.trimmingCharacters(in: .whitespaces)
        guard !cmd.isEmpty else { return }
        sending = true
        Task {
            do {
                let r: JSON
                if server.game == "ark" {
                    r = try await model.postJSON("api/arkbefehl", ["server": server.key, "befehl": cmd])
                } else {
                    r = try await model.postJSON("api/spiel/befehl", ["id": server.key, "befehl": cmd])
                }
                let answer = str(r["antwort"]).trimmingCharacters(in: .whitespacesAndNewlines)
                answers.append("> \(cmd)")
                answers += answer.isEmpty ? [L("(no answer)", "(keine Antwort)")] : answer.components(separatedBy: .newlines)
                command = ""
            } catch {
                answers.append("> \(cmd)")
                answers.append("! \(error.localizedDescription)")
            }
            sending = false
            focused = true
        }
    }
}
