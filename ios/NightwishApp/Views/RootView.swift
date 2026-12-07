import SwiftUI

/// Top-level sections. iPhone shows them as tabs, iPad as a sidebar.
enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case servers, manager, settings

    var id: Self { self }

    var title: String {
        switch self {
        case .servers: return L("Servers", "Server")
        case .manager: return "Manager"
        case .settings: return L("Settings", "Einstellungen")
        }
    }

    var icon: String {
        switch self {
        case .servers: return "server.rack"
        case .manager: return "slider.horizontal.3"
        case .settings: return "gearshape"
        }
    }

    @MainActor @ViewBuilder var content: some View {
        switch self {
        case .servers: ServersView()
        case .manager: ManagerTab()
        case .settings: SettingsView()
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        Group {
            if !model.signedIn {
                LoginView()
            } else if model.locked {
                LockView()
            } else if sizeClass == .regular {
                SidebarRoot()
            } else {
                TabRoot()
            }
        }
        .task { if model.signedIn && !model.locked { await model.refresh(); model.startAutoRefresh() } }
    }
}

/// iPhone (and iPad in narrow Split View): tabs at the bottom.
struct TabRoot: View {
    var body: some View {
        TabView {
            ForEach(AppSection.allCases) { s in
                s.content.tabItem { Label(s.title, systemImage: s.icon) }
            }
        }
    }
}

/// iPad: sidebar on the left, the chosen section on the right.
struct SidebarRoot: View {
    @State private var section: AppSection? = .servers

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $section) { s in
                Label(s.title, systemImage: s.icon)
            }
            .navigationTitle("Nightwish")
        } detail: {
            (section ?? .servers).content
        }
    }
}

/// The full web manager, Pro only. Replaced by native pages step by step and removed in phase 5.
struct ManagerTab: View {
    var body: some View {
        NavigationStack {
            ProGate(feature: L("the full manager", "den vollen Manager")) {
                ManagerWebView()
            }
            .navigationTitle("Manager")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
