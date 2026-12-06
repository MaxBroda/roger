import Foundation

/// The key chord that starts and ends a toggle recording. Unlike the hold keys
/// it is swallowed outright, so it needs a modifier: a bare key would be taken
/// away from every app.
public struct ToggleShortcut: Equatable, Sendable {
    public enum Invalid: Error, Equatable {
        case missingModifier
        /// Only ever produces `flagsChanged`, which the tap does not see.
        case modifierOnly
    }

    public let keyCode: UInt16
    public let modifiers: HotkeyModifiers

    public init(keyCode: UInt16, modifiers: HotkeyModifiers) throws {
        if HotkeyBinding.unusableReason(keyCode: keyCode) == .modifierOnly {
            throw Invalid.modifierOnly
        }
        guard !modifiers.isEmpty else { throw Invalid.missingModifier }
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Control+Esc: Command+Esc is taken by the system, Option+Esc opens word
    /// completion in text fields.
    public static let controlEsc = ToggleShortcut(validKeyCode: 53, modifiers: .control)

    private init(validKeyCode: UInt16, modifiers: HotkeyModifiers) {
        self.keyCode = validKeyCode
        self.modifiers = modifiers
    }

    public func matches(keyCode: UInt16, modifiers: HotkeyModifiers) -> Bool {
        keyCode == self.keyCode && modifiers == self.modifiers
    }
}
