import Foundation
import Testing

@testable import RogerCore

struct ToggleHotkeyPreferenceTests {
    private func freshDefaults() -> UserDefaults {
        let suite = "roger.tests.toggleHotkey.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func liefertOhneGespeichertenWertControlEsc() {
        #expect(ToggleHotkeyPreference(defaults: freshDefaults()).shortcut == .controlEsc)
    }

    @Test func merktSichDenShortcut() throws {
        let defaults = freshDefaults()
        let shortcut = try ToggleShortcut(keyCode: 15, modifiers: [.control, .option])
        ToggleHotkeyPreference(defaults: defaults).store(shortcut)
        #expect(ToggleHotkeyPreference(defaults: defaults).shortcut == shortcut)
    }

    @Test func fälltBeiUngültigemWertAufDenStandardZurück() {
        let defaults = freshDefaults()
        defaults.set(96, forKey: "com.mbr.roger.toggleHotkey.keyCode")
        defaults.set(0, forKey: "com.mbr.roger.toggleHotkey.modifiers")
        #expect(ToggleHotkeyPreference(defaults: defaults).shortcut == .controlEsc)
    }
}
