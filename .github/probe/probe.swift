// Small test app for the GitHub Mac: does a SwiftUI window open at launch on the build machine?
// Compiled with different flags (MENU, SETTINGS) by .github/workflows/macos.yml.
import AppKit
import SwiftUI

@main
struct ProbeApp: App {
    @NSApplicationDelegateAdaptor(ProbeDelegate.self) var delegate

    var body: some Scene {
        WindowGroup("Probe", id: "main") {
            Text("Hello").frame(width: 300, height: 200)
        }
        #if MENU
        MenuBarExtra("Probe", systemImage: "star") { Button("Item") {} }
        #endif
        #if SETTINGS
        Settings { Text("Settings") }
        #endif
    }
}

final class ProbeDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            print("windows: " + NSApp.windows.map { "\(type(of: $0)) \(Int($0.frame.width))x\(Int($0.frame.height)) visible=\($0.isVisible)" }.joined(separator: ", "))
            NSApp.terminate(nil)
        }
    }
}
