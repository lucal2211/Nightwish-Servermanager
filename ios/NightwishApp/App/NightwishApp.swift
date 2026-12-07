import SwiftUI

@main
struct NightwishApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .tint(Brand.gold)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { model.lockIfNeeded() }
            if phase == .active { model.unlockIfNeeded() }
        }
    }
}
