import SwiftUI
import Testing
@testable import JustNotes

struct AppearanceTests {
    @Test func systemFollowsTheDevice() {
        #expect(Appearance.system.colorScheme == nil)
    }

    @Test func lightAndDarkForceTheirScheme() {
        #expect(Appearance.light.colorScheme == .light)
        #expect(Appearance.dark.colorScheme == .dark)
    }

    #if os(macOS)
    @Test func macUsesAppKitAppearances() {
        #expect(Appearance.system.nsAppearance == nil)
        #expect(Appearance.light.nsAppearance?.name == .aqua)
        #expect(Appearance.dark.nsAppearance?.name == .darkAqua)
    }
    #endif

    /// The raw values are saved in UserDefaults, so changing them would lose the user's choice.
    @Test func storedValuesStayTheSame() {
        #expect(Appearance.allCases.map(\.rawValue) == ["system", "light", "dark"])
        #expect(Appearance(rawValue: "dark") == .dark)
        #expect(Appearance(rawValue: "unknown") == nil)
    }
}
