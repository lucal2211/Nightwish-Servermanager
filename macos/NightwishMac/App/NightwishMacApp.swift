import AppKit
import SwiftUI

@main
struct NightwishMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel.forLaunch()
    @StateObject private var nav = Navigator.forLaunch()
    @StateObject private var watcher = ServerWatcher()
    @AppStorage("showMenuBarIcon") private var showMenuBarIcon = true

    init() {
        // On the Mac the Touch ID lock is opt-in (Settings → General).
        UserDefaults.standard.register(defaults: ["useFaceID": false, "showMenuBarIcon": true, "notifyServerDown": true])
    }

    var body: some Scene {
        // WindowGroup (not Window): the standard main window, always opened at launch and when the Dock icon is clicked
        WindowGroup("Nightwish Servermanager", id: "main") {
            #if PROBE_SIMPLE
            Text("probe").frame(width: 300, height: 200)
            #else
            MacRootView()
                .environmentObject(model)
                .environmentObject(nav)
                .environmentObject(watcher)
                .frame(minWidth: 920, minHeight: 580)
                .task { if !model.demo { watcher.attach(model) } }
                .onAppear { if model.demo { NSApp.activate(ignoringOtherApps: true) } }
            #endif
        }
        #if !PROBE_NOSIZE
        .defaultSize(width: 1240, height: 780)
        #endif
        #if !PROBE_NOCOMMANDS
        .commands { MacCommands(model: model, nav: nav) }
        #endif

        Settings {
            MacSettingsView()
                .environmentObject(model)
                .environmentObject(watcher)
        }

        #if !PROBE_NOMENU
        MenuBarExtra(isInserted: $showMenuBarIcon) {
            MenuBarContent()
                .environmentObject(model)
                .environmentObject(nav)
        } label: {
            Image(systemName: "server.rack")
                .task { if !model.demo { watcher.attach(model) } }
        }
        #endif
    }
}
/// Main menu: refresh, go to sections, lock.
struct MacCommands: Commands {
    @ObservedObject var model: AppModel
    @ObservedObject var nav: Navigator

    var body: some Commands {
        SidebarCommands()
        CommandGroup(after: .toolbar) {
            Button(L("Refresh", "Aktualisieren")) { Task { await model.refresh() } }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!model.signedIn || model.locked)
            Divider()
        }
        CommandMenu(L("Go", "Gehe zu")) {
            Button("Dashboard") { nav.go(.dashboard) }
                .keyboardShortcut("1", modifiers: .command)
            ForEach(Array(model.games.enumerated()), id: \.element) { i, g in
                if i < 8 {
                    Button(Games.title(g)) { nav.go(.game(g)) }
                        .keyboardShortcut(KeyEquivalent(Character(String(i + 2))), modifiers: .command)
                } else {
                    Button(Games.title(g)) { nav.go(.game(g)) }
                }
            }
            if model.games.contains("ark") {
                Divider()
                Button(L("ARK players", "ARK-Spieler")) { nav.go(.arkPlayers) }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                Button(L("Send message", "Nachricht senden")) { nav.go(.arkMessage) }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
            }
        }
        CommandGroup(after: .appSettings) {
            Button(L("Lock", "Sperren")) { model.locked = true }
                .keyboardShortcut("l", modifiers: [.command, .control])
                .disabled(!model.signedIn || !model.useFaceID)
        }
    }
}
