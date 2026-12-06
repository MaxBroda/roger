import AppKit
import SwiftUI

@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    private let app: RogerApp
    private let navigation = MainWindowNavigation()
    private var window: NSWindow?
    private var keyboardMonitor: KeyboardNavigationMonitor?

    var onVisibilityWillChange: ((Bool) -> Void)?

    init(app: RogerApp) {
        self.app = app
    }

    var isVisible: Bool { window?.isVisible == true }
    var isKey: Bool { window?.isKeyWindow == true }

    func switchTab(_ tab: MainWindowTab) {
        guard isKey else { return }
        navigation.tab = tab
        // The new tab's areas register on appear, after this run loop pass.
        Task { @MainActor [navigation] in navigation.focusFirstArea() }
    }

    func present(_ tab: MainWindowTab) {
        navigation.tab = tab
        onVisibilityWillChange?(true)

        if let window {
            activate(window)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 940, height: 660),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Roger"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 780, height: 540)
        // Otherwise light system controls (scrollers, menus) flash inside the dark window.
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(Design.Palette.background)
        window.contentView = NSHostingView(
            rootView: MainWindowView(app: app, navigation: navigation).environment(navigation)
        )
        window.delegate = self
        window.setFrameAutosaveName("RogerMainWindow")
        if window.frame.origin == .zero { window.center() }

        keyboardMonitor = KeyboardNavigationMonitor(window: window, navigation: navigation) { [app] in
            app.isRecorderArmed
        }
        self.window = window
        activate(window)
    }

    private func activate(_ window: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Deferred: AppKit still walks the view tree during this call. `autoreleasepool` frees
    /// the SwiftUI tree now instead of at the next AppKit event.
    func windowWillClose(_ notification: Notification) {
        onVisibilityWillChange?(false)
        navigation.query = ""
        navigation.resetFocus()
        keyboardMonitor?.stop()
        keyboardMonitor = nil
        let closing = window
        closing?.delegate = nil
        window = nil
        Task { @MainActor in
            autoreleasepool { closing?.contentView = nil }
        }
    }
}
