import SwiftUI
#if os(macOS)
import AppKit
#endif

enum Brand {
    static let gold = Color(red: 232 / 255, green: 182 / 255, blue: 64 / 255)
    static let background = Color(red: 7 / 255, green: 29 / 255, blue: 42 / 255)
    static let card = Color(red: 14 / 255, green: 44 / 255, blue: 62 / 255)

    /// Background of dashboard tiles: the dark brand card on iPhone, the system's control colour on the Mac (follows light/dark mode).
    static var tile: Color {
        #if os(macOS)
        Color(nsColor: .controlBackgroundColor)
        #else
        card
        #endif
    }

    /// Background behind console and log text.
    static var code: Color {
        #if os(macOS)
        Color(nsColor: .textBackgroundColor)
        #else
        Color.black.opacity(0.35)
        #endif
    }
}

/// Very small DE/EN helper: German if the device's first language is German, otherwise English.
func L(_ en: String, _ de: String) -> String {
    (Locale.preferredLanguages.first ?? "en").hasPrefix("de") ? de : en
}
