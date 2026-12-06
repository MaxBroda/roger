import AppKit
import RogerCore
import SwiftUI
import os

/// Never takes focus: Roger pastes into the frontmost app with ⌘V.
@MainActor
final class HUDPanel {
    /// Fixed: `fittingSize` is measured before SwiftUI lays out the new state and clips the capsule.
    private enum Metrics {
        static let width: CGFloat = 520
        static let height: CGFloat = 120
        static let capsuleCenterAboveVisibleFrameBottom: CGFloat = 66
    }

    private static let collectionBehavior: NSWindow.CollectionBehavior = [
        .canJoinAllSpaces,
        .stationary,
        .fullScreenAuxiliary,
        .ignoresCycle,
    ]

    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.mbr.roger",
        category: "hud"
    )

    /// macOS assigns the panel's Space a moment after it is ordered in.
    private static let spaceSettleDelay: Duration = .seconds(1)

    private let model = HUDModel()
    var onCancel: (() -> Void)?
    private var panel: NSPanel?

    private var dismissTask: Task<Void, Never>?
    private var verifyTask: Task<Void, Never>?

    func render(_ state: DictationState, isCancellable: Bool) {
        let wasVisible = model.isVisible
        model.update(state, isCancellable: isCancellable)
        panel?.ignoresMouseEvents = !model.isCancellable
        if model.isVisible {
            expand(comingUp: !wasVisible)
        } else {
            collapse()
        }
    }

    func render(bands: [Float]) {
        model.update(bands: bands)
    }

    private func expand(comingUp: Bool) {
        dismissTask?.cancel()
        dismissTask = nil

        // A panel left on a Space the user switched away from still reports itself visible.
        if comingUp || panel?.isOnActiveSpace != true {
            if !comingUp {
                Self.log.error("HUD panel was off the active space while visible — rebuilding it.")
            }
            show()
        }
        // No `withAnimation`: it would override the bubble's own per-axis springs.
        model.setExpanded(true)
    }

    /// A new panel per bubble: macOS reads `collectionBehavior` only at creation, and a
    /// long-lived panel can stay bound to the wrong Space.
    private func show() {
        dismiss()
        let panel = makePanel()
        self.panel = panel
        panel.orderFrontRegardless()
        verify(panel)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: Metrics.width, height: Metrics.height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = FirstClickHostingView(
            rootView: DictationHUDView(model: model) { [weak self] in self?.onCancel?() }
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = !model.isCancellable
        // Hover on × needs mouse-moved events in a panel that never becomes key.
        panel.acceptsMouseMovedEvents = true
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar
        panel.collectionBehavior = Self.collectionBehavior
        panel.setFrameOrigin(origin())
        return panel
    }

    /// Logs a bubble that stays away; the user cannot see this failure, since recording goes on.
    private func verify(_ panel: NSPanel) {
        verifyTask?.cancel()
        verifyTask = Task { [weak self] in
            try? await Task.sleep(for: Self.spaceSettleDelay)
            guard let self, !Task.isCancelled, self.model.isVisible, self.panel === panel else { return }
            guard !panel.isOnActiveSpace || !panel.isVisible else { return }
            Self.log.error(
                """
                HUD panel invisible while dictating: \
                isVisible=\(panel.isVisible, privacy: .public) \
                isOnActiveSpace=\(panel.isOnActiveSpace, privacy: .public) \
                frame=\(NSStringFromRect(panel.frame), privacy: .public)
                """
            )
        }
    }

    private func collapse() {
        verifyTask?.cancel()
        verifyTask = nil
        // Before the guard: a stale `isExpanded` would start the next bubble without its motion.
        model.setExpanded(false)
        guard panel != nil else { return }

        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: Design.Bubble.collapseDuration)
            guard let self, !Task.isCancelled, !self.model.isVisible else { return }
            self.dismiss()
        }
    }

    private func dismiss() {
        // `close()` leaves the panel and its SwiftUI tree in the outer autorelease pool
        // until the next AppKit event, which may not come once dictation stops.
        autoreleasepool {
            panel?.contentView = nil
            panel?.close()
            panel = nil
        }
    }

    private func origin() -> NSPoint {
        // No fallback to the old frame: it may lie on a display that is gone.
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return .zero }
        let visible = screen.visibleFrame
        return NSPoint(
            x: visible.midX - Metrics.width / 2,
            y: visible.minY + Metrics.capsuleCenterAboveVisibleFrameBottom - Metrics.height / 2
        )
    }
}

private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
