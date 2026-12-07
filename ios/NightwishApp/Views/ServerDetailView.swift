import SwiftUI

/// Detail page of one server. Header and start/stop/restart are free; the sub pages are Pro.
/// The sub pages are filled in phase 1 to 5; until then they show what is coming.
struct ServerDetailView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var store: Store
    let serverID: String

    var body: some View {
        Group {
            if let s = model.server(serverID) {
                content(s)
            } else {
                ContentUnavailableView(L("Server not found", "Server nicht gefunden"), systemImage: "server.rack")
            }
        }
        .refreshable { await model.refresh() }
    }

    @ViewBuilder private func content(_ s: GameServer) -> some View {
        let caps = GameCapabilities.of(s.game)
        List {
            Section {
                HStack(spacing: 12) {
                    StatusDot(server: s, size: 14)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Games.title(s.game)).font(.caption).foregroundStyle(.secondary)
                        Text(serverSubtitle(s)).font(.subheadline)
                    }
                }
                if !s.version.isEmpty { LabeledContent("Version", value: s.version) }
                if s.online && !uptimeText(s.uptimeSince).isEmpty {
                    LabeledContent(L("Running for", "Läuft seit"), value: uptimeText(s.uptimeSince))
                }
                if model.canControl {
                    ServerActions(server: s, large: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Section {
                if caps.players && model.permissions.canSeePlayers {
                    proLink(L("Players", "Spieler"), "person.2", phase: 1)
                }
                if caps.console && model.permissions.canManage {
                    proLink(L("Console", "Konsole"), "terminal", phase: 1)
                }
                if caps.backups && model.permissions.canManage {
                    proLink("Backups", "externaldrive", phase: 2)
                }
                if caps.settings && model.permissions.canManage {
                    proLink(L("Settings", "Einstellungen"), "slider.horizontal.3", phase: 3)
                }
                if caps.mods && model.permissions.canManage {
                    proLink("Mods", "puzzlepiece.extension", phase: 5)
                }
                if caps.files && model.permissions.canManage {
                    proLink(L("Files", "Dateien"), "folder", phase: 5)
                }
            } header: {
                HStack {
                    Text(L("Manage", "Verwalten"))
                    if !store.isPro { Spacer(); ProBadge() }
                }
            }
        }
        .navigationTitle(s.name)
    }

    private func proLink(_ title: String, _ icon: String, phase: Int) -> some View {
        NavigationLink {
            ProGate(feature: title) {
                ContentUnavailableView(title, systemImage: icon,
                                       description: Text(L("Coming in phase \(phase) of the native app.", "Kommt in Phase \(phase) der nativen App.")))
            }
            .navigationTitle(title)
        } label: {
            Label(title, systemImage: icon)
        }
    }
}
