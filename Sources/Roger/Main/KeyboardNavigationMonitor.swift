import AppKit

/// Catches the navigation keys before AppKit does. The controls are SwiftUI
/// buttons that the key view loop skips unless "Keyboard navigation" is on in
/// System Settings, and a focused text field would keep Tab to itself, so
/// Roger runs its own focus order from here.
@MainActor
final class KeyboardNavigationMonitor {
    private enum KeyCode {
        static let tab: UInt16 = 48
        static let space: UInt16 = 49
        static let returnKey: UInt16 = 36
        static let enter: UInt16 = 76
        static let left: UInt16 = 123
        static let right: UInt16 = 124
        static let down: UInt16 = 125
        static let up: UInt16 = 126
    }

    private let navigation: MainWindowNavigation
    private let isRecorderArmed: () -> Bool
    private weak var window: NSWindow?
    private var token: Any?

    init(window: NSWindow, navigation: MainWindowNavigation, isRecorderArmed: @escaping () -> Bool) {
        self.window = window
        self.navigation = navigation
        self.isRecorderArmed = isRecorderArmed
        token = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            // `NSEvent` is not Sendable, so only the verdict leaves the actor.
            let consumed = MainActor.assumeIsolated { self?.consumes(event) ?? false }
            return consumed ? nil : event
        }
    }

    func stop() {
        if let token { NSEvent.removeMonitor(token) }
        token = nil
    }

    private func consumes(_ event: NSEvent) -> Bool {
        guard let window, event.window === window else { return false }
        guard event.type == .keyDown else {
            navigation.endKeyboardNavigation()
            return false
        }
        // The armed recorder swallows every key itself; whichever local monitor
        // runs first, navigation must stay out of its way.
        guard !isRecorderArmed() else { return false }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.isDisjoint(with: [.command, .control, .option]) else { return false }

        if event.keyCode == KeyCode.tab {
            navigation.moveFocus(forward: !flags.contains(.shift))
            // Selectable log text can hold first responder without being an
            // area; it must not keep the keys of the area that now has focus.
            if !navigation.isTextFieldFocused, window.firstResponder is NSText {
                window.makeFirstResponder(nil)
            }
            return true
        }
        // Text fields and an unfocused window get their keys from AppKit:
        // `handle` declines both.
        guard !flags.contains(.shift) else { return false }

        let key: MainWindowNavigation.Key
        switch event.keyCode {
        case KeyCode.left, KeyCode.up: key = .previous
        case KeyCode.right, KeyCode.down: key = .next
        case KeyCode.returnKey, KeyCode.enter, KeyCode.space: key = .confirm
        default: return false
        }
        // A held Enter would otherwise start and stop a recording in turn.
        if key == .confirm, event.isARepeat { return true }
        return navigation.handle(key)
    }
}
