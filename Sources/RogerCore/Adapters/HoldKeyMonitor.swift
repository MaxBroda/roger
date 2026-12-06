// `CGEvent` is not Sendable, even though the tap callback runs on one thread.
@preconcurrency import CoreGraphics
import Foundation

/// `@unchecked Sendable`: all state is touched on the main thread only, and the
/// tap callback must stay free of the Swift concurrency runtime.
public final class HoldKeyMonitor: HotkeyMonitoring, @unchecked Sendable {
    /// Set on events Roger posts, so neither monitor takes them for user input.
    static let syntheticMarker: Int64 = 0x524F_4745  // "ROGE"
    private static let replayReturnTimeoutSeconds: TimeInterval = 0.25

    private var machine: HoldKeyStateMachine

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    /// Retains the monitor for as long as the tap carries it as `userInfo`.
    private var tapContext: Unmanaged<HoldKeyMonitor>?
    private var continuation: AsyncStream<HotkeyEvent>.Continuation?
    private var holdTimer: DispatchSourceTimer?
    private var replayResetTimer: DispatchSourceTimer?

    public init(binding: HotkeyBinding = .escHold) {
        self.machine = HoldKeyStateMachine(binding: binding)
    }

    /// The tap stays up: rebuilding it would trigger the TCC check again.
    public func rebind(to newBinding: HotkeyBinding) {
        apply(machine.rebind(to: newBinding))
    }

    public func setSuspended(_ suspended: Bool) {
        apply(machine.setSuspended(suspended))
    }

    public func start() throws -> AsyncStream<HotkeyEvent> {
        stop()

        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        // Nothing here may touch the concurrency runtime, and nothing may take
        // long: macOS revokes the tap if we are too slow.
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let monitor = Unmanaged<HoldKeyMonitor>.fromOpaque(refcon).takeUnretainedValue()
            return monitor.handle(type: type, event: event)
        }

        let context = Unmanaged.passRetained(self)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: callback,
            userInfo: context.toOpaque()
        ) else {
            context.release()
            throw RogerError.hotkeyTapUnavailable
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.tap = tap
        self.runLoopSource = source
        self.tapContext = context

        let (stream, continuation) = AsyncStream<HotkeyEvent>.makeStream(
            bufferingPolicy: .bufferingNewest(8)
        )
        self.continuation = continuation
        return stream
    }

    public func stop() {
        cancelHoldTimer()
        replayResetTimer?.cancel()
        replayResetTimer = nil
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        tap = nil
        runLoopSource = nil
        // Only after the tap is gone can no callback reach this pointer.
        tapContext?.release()
        tapContext = nil
        machine.reset()
        continuation?.finish()
        continuation = nil
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let input: HoldKeyStateMachine.Input
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            input = .tapDisabled
        case .keyDown:
            input = .keyDown(
                keyCode: keyCode(of: event),
                modifiers: HotkeyModifiers(event.flags),
                isAutorepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                isSynthetic: isSynthetic(event)
            )
        case .keyUp:
            input = .keyUp(keyCode: keyCode(of: event), isSynthetic: isSynthetic(event))
        default:
            return Unmanaged.passUnretained(event)
        }

        let decision = machine.handle(input)
        apply(decision.effects)
        return decision.passesThrough ? Unmanaged.passUnretained(event) : nil
    }

    private func apply(_ effects: [HoldKeyStateMachine.Effect]) {
        for effect in effects {
            switch effect {
            case .reEnableTap:
                if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            case .startHoldTimer:
                startHoldTimer()
            case .cancelHoldTimer:
                cancelHoldTimer()
            case .replayShortPress:
                replayShortPress()
            case .emit(let hotkeyEvent):
                continuation?.yield(hotkeyEvent)
            }
        }
    }

    private func keyCode(of event: CGEvent) -> UInt16 {
        UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
    }

    private func isSynthetic(_ event: CGEvent) -> Bool {
        event.getIntegerValueField(.eventSourceUserData) == Self.syntheticMarker
    }

    private func startHoldTimer() {
        cancelHoldTimer()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + machine.holdThreshold.timeInterval)
        timer.setEventHandler { [weak self] in
            guard let self, let effect = self.machine.holdThresholdElapsed() else { return }
            self.apply([effect])
        }
        timer.resume()
        holdTimer = timer
    }

    private func cancelHoldTimer() {
        holdTimer?.cancel()
        holdTimer = nil
    }

    /// Posted at `.cghidEventTap` so other taps (Raycast, Alfred) see it; our own
    /// tap sees it too, hence the marker.
    private func replayShortPress() {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return }
        source.userData = Self.syntheticMarker

        var posted = 0
        for isDown in [true, false] {
            guard let event = CGEvent(
                keyboardEventSource: source,
                virtualKey: machine.keyCode,
                keyDown: isDown
            ) else { continue }
            event.setIntegerValueField(.eventSourceUserData, value: Self.syntheticMarker)
            machine.expectReplay()
            posted += 1
            event.post(tap: .cghidEventTap)
        }
        if posted > 0 { scheduleReplayReset() }
    }

    private func scheduleReplayReset() {
        replayResetTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + Self.replayReturnTimeoutSeconds)
        timer.setEventHandler { [weak self] in
            self?.machine.replayResetElapsed()
        }
        timer.resume()
        replayResetTimer = timer
    }
}

extension HotkeyModifiers {
    init(_ flags: CGEventFlags) {
        var modifiers: HotkeyModifiers = []
        if flags.contains(.maskControl) { modifiers.insert(.control) }
        if flags.contains(.maskAlternate) { modifiers.insert(.option) }
        if flags.contains(.maskShift) { modifiers.insert(.shift) }
        if flags.contains(.maskCommand) { modifiers.insert(.command) }
        self = modifiers
    }
}
