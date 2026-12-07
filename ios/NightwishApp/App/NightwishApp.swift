import SwiftUI

@main
struct NightwishApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var store = Store()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .tint(Brand.gold)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { model.lockIfNeeded() }
            if phase == .active { model.unlockIfNeeded() }
        }
    }
}
