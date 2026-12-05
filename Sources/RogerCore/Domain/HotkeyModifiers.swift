import Foundation

/// The modifiers a shortcut is defined by. Caps Lock, Fn and the numeric pad
/// flag are left out on purpose: arrow and function keys report Fn on their
/// own, and Caps Lock is a state, not part of a chord.
public struct HotkeyModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue & Self.all.rawValue
    }

    public static let control = HotkeyModifiers(rawValue: 1 << 0)
    public static let option = HotkeyModifiers(rawValue: 1 << 1)
    public static let shift = HotkeyModifiers(rawValue: 1 << 2)
    public static let command = HotkeyModifiers(rawValue: 1 << 3)

    private static let all = HotkeyModifiers(uncheckedRawValue: 0b1111)

    private init(uncheckedRawValue: Int) {
        self.rawValue = uncheckedRawValue
    }
}
