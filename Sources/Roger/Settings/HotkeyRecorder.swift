import AppKit
import RogerCore
import SwiftUI

/// Swallows every key while armed, or the Esc being bound would close the window.
struct HotkeyRecorder: View {
    let label: String
    /// The other hotkey's key code; both monitors would race over the same key press.
    var excludedKeyCode: UInt16?
    /// For the toggle shortcut: a chord with at least one modifier, any
    /// non-modifier key. Without it: a bare key, no typing keys.
    var requiresModifier = false
    var onArmedChange: ((Bool) -> Void)?
    var armingOptionID: String?
    let onCapture: (UInt16, HotkeyModifiers) -> Void

    @State private var isArmed = false
    @State private var monitor: Any?
    @State private var rejected: String?
    @Environment(MainWindowNavigation.self) private var navigation: MainWindowNavigation?

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Space.sm) {
            HStack(spacing: Design.Space.md) {
                Text(isArmed ? "Taste drücken …" : label)
                    .textStyle(Design.Typography.status)
                    .foregroundStyle(isArmed ? Design.Palette.accentAmber : Design.Palette.textPrimary)
                    .frame(minWidth: 150, alignment: .leading)
                    .padding(.horizontal, Design.Space.md)
                    .padding(.vertical, Design.Space.sm)
                    .background(Design.Palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: Design.Radius.md, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Design.Radius.md, style: .continuous)
                            .strokeBorder(
                                isArmed ? Design.Palette.accentAmber : Design.Palette.surfaceBorder,
                                lineWidth: Design.Border.hairline
                            )
                    }

                Button(isArmed ? "Abbrechen" : "Ändern") {
                    isArmed ? disarm() : arm()
                }
                .fieldButton(.secondary, compact: true)
            }

            if let rejected {
                HStack(alignment: .top, spacing: Design.Space.sm) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: Design.Icon.hint))
                    Text(rejected)
                        .textStyle(Design.Typography.timestamp)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Design.Palette.accentAmber)
            }
        }
        .onDisappear(perform: disarm)
        .onChange(of: navigation?.recorderArmRequest) { _, request in
            guard let armingOptionID, request == armingOptionID else { return }
            navigation?.recorderArmRequest = nil
            if !isArmed { arm() }
        }
    }

    private func arm() {
        rejected = nil
        isArmed = true
        onArmedChange?(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            // ⌘1 to ⌘3 disarm and go on to the menu instead of becoming a global shortcut.
            if Self.isTabShortcut(event) {
                MainActor.assumeIsolated { disarm() }
                return event
            }
            // The Enter that armed the recorder repeats while held; a binding
            // only ever comes from a fresh press.
            if event.type == .keyDown, event.isARepeat { return nil }
            MainActor.assumeIsolated { capture(event) }
            return nil
        }
    }

    private nonisolated static func isTabShortcut(_ event: NSEvent) -> Bool {
        event.type == .keyDown
            && event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command
            && MainWindowTab.forKeyEquivalent(event.charactersIgnoringModifiers) != nil
    }

    private func disarm() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard isArmed else { return }
        isArmed = false
        onArmedChange?(false)
    }

    private func capture(_ event: NSEvent) {
        if requiresModifier {
            captureShortcut(event)
            return
        }
        let code = event.keyCode
        if let reason = HotkeyBinding.unusableReason(keyCode: code) {
            rejected = rejectionMessage(for: reason, code: code)
            disarm()
            return
        }
        if let excludedKeyCode, code == excludedKeyCode {
            rejected = """
                \(KeyNames.name(of: code)) ist schon die andere Taste. Beide auf \
                dieselbe Taste zu legen lässt die beiden Diktat-Modi um denselben \
                Tastendruck konkurrieren.
                """
            disarm()
            return
        }
        rejected = nil
        disarm()
        onCapture(code, [])
    }

    /// Modifiers on their own only arm the chord; the key that follows decides.
    private func captureShortcut(_ event: NSEvent) {
        guard event.type == .keyDown else { return }
        do {
            let shortcut = try ToggleShortcut(
                keyCode: event.keyCode,
                modifiers: HotkeyModifiers(event.modifierFlags)
            )
            rejected = nil
            disarm()
            onCapture(shortcut.keyCode, shortcut.modifiers)
        } catch {
            rejected = """
                \(KeyNames.name(of: event.keyCode)) allein lässt sich nicht belegen. \
                Der Kurzbefehl braucht mindestens eine der Tasten ⌃, ⌥, ⇧ oder ⌘, \
                sonst wäre die Taste in allen Apps weg.
                """
            disarm()
        }
    }

    private func rejectionMessage(for reason: HotkeyBinding.UnusableReason, code: UInt16) -> String {
        switch reason {
        case .typingKey:
            """
            \(KeyNames.name(of: code)) lässt sich nicht belegen. Roger hält die \
            Taste bis zum Ablauf der Haltezeit zurück — bei einer Schreibtaste \
            wäre danach das Tippen kaputt.
            """
        case .modifierOnly:
            """
            \(KeyNames.name(of: code)) lässt sich nicht belegen. Für sich allein \
            löst sie keinen Tastendruck aus und würde nie ein Diktat starten.
            """
        }
    }
}

private extension HotkeyModifiers {
    init(_ flags: NSEvent.ModifierFlags) {
        var modifiers: HotkeyModifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        self = modifiers
    }
}
