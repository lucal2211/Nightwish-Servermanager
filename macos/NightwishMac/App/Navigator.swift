import SwiftUI

/// Entries of the sidebar. Same order as the navigation of the web interface.
enum SidebarItem: Hashable {
    case dashboard
    /// Server list of one game (for ARK: "Overview").
    case game(String)
    case arkHistory, arkPlayers, arkMessage, arkManage
    case users, rootRestart, maintenance, weeklyReport, updates, apiKeys
}

/// What the main window shows: the sidebar selection and the pages opened from it.
@MainActor
final class Navigator: ObservableObject {
    @Published var section: SidebarItem? = .dashboard {
        didSet { if oldValue != section { path = NavigationPath() } }
    }
    @Published var path = NavigationPath()

    func go(_ item: SidebarItem) { section = item }

    /// Opens the detail page of a server (from the menu bar, a notification or the dashboard).
    func open(_ server: GameServer) {
        section = .game(server.game)
        var p = NavigationPath()
        p.append(ServerRoute(id: server.id))
        path = p
    }
}

extension Games {
    /// SF Symbol for the sidebar.
    static func icon(_ id: String) -> String {
        switch id {
        case "ark": return "lizard"
        case "minecraft": return "cube"
        case "palworld": return "pawprint"
        case "fs25": return "leaf"
        case "7d2d": return "flame"
        case "subnautica": return "drop"
        case "valheim": return "shield.lefthalf.filled"
        case "enshrouded": return "cloud.fog"
        case "satisfactory": return "gearshape.2"
        case "pz": return "cross.case"
        case "vrising": return "moon.stars"
        case "conan": return "hammer"
        case "rust": return "wrench.and.screwdriver"
        default: return "gamecontroller"
        }
    }
}

extension GameServer {
    var statusText: String {
        if phase == "startet" { return L("Starting…", "Startet …") }
        if !phase.isEmpty { return L("Stopping…", "Stoppt …") }
        if maintenance { return L("Maintenance", "Wartung") }
        if !online { return L("Offline", "Aus") }
        return responding ? L("Online", "Online") : L("Not responding", "Antwortet nicht")
    }

    var statusColor: Color {
        if !phase.isEmpty || maintenance { return .orange }
        if !online { return .secondary }
        return responding ? .green : .orange
    }

    var playersText: String {
        guard online else { return "–" }
        return "\(players)" + (maxPlayers.map { " / \($0)" } ?? "")
    }
}
