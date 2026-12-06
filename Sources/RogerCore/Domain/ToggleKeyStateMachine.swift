import Carbon.HIToolbox
import Foundation

/// The rules of ``ToggleKeyMonitor``, without the event tap.
public struct ToggleKeyStateMachine: Sendable {
    public enum Input: Sendable {
        case keyDown(keyCode: UInt16, modifiers: HotkeyModifiers, isAutorepeat: Bool, isSynthetic: Bool)
        case keyUp(keyCode: UInt16)
        case tapDisabled
    }

    public enum Effect: Equatable, Sendable {
        case reEnableTap
        case emit(HotkeyEvent)
    }

    public struct Decision: Equatable, Sendable {
        public let passesThrough: Bool
        public let effects: [Effect]

        static let pass = Decision(passesThrough: true, effects: [])
        static func swallow(_ effects: [Effect]) -> Decision {
            Decision(passesThrough: false, effects: effects)
        }
    }

    static let escapeKeyCode = UInt16(kVK_Escape)

    private(set) var shortcut: ToggleShortcut
    private(set) var isCancelArmed = false
    private(set) var isSuspended = false
    /// Keys whose press we took. Their repeats and release are ours too, whatever
    /// the modifiers say by then, so Control released first leaves no lone Esc-up.
    private(set) var swallowedKeys: Set<UInt16> = []

    public init(shortcut: ToggleShortcut) {
        self.shortcut = shortcut
    }

    public mutating func handle(_ input: Input) -> Decision {
        switch input {
        case .tapDisabled:
            swallowedKeys.removeAll()
            return Decision(passesThrough: true, effects: [.reEnableTap])

        case let .keyDown(keyCode, modifiers, isAutorepeat, isSynthetic):
            if swallowedKeys.contains(keyCode) { return .swallow([]) }
            guard !isSynthetic, !isSuspended, !isAutorepeat else { return .pass }
            if shortcut.matches(keyCode: keyCode, modifiers: modifiers) {
                swallowedKeys.insert(keyCode)
                return .swallow([.emit(.pressBegan)])
            }
            if isCancelArmed, keyCode == Self.escapeKeyCode, modifiers.isEmpty {
                swallowedKeys.insert(keyCode)
                return .swallow([.emit(.cancelRequested)])
            }
            return .pass

        case let .keyUp(keyCode):
            guard swallowedKeys.remove(keyCode) != nil else { return .pass }
            return .swallow([])
        }
    }

    public mutating func setCancelArmed(_ armed: Bool) {
        isCancelArmed = armed
    }

    public mutating func setSuspended(_ suspended: Bool) {
        isSuspended = suspended
    }

    public mutating func rebind(to newShortcut: ToggleShortcut) {
        shortcut = newShortcut
    }

    /// Keeps `isSuspended`: it is set from outside and must survive a tap restart.
    public mutating func reset() {
        isCancelArmed = false
        swallowedKeys.removeAll()
    }
}
