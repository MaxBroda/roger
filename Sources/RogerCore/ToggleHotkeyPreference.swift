import Foundation

/// Remembers the toggle shortcut across launches. Same shape as
/// ``LLMHotkeyPreference``.
///
/// `@unchecked Sendable`: `UserDefaults` is thread-safe but not annotated as such.
public struct ToggleHotkeyPreference: @unchecked Sendable {
    private static let keyCodeKey = "com.mbr.roger.toggleHotkey.keyCode"
    private static let modifiersKey = "com.mbr.roger.toggleHotkey.modifiers"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// A stored pair that is no longer valid falls back to the default rather
    /// than leaving Roger without a toggle shortcut.
    public var shortcut: ToggleShortcut {
        guard let keyCode = defaults.object(forKey: Self.keyCodeKey) as? Int,
              let modifiers = defaults.object(forKey: Self.modifiersKey) as? Int,
              let shortcut = try? ToggleShortcut(
                  keyCode: UInt16(truncatingIfNeeded: keyCode),
                  modifiers: HotkeyModifiers(rawValue: modifiers)
              )
        else { return .controlEsc }
        return shortcut
    }

    public func store(_ shortcut: ToggleShortcut) {
        defaults.set(Int(shortcut.keyCode), forKey: Self.keyCodeKey)
        defaults.set(shortcut.modifiers.rawValue, forKey: Self.modifiersKey)
    }
}
