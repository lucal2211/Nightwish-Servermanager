import AppKit
import SwiftUI

// Demo mode for the screenshots the GitHub build takes: start with "-demo YES".
// Every option needs a value: a lone word after the options is opened as a document, and then macOS shows no main window.
// Optional: "-page <game>" opens a game's server list, "-open <server id>" a server.
// Nothing here talks to a server.

enum LaunchOptions {
    static let args = ProcessInfo.processInfo.arguments

    static var demo: Bool { args.contains("-demo") }

    static func value(_ key: String) -> String? {
        guard let i = args.firstIndex(of: key), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}

extension AppModel {
    static func forLaunch() -> AppModel {
        let m = AppModel()
        if LaunchOptions.demo { m.loadDemo() }
        return m
    }

    func loadDemo() {
        demo = true
        signedIn = true
        locked = false
        games = ["ark", "minecraft", "palworld", "7d2d"]
        permissions = Permissions(rights: ["admin"])
        backend = BackendInfo(api: 1, funktionen: [], pro: true, edition: "pro")
        lastUpdate = Date()
        let now = Date()
        func ark(_ name: String, _ map: String, _ port: Int, _ on: Bool, _ players: Int, _ hours: Double, update: String = "") -> GameServer {
            GameServer(id: "ark:\(name)", game: "ark", key: name, name: name, online: on, responding: on, phase: "", players: on ? players : 0, maxPlayers: 70,
                       detail: "\(map) · Port \(port)", uptimeSince: on ? now.addingTimeInterval(-hours * 3600) : nil, version: "83.21", updateStatus: update, wanted: on ? "an" : "aus")
        }
        servers = [
            ark("TheIsland", "TheIsland_WP", 7777, true, 12, 26),
            ark("ScorchedEarth", "ScorchedEarth_WP", 7779, true, 4, 3.5),
            ark("Aberration", "Aberration_WP", 7781, false, 0, 0),
            ark("Extinction", "Extinction_WP", 7783, true, 0, 50, update: "update"),
            ark("Ragnarok", "Ragnarok_WP", 7785, true, 7, 12),
            ark("Valguero", "Valguero_WP", 7787, false, 0, 0),
            ark("Dragontopia", "Dragontopia_WP", 7830, true, 3, 7),
            GameServer(id: "mc1", game: "minecraft", key: "mc1", name: "Survival", online: true, responding: true, phase: "", players: 5, maxPlayers: 20,
                       detail: "world · Port 25565", uptimeSince: now.addingTimeInterval(-9000), version: "1.21.4", updateStatus: "", wanted: "an"),
            GameServer(id: "mc2", game: "minecraft", key: "mc2", name: "Creative", online: false, responding: false, phase: "", players: 0, maxPlayers: 20,
                       detail: "creative · Port 25566", uptimeSince: nil, version: "1.21.4", updateStatus: "", wanted: "aus"),
            GameServer(id: "pal1", game: "palworld", key: "pal1", name: "Palpagos", online: true, responding: true, phase: "", players: 2, maxPlayers: 32,
                       detail: "Port 8211", uptimeSince: now.addingTimeInterval(-40000), version: "0.5.1", updateStatus: "", wanted: "an"),
            GameServer(id: "7d1", game: "7d2d", key: "7d1", name: "Navezgane", online: false, responding: false, phase: "startet", players: 0, maxPlayers: 8,
                       detail: "Navezgane · Port 26900", uptimeSince: nil, version: "1.2", updateStatus: "", wanted: "an"),
        ]
    }
}

extension Navigator {
    static func forLaunch() -> Navigator {
        let n = Navigator()
        guard LaunchOptions.demo else { return n }
        if let g = LaunchOptions.value("-page") { n.section = g == "dashboard" ? .dashboard : .game(g) }
        if let id = LaunchOptions.value("-open") {
            n.section = .game(id.hasPrefix("ark:") ? "ark" : "minecraft")
            var p = NavigationPath()
            p.append(ServerRoute(id: id))
            n.path = p
        }
        return n
    }
}

/// "-shot <name>": after a few seconds the app saves a picture of its own window
/// (Documents/<name>.png in its container) and quits. Used by the GitHub build.
@MainActor
enum DemoShot {
    static func scheduleIfRequested() {
        guard LaunchOptions.demo, let name = LaunchOptions.value("-shot") else { return }
        if LaunchOptions.value("-dark") == "YES" { NSApp.appearance = NSAppearance(named: .darkAqua) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            func list() -> String { NSApp.windows.map { "\($0.title) \(type(of: $0)) \(Int($0.frame.width))x\(Int($0.frame.height)) visible=\($0.isVisible)" }.joined(separator: ", ") }
            print("active=\(NSApp.isActive) policy=\(NSApp.activationPolicy().rawValue) windows: \(list())")
            var main = NSApp.windows.filter({ $0.frame.width > 400 }).max(by: { $0.frame.width < $1.frame.width })
            if main == nil {
                // no main window: ask SwiftUI for one like File → New Window would
                let ok = NSApp.sendAction(#selector(NSResponder.newWindowForTab(_:)), to: nil, from: nil)
                print("newWindowForTab sent=\(ok)")
                RunLoop.main.run(until: Date().addingTimeInterval(2))
                print("after: \(list())")
                main = NSApp.windows.filter({ $0.frame.width > 400 }).max(by: { $0.frame.width < $1.frame.width })
            }
            guard let w = main else {
                print("no window")
                NSApp.terminate(nil)
                return
            }
            w.makeKeyAndOrderFront(nil)
            w.setFrame(NSRect(x: 0, y: 0, width: 1180, height: 720), display: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                let view = w.contentView?.superview ?? w.contentView!
                if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: rep)
                    let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    let url = dir.appendingPathComponent("\(name).png")
                    do {
                        try rep.representation(using: .png, properties: [:])?.write(to: url)
                        print("shot: \(url.path)")
                    } catch {
                        print("shot failed: \(error)")
                    }
                }
                NSApp.terminate(nil)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { DemoShot.scheduleIfRequested() }
    }
}