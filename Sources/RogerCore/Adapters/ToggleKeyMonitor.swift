// `CGEvent` is not Sendable, even though the tap callback runs on one thread.
@preconcurrency import CoreGraphics
import Foundation

/// Watches the toggle shortcut and, while a toggle recording runs, the cancel
/// key. Its own tap next to the hold keys' taps: the rules differ (no hold time,
/// no replay), and while it is armed the hold monitors are suspended, so the
/// order in which macOS runs the taps does not matter.
///
/// `@unchecked Sendable` for the same reason as ``HoldKeyMonitor``: all state is
/// touched on the main thread, but the tap callback must not go through the
/// concurrency runtime.
public final class ToggleKeyMonitor: ToggleKeyMonitoring, @unchecked Sendable {
    private var machine: ToggleKeyStateMachine

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var tapContext: Unmanaged<ToggleKeyMonitor>?
    private var continuation: AsyncStream<HotkeyEvent>.Continuation?

    public init(shortcut: ToggleShortcut = .controlEsc) {
        self.machine = ToggleKeyStateMachine(shortcut: shortcut)
    }

    public func rebind(to shortcut: ToggleShortcut) {
        machine.rebind(to: shortcut)
    }

    public func setCancelArmed(_ armed: Bool) {
        machine.setCancelArmed(armed)
    }

    public func setSuspended(_ suspended: Bool) {
        machine.setSuspended(suspended)
    }

    public func start() throws -> AsyncStream<HotkeyEvent> {
        stop()

        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let monitor = Unmanaged<ToggleKeyMonitor>.fromOpaque(refcon).takeUnretainedValue()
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
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        tap = nil
        runLoopSource = nil
        tapContext?.release()
        tapContext = nil
        machine.reset()
        continuation?.finish()
        continuation = nil
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let input: ToggleKeyStateMachine.Input
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            input = .tapDisabled
        case .keyDown:
            input = .keyDown(
                keyCode: keyCode,
                modifiers: HotkeyModifiers(event.flags),
                isAutorepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                isSynthetic: event.getIntegerValueField(.eventSourceUserData) == HoldKeyMonitor.syntheticMarker
            )
        case .keyUp:
            input = .keyUp(keyCode: keyCode)
        default:
            return Unmanaged.passUnretained(event)
        }

        let decision = machine.handle(input)
        for effect in decision.effects {
            switch effect {
            case .reEnableTap:
                if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            case .emit(let hotkeyEvent):
                continuation?.yield(hotkeyEvent)
            }
        }
        return decision.passesThrough ? Unmanaged.passUnretained(event) : nil
    }
}
