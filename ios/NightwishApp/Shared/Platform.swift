import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// Small helpers so the shared screens compile for iPhone/iPad and for the Mac.

#if os(iOS)
typealias KeyboardKind = UIKeyboardType
#else
/// The Mac has no on-screen keyboard; the kinds only exist so shared code compiles.
enum KeyboardKind { case `default`, numberPad, decimalPad, numbersAndPunctuation, URL }
#endif

extension View {
    /// No automatic capitals (iOS). On the Mac there is nothing to turn off.
    @ViewBuilder func noAutocaps() -> some View {
        #if os(iOS)
        self.textInputAutocapitalization(.never)
        #else
        self
        #endif
    }

    /// Small navigation title (iOS). Mac windows always show the title in the toolbar.
    @ViewBuilder func inlineTitle() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    /// Keyboard layout for a text field (iOS only).
    @ViewBuilder func keyboard(_ kind: KeyboardKind) -> some View {
        #if os(iOS)
        self.keyboardType(kind)
        #else
        self
        #endif
    }
}

/// Copies text to the clipboard.
func copyToClipboard(_ text: String) {
    #if os(iOS)
    UIPasteboard.general.string = text
    #else
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    #endif
}

/// Short "done" vibration on iPhone; nothing on the Mac.
func feedbackSuccess() {
    #if os(iOS)
    UINotificationFeedbackGenerator().notificationOccurred(.success)
    #endif
}

/// iPhone tabs need their own navigation stack; in the Mac window the detail column already has one.
struct OwnStack<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        #if os(iOS)
        NavigationStack { content() }
        #else
        content()
        #endif
    }
}

var isMac: Bool {
    #if os(macOS)
    true
    #else
    false
    #endif
}
