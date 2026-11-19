import SwiftUI

extension Color {
    /// Background for note cards: a soft gray on iPhone and iPad, the control background on macOS.
    static var cardBackground: Color {
        #if os(macOS)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color(uiColor: .secondarySystemBackground)
        #endif
    }
}
