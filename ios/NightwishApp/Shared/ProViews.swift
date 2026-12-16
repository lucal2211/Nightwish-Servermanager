import SwiftUI

// Pro features are unlocked by a license of the connected Servermanager, never inside the app.
// The app sells nothing, so it must not link to a purchase page or ask the user to buy (App Store guideline 3.1.3).

/// Shows `content` when the connected Servermanager has Pro, otherwise a neutral note.
struct ProGate<Content: View>: View {
    @EnvironmentObject var model: AppModel
    let feature: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        if model.backend.pro {
            content()
        } else {
            ProLockedView(feature: feature)
        }
    }
}

struct ProBadge: View {
    var body: some View {
        Text("PRO")
            .font(.caption2.weight(.heavy))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Brand.gold, in: Capsule())
            .foregroundStyle(Brand.background)
    }
}

struct ProLockedView: View {
    let feature: String

    var body: some View {
        ContentUnavailableView {
            Label(feature, systemImage: "lock.fill")
        } description: {
            Text(L("This feature is not enabled on the connected Servermanager.",
                   "Diese Funktion ist mit dem verbundenen Servermanager nicht freigeschaltet."))
        }
    }
}
