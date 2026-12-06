import Carbon.HIToolbox
import Foundation

public struct HotkeyBinding: Equatable, Sendable {
    /// Virtual key code (Carbon `kVK_*`).
    public let keyCode: UInt16
    public let holdThreshold: Duration
    public let replaysShortPress: Bool
    /// Must match exactly: with `[]`, Control+Esc is not the Esc binding.
    public let modifiers: HotkeyModifiers

    public init(
        keyCode: UInt16,
        holdThreshold: Duration,
        replaysShortPress: Bool,
        modifiers: HotkeyModifiers = []
    ) {
        self.keyCode = keyCode
        self.holdThreshold = holdThreshold
        self.replaysShortPress = replaysShortPress
        self.modifiers = modifiers
    }

    public static let escHold = HotkeyBinding(
        keyCode: UInt16(kVK_Escape),
        holdThreshold: .milliseconds(220),
        replaysShortPress: true
    )

    /// Every key but a modifier has a job of its own that a short press must keep.
    public static func needsReplay(keyCode: UInt16) -> Bool {
        !modifierKeyCodes.contains(keyCode)
    }

    private static let modifierKeyCodes: Set<UInt16> = Set([
        kVK_Shift, kVK_RightShift, kVK_Control, kVK_RightControl, kVK_Option, kVK_RightOption,
        kVK_Command, kVK_RightCommand, kVK_CapsLock, kVK_Function,
    ].map { UInt16($0) })

    public enum UnusableReason {
        /// Bind `A` and every typed `A` waits out the hold time.
        case typingKey
        /// A bare modifier only emits `flagsChanged`, never the `keyDown`/`keyUp` the tap watches.
        case modifierOnly
    }

    public static func unusableReason(keyCode: UInt16) -> UnusableReason? {
        if typingKeyCodes.contains(keyCode) { return .typingKey }
        if modifierKeyCodes.contains(keyCode) { return .modifierOnly }
        return nil
    }

    public static func isUsable(keyCode: UInt16) -> Bool {
        unusableReason(keyCode: keyCode) == nil
    }

    /// Letters, digits, punctuation, space, delete and return.
    private static let typingKeyCodes: Set<UInt16> = {
        var codes: Set<UInt16> = [
            0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17,
            19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35,
            37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 50,
        ]
        codes.formUnion([36, 48, 49, 51, 52, 76])
        return codes
    }()
}

public extension Duration {
    var timeInterval: TimeInterval {
        let (seconds, attoseconds) = components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / 1e18
    }
}
