import Foundation

/// The push-to-talk rules of ``HoldKeyMonitor``, without the event tap.
public struct HoldKeyStateMachine: Sendable {
    public enum Input: Sendable {
        case keyDown(
            keyCode: UInt16,
            modifiers: HotkeyModifiers = [],
            isAutorepeat: Bool,
            isSynthetic: Bool
        )
        case keyUp(keyCode: UInt16, isSynthetic: Bool)
        /// macOS disabled the tap; every event of the stall is lost, a keyUp included.
        case tapDisabled
    }

    public enum Effect: Equatable, Sendable {
        case reEnableTap
        case startHoldTimer
        case cancelHoldTimer
        case replayShortPress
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

    private var binding: HotkeyBinding
    private(set) var isKeyDown = false
    private(set) var isDictating = false
    private(set) var isSuspended = false
    /// Ends the replay loop if the marker on a replayed event gets lost.
    private(set) var pendingReplays = 0

    public init(binding: HotkeyBinding) {
        self.binding = binding
    }

    var keyCode: UInt16 { binding.keyCode }
    var holdThreshold: Duration { binding.holdThreshold }

    public mutating func handle(_ input: Input) -> Decision {
        switch input {
        case .tapDisabled:
            return Decision(passesThrough: true, effects: [.reEnableTap] + abandonPress())

        case let .keyDown(keyCode, modifiers, isAutorepeat, isSynthetic):
            guard !isSuspended, keyCode == binding.keyCode else { return .pass }
            guard !consumeReplay(isSynthetic: isSynthetic) else { return .pass }
            if isKeyDown { return .swallow([]) }
            guard modifiers == binding.modifiers, !isAutorepeat else { return .pass }
            isKeyDown = true
            return .swallow([.startHoldTimer])

        case let .keyUp(keyCode, isSynthetic):
            guard !isSuspended, keyCode == binding.keyCode else { return .pass }
            guard !consumeReplay(isSynthetic: isSynthetic) else { return .pass }
            // The press was not ours (Control+Esc, say): its release belongs to that app.
            guard isKeyDown else { return .pass }
            isKeyDown = false
            var effects: [Effect] = [.cancelHoldTimer]
            if isDictating {
                isDictating = false
                effects.append(.emit(.pressEnded))
            } else if binding.replaysShortPress {
                effects.append(.replayShortPress)
            }
            return .swallow(effects)
        }
    }

    public mutating func holdThresholdElapsed() -> Effect? {
        guard isKeyDown, !isDictating else { return nil }
        isDictating = true
        return .emit(.pressBegan)
    }

    public mutating func expectReplay() {
        pendingReplays += 1
    }

    /// A replayed event never came back; without this a later real press is swallowed.
    public mutating func replayResetElapsed() {
        pendingReplays = 0
    }

    /// Ends a dictation running on the old key, whose release would never be heard.
    public mutating func rebind(to newBinding: HotkeyBinding) -> [Effect] {
        guard newBinding != binding else { return [] }
        binding = newBinding
        return abandonPress()
    }

    public mutating func setSuspended(_ suspended: Bool) -> [Effect] {
        guard suspended != isSuspended else { return [] }
        isSuspended = suspended
        return suspended ? abandonPress() : []
    }

    /// For teardown: emits no `.pressEnded`, the caller closes the stream itself.
    public mutating func reset() {
        isKeyDown = false
        isDictating = false
        isSuspended = false
        pendingReplays = 0
    }

    private mutating func consumeReplay(isSynthetic: Bool) -> Bool {
        guard isSynthetic || pendingReplays > 0 else { return false }
        pendingReplays = max(0, pendingReplays - 1)
        return true
    }

    private mutating func abandonPress() -> [Effect] {
        isKeyDown = false
        pendingReplays = 0
        var effects: [Effect] = [.cancelHoldTimer]
        if isDictating {
            isDictating = false
            effects.append(.emit(.pressEnded))
        }
        return effects
    }
}
