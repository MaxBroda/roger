import Observation
import RogerCore

enum MainWindowTab: Hashable, CaseIterable {
    case log, dictionary, settings

    var title: String {
        switch self {
        case .log: "Verlauf"
        case .dictionary: "Wörterbuch"
        case .settings: "Einstellungen"
        }
    }

    /// Shared by the Fenster menu and the hotkey recorder, which has to let
    /// exactly these chords through.
    var keyEquivalent: String {
        switch self {
        case .log: "1"
        case .dictionary: "2"
        case .settings: "3"
        }
    }

    static func forKeyEquivalent(_ characters: String?) -> MainWindowTab? {
        allCases.first { $0.keyEquivalent == characters }
    }
}

/// What an area offers to the keyboard: options to move through and trigger,
/// a text field that keeps its own keys, or a list that scrolls.
enum KeyboardAreaContent {
    case options([KeyboardOption])
    case textField
    case scroll(@MainActor (_ lines: Int) -> Void)

    var isAvailable: Bool {
        switch self {
        case .options(let options): options.contains(where: \.isEnabled)
        case .textField, .scroll: true
        }
    }
}

struct KeyboardOption {
    let id: String
    var isEnabled = true
    let action: @MainActor () -> Void
}

/// Lives in ``MainWindowController``, not in the view: the window and its
/// SwiftUI tree are dropped on every close, and the entry points have to pick
/// the tab before the view exists.
@MainActor
@Observable
final class MainWindowNavigation {
    var tab: MainWindowTab = .log
    var query = ""

    private(set) var focus: FocusArea?
    private(set) var cursor: OptionCursor<String>?
    private(set) var isUsingKeyboard = false
    /// Set by the "Ändern" option, picked up by the matching recorder.
    var recorderArmRequest: String?

    /// Written while views update, so it must not invalidate them.
    @ObservationIgnored private var areas: [FocusArea: KeyboardAreaContent] = [:]

    func register(_ area: FocusArea, _ content: KeyboardAreaContent) {
        areas[area] = content
        guard area == focus, case .options(let options) = content else { return }
        let reconciled = (cursor ?? OptionCursor(entries(options))).reconciled(with: entries(options))
        if reconciled != cursor { cursor = reconciled }
    }

    func unregister(_ area: FocusArea) {
        areas[area] = nil
    }

    func moveFocus(forward: Bool) {
        let cycle = FocusCycle(order: FocusArea.order(for: tab), available: availableAreas)
        setFocus(forward ? cycle.next(after: focus) : cycle.previous(before: focus))
        isUsingKeyboard = true
    }

    func focusFirstArea() {
        setFocus(FocusCycle(order: FocusArea.order(for: tab), available: availableAreas).first)
        isUsingKeyboard = true
    }

    /// A click hands control back to the mouse. A focused text field keeps
    /// its focus, the click may well have been inside it.
    func endKeyboardNavigation() {
        isUsingKeyboard = false
        if let focus, case .textField = areas[focus] { return }
        setFocus(nil)
    }

    /// The window closes and its views go away; nothing carries over.
    func resetFocus() {
        isUsingKeyboard = false
        setFocus(nil)
    }

    /// Called by text fields when the user clicks into or out of them.
    func textField(_ area: FocusArea, didFocus isFocused: Bool) {
        if isFocused {
            if focus != area { setFocus(area) }
        } else if focus == area {
            setFocus(nil)
        }
    }

    enum Key { case previous, next, confirm }

    /// Returns whether the key was used, so the caller can pass it on if not.
    func handle(_ key: Key) -> Bool {
        guard let focus, let content = areas[focus] else { return false }
        switch content {
        case .textField:
            return false
        case .scroll(let scroll):
            guard key != .confirm else { return true }
            scroll(key == .next ? 1 : -1)
            isUsingKeyboard = true
            return true
        case .options(let options):
            guard let current = cursor else { return false }
            switch key {
            case .previous, .next:
                cursor = current.moved(key == .next ? 1 : -1)
                isUsingKeyboard = true
            case .confirm:
                options.first { $0.id == current.current && $0.isEnabled }?.action()
            }
            return true
        }
    }

    func isCursor(on option: String, in area: FocusArea) -> Bool {
        isUsingKeyboard && focus == area && cursor?.current == option
    }

    var isTextFieldFocused: Bool {
        guard let focus, case .textField = areas[focus] else { return false }
        return true
    }

    func isHighlighted(_ area: FocusArea) -> Bool {
        isUsingKeyboard && focus == area
    }

    private var availableAreas: Set<FocusArea> {
        Set(areas.filter { $0.value.isAvailable }.keys)
    }

    private func setFocus(_ area: FocusArea?) {
        focus = area
        if let area, case .options(let options) = areas[area] {
            cursor = OptionCursor(entries(options))
        } else {
            cursor = nil
        }
    }

    private func entries(_ options: [KeyboardOption]) -> [OptionCursor<String>.Entry] {
        options.map { .init($0.id, isEnabled: $0.isEnabled) }
    }
}
