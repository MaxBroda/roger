# Design

## Context

- `MainWindowNavigation` (owned by `MainWindowController`, outlives the SwiftUI tree) holds `tab` and `query`. Entry points call `present(_:)`.
- All controls are SwiftUI `Button`s with `.plain` or custom styles (`FieldButtonStyle`, `GhostButtonStyle`, `SegmentedSelector`, `FieldCheckbox`, the radio rows in `SettingsView`). With the macOS setting "Keyboard navigation" off (the default), AppKit's key view loop skips them, and none of them draws a focus ring.
- `FieldTextField` wraps a plain `TextField` with its own `@FocusState` and an amber border while focused. A focused text field's field editor consumes Tab itself and walks AppKit's key view loop.
- `HotkeyRecorder` installs a local `NSEvent` monitor while armed that swallows every `keyDown` and `flagsChanged`. `RogerApp.setRecorderArmed` counts armed recorders (`armedRecorders`) but does not expose the state.
- The Fenster menu (`MainMenu.windowMenu`) has "Roger" (⌘0) and the standard window items. No ⌘1 to ⌘3 exist anywhere in the app.
- Verlauf and Wörterbuch lists are `ScrollView` + `LazyVStack`; settings are one `ScrollView` with eight `RecessedPanel`s.

## Goals / Non-Goals

**Goals:**
- One focus model for all three tabs, independent of the system keyboard setting.
- Focus order and cursor movement as pure, tested logic; the views only declare their areas and options.

**Non-Goals:**
- No change to how a click on any control behaves.
- No persisted focus or keyboard mode: a closed window starts without highlight.
- No keyboard access to per-entry buttons in the lists (#59).

## Decisions

### Pure focus logic in RogerCore

New `Sources/RogerCore/Navigation/`:

- `FocusCycle<Area: Hashable>`: built from the ordered areas of a tab and the set of currently available ones. `next(after:)` and `previous(before:)` skip unavailable areas and wrap; with no current area they return the first or last available one; with no available area, `nil`.
- `OptionCursor<Option: Hashable>`: a value type over an ordered list of options with an enabled flag. `moved(_ step: Int)` skips disabled options and stops at the ends; `reconciled(with:)` keeps the current option if it is still present and enabled, otherwise takes the nearest enabled one by former position; starts on the first enabled option.

Both are plain generics without system access, so they need no port. They live in RogerCore because the project rule puts logic that is not pure layout there, and because skip, wrap and reconcile rules have enough edge cases to want unit tests (`Tests/RogerCoreTests/FocusCycleTests.swift`, `OptionCursorTests.swift`).

*Alternative:* the logic inline in the views. Rejected: untestable, and every area would repeat it.

### Focus state lives in `MainWindowNavigation`

`MainWindowNavigation` gains:

- `focus: FocusArea?` and `isUsingKeyboard: Bool`.
- `availableAreas: Set<FocusArea>`, reported by the area views.
- `cursor: OptionCursor<String>?` for the focused area; reset when `focus` changes.
- `moveFocus(forward:)`, `focusFirstArea()`, `endKeyboardNavigation()`.

New `Sources/Roger/Main/FocusArea.swift`:

```swift
enum FocusArea: Hashable {
    case search, controlHead, logList
    case entryKind, entryHeard, entryWritten, entryButtons, dictionaryList, dictionaryFile
    case settings(SettingsPanel)
}
enum SettingsPanel: CaseIterable { case pushToTalk, toggle, llmCleanup, language, microphone, mode, typingSpeed, files }
```

with `static func order(for tab: MainWindowTab) -> [FocusArea]`, the single place that defines the order in the spec. The tab order is static; whether an area counts is decided by `availableAreas` (empty list, no enabled option, "Gehört" only for Korrektur).

*Alternative:* view-local `@FocusState` only. Rejected: ⌘1 to ⌘3 come from the menu, outside the view tree, and must set focus; the same reason the tab moved into this model in #52.

### Key routing: one local monitor for all navigation keys

New `Sources/Roger/Main/KeyboardNavigationMonitor.swift`, a local `NSEvent` monitor owned by `MainWindowController`, installed with the window and removed in `windowWillClose`. It acts only on events of the main window, and only while `RogerApp.isRecorderArmed` is false and no ⌘, ⌃ or ⌥ is held:

- **Tab / Shift-Tab**: `navigation.moveFocus(forward:)`, event swallowed. Handling Tab here, before the field editor and the key view loop see it, makes the order independent of the system setting and lets Tab leave text fields.
- **Arrows, Return, Enter, Space**: passed on untouched while a text field is first responder (`firstResponder is NSText`), so text fields keep these keys. Otherwise `navigation.handle(_:)` moves the cursor, scrolls the list or runs the option's action; a held Return or Space does not repeat the action.
- **Mouse down**: `endKeyboardNavigation()`, event passes through.

`RogerApp` gets a read-only `isRecorderArmed` (`armedRecorders > 0`). The monitor checks it instead of relying on the order of local monitors.

*Decided during implementation:* the planned split (monitor for Tab, SwiftUI `.focusable()` + `.onKeyPress` for keys inside an area) depended on whether `.focusable()` views take programmatic focus with "Keyboard navigation" off, which only a manual spike could answer. Routing every navigation key through the monitor removes that dependency; SwiftUI focus is used only for text fields, which take focus regardless of the setting. The specs are unchanged.

*Alternative:* everything in SwiftUI (`.onKeyPress(.tab)` at the root). Rejected: a focused `TextField` hands Tab to its field editor before SwiftUI's key press handlers run.

### Area and option views

New `Sources/Roger/Main/KeyboardArea.swift` with three view modifiers that read `MainWindowNavigation` from the environment:

- `.keyboardArea(_ area:, options:)`: registers the area's `KeyboardOption`s (`id`, `isEnabled`, `action`) with the navigation model on appear and whenever ids or enabled flags change, unregisters on disappear, draws the area highlight. Option actions read state when they run, since they are not re-registered on every render.
- `.keyboardScrollArea(_ area:, isActive:)`: see the list section.
- `.keyboardOption(_ id:, in:)`: draws the cursor mark on the option the cursor stands on.
- `FieldTextField` gets an optional `area: FocusArea`, registers it as a text field area and syncs its existing `@FocusState` with `navigation.focus` in both directions. Its amber border stays as it is.

When a focused area re-registers with changed options, the model calls `cursor.reconciled(with:)`.

### Lists scroll by key

`TranscriptLogView` and `DictionaryPanelView` give their `ScrollView` the `.keyboardScrollArea` modifier. Up and down scroll by a fixed step using `ScrollPosition` and the offset from `onScrollGeometryChange`, clamped to the content. The area is available only when the list shows entries.

### Settings scroll the focused panel into view

`SettingsView` wraps its `ScrollView` in a `ScrollViewReader`, gives each panel `.id(SettingsPanel)` and scrolls with `anchor: nil` (minimal scroll) when `navigation.focus` becomes that panel. Each panel gets `.keyboardArea` with its options in reading order, e.g. Push-to-Talk: "Ändern", then the six threshold buttons; Dateien: "Zeigen", "Zeigen", "Löschen".

`HotkeyRecorder` gets a `keyboardID`. The panel's "Ändern" option sets `navigation.recorderArmRequest` to it, and the recorder with that id runs the same `arm()` as the button.

### ⌘1 to ⌘3 as menu entries

`MainWindowTab` gets `title` and `keyEquivalent` ("1", "2", "3"), the single source for the menu and the recorder. `MainMenu.windowMenu` adds the three entries below "Roger", action `AppDelegate.showTab(_:)` with the tab in `representedObject`. `AppDelegate` validates them via `validateMenuItem`: enabled only while `mainWindow.isKey`. `MainWindowController.switchTab(_:)` sets `tab`, `isUsingKeyboard = true` and `focusFirstArea()`; unlike `present(_:)` it never opens or activates a window.

### Recorder lets ⌘1 to ⌘3 through

In `HotkeyRecorder`'s monitor, a `keyDown` with exactly ⌘ and `charactersIgnoringModifiers` equal to a tab's `keyEquivalent` disarms the recorder and returns the event, so the menu handles it. Matching the character, not the key code, keeps it in line with how the menu matches its key equivalents on other keyboard layouts. Consequence: ⌘1 to ⌘3 can no longer be recorded as a toggle shortcut. As a global shortcut they would also take ⌘1 to ⌘3 away from every other app.

### Highlight

New `Design.Focus` tokens next to the existing palette: area outline 1.5 pt amber at `Design.Radius` of the panel; cursor mark a hairline amber outline around the option's label. Both render only when `navigation.isUsingKeyboard` is true.

### Files

| File | Change |
|---|---|
| `Sources/RogerCore/Navigation/FocusCycle.swift` | new |
| `Sources/RogerCore/Navigation/OptionCursor.swift` | new |
| `Tests/RogerCoreTests/FocusCycleTests.swift`, `OptionCursorTests.swift` | new |
| `Sources/Roger/Main/FocusArea.swift` | new: `FocusArea`, `SettingsPanel`, order per tab |
| `Sources/Roger/Main/KeyboardArea.swift` | new: area, scroll area and cursor mark modifiers |
| `Sources/Roger/Main/KeyboardNavigationMonitor.swift` | new: monitor for navigation keys and mouse |
| `Sources/Roger/Main/MainWindowNavigation.swift` | focus, keyboard mode, available areas, cursor; `MainWindowTab.title`, `keyEquivalent` |
| `Sources/Roger/Main/MainWindowController.swift` | owns the monitor; `switchTab(_:)`; `isKey` |
| `Sources/Roger/Main/MainWindowView.swift` | search field as area |
| `Sources/Roger/Main/ControlHeadView.swift` | control row as area |
| `Sources/Roger/Main/TranscriptLogView.swift`, `DictionaryPanelView.swift` | areas, list scrolling |
| `Sources/Roger/Settings/SettingsView.swift` | panels as areas, scroll into view |
| `Sources/Roger/Settings/HotkeyRecorder.swift` | ⌘1 to ⌘3 pass through |
| `Sources/Roger/Design/Components/FieldTextField.swift` | optional focus area |
| `Sources/Roger/Design/Design.swift`, `docs/design-tokens.md` | `Design.Focus` |
| `Sources/Roger/MainMenu.swift`, `AppDelegate.swift` | tab entries, `showTab`, validation |
| `Sources/Roger/RogerApp.swift` | `isRecorderArmed` |
| `README.md` | keyboard shortcuts |

### Persisted settings

None added or changed.

## Risks / Trade-offs

- [Enter on "Löschen" or "Auf Beispiel zurücksetzen" destroys data without confirmation] → same as a click today; the spec states it. The cursor never rests there on its own, since areas start on their first option and "Löschen" is last.
- [Selecting a microphone by keyboard restarts audio] → arrows only move the cursor; only Enter or Space selects.
- [The local monitor sees every event of the app] → it returns early for other windows and for every key except Tab; the cost is a type and window check per event.
- [Arrow key bound as push-to-talk delays arrow presses by the hold threshold] → existing replay behaviour of the global monitor; the spec records it, no change.
- [Area highlight could look noisy after opening the window] → shown only in keyboard mode, which a mouse click ends.
