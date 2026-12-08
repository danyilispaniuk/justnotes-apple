import SwiftUI
#if os(macOS)
import AppKit
import QuartzCore
#endif

/// The app's color scheme, picked in the toolbar's Appearance menu and kept in
/// `UserDefaults` (`@AppStorage(Appearance.storageKey)`). `system` follows the device.
enum Appearance: String, CaseIterable, Identifiable {
    // The raw values are stored, so don't rename them.
    case system
    case light
    case dark

    static let storageKey = "appearance"

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var systemImage: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    /// The scheme to force, or nil to follow the device.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    #if os(macOS)
    /// On macOS the app's `NSApp.appearance` is set instead of `preferredColorScheme`:
    /// a window that `preferredColorScheme` made dark stays dark when it's set back to nil.
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    /// Sets the app's appearance. When `animated`, each window cross-fades from the old
    /// look to the new one instead of switching at once.
    @MainActor
    func apply(animated: Bool) {
        if animated {
            for window in NSApp.windows where window.isVisible {
                // The frame view also holds the toolbar; fall back to the content view.
                guard let layer = window.contentView?.superview?.layer ?? window.contentView?.layer else { continue }
                let fade = CATransition()
                fade.type = .fade
                fade.duration = 0.3
                fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                layer.add(fade, forKey: "appearanceFade")
            }
        }
        NSApp.appearance = nsAppearance
    }
    #endif
}
