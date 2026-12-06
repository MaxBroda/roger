# Tasks

## 1. Focus logic in RogerCore

- [x] 1.1 Add `Sources/RogerCore/Navigation/FocusCycle.swift` (next/previous over ordered areas, skips unavailable ones, wraps, first/last without a current area, `nil` without available areas) with `Tests/RogerCoreTests/FocusCycleTests.swift` covering each of these cases; verify `swift test --filter FocusCycleTests` passes
- [x] 1.2 Add `Sources/RogerCore/Navigation/OptionCursor.swift` (starts on the first enabled option, skips disabled ones, stops at both ends, `reconciled(with:)` keeps a still-enabled option and otherwise takes the nearest enabled one by former position, empty or all-disabled list gives no current option) with `Tests/RogerCoreTests/OptionCursorTests.swift`; verify `swift test --filter OptionCursorTests` passes

## 2. Focus model and key routing

- [x] 2.1 Decide the key routing without depending on whether `.focusable()` views take programmatic focus with "Keyboard navigation" off: all navigation keys go through the local monitor, SwiftUI focus only for text fields; record the decision in design.md; verify design.md names it
- [x] 2.2 Add `Sources/Roger/Main/FocusArea.swift` (`FocusArea`, `SettingsPanel`, `order(for:)`) and extend `MainWindowNavigation` with `focus`, `isUsingKeyboard`, `availableAreas`, `cursor`, `moveFocus(forward:)`, `focusFirstArea()`, `endKeyboardNavigation()`, built on `FocusCycle`; add `title` and `keyEquivalent` to `MainWindowTab`; verify `swift build` passes
- [x] 2.3 Add `RogerApp.isRecorderArmed` and `Sources/Roger/Main/KeyboardNavigationMonitor.swift` (Tab/Shift-Tab, and arrows/Return/Space outside text fields, in the main window when no recorder is armed; mouse down ends keyboard mode; other windows untouched); install it in `MainWindowController` with the window and remove it in `windowWillClose`; verify `swift build` passes
- [x] 2.4 Add `Sources/Roger/Main/KeyboardArea.swift` (`.keyboardArea`, `.keyboardScrollArea`, `.keyboardOption`), the `Design.Focus` tokens in `Design.swift` and `docs/design-tokens.md`, and the optional `area` on `FieldTextField`; highlight only while `isUsingKeyboard`; verify `swift build` passes

## 3. Tabs and menu

- [x] 3.1 Add Verlauf ⌘1, Wörterbuch ⌘2, Einstellungen ⌘3 to the Fenster menu below "Roger", `AppDelegate.showTab(_:)` with `validateMenuItem` (enabled only while the main window is key) and `MainWindowController.switchTab(_:)` (sets tab, keyboard mode, first area; never opens a window); verify `swift build` passes and `grep -n keyEquivalent Sources/Roger/MainMenu.swift` shows the three entries
- [x] 3.2 In `HotkeyRecorder`, let a `keyDown` with exactly ⌘ and a tab's `keyEquivalent` disarm the recorder and pass the event on; verify `swift build` passes

## 4. Areas per tab

- [x] 4.1 Verlauf: search field (`FieldTextField` with area), control head (`ControlHeadView`, options "Aufnahme" and "Stopp" with their enabled state), log list (scroll by key via `ScrollPosition`, available only with entries); verify `swift build` passes
- [x] 4.2 Wörterbuch: entry kind (unavailable while editing), "Gehört" (only for Korrektur), "Geschrieben", form buttons ("Hinzufügen"/"Speichern", "Abbrechen", available only when one is enabled), dictionary list, file actions; verify `swift build` passes
- [x] 4.3 Einstellungen: each of the eight panels as a `KeyboardArea` with its options in reading order, `.id(SettingsPanel)` and `ScrollViewReader` scroll with minimal anchor on focus; the recorders' "Ändern" as option; verify `swift build` passes
- [x] 4.4 Update `README.md` with ⌘1 to ⌘3, Tab/Shift-Tab, arrows, Enter/Space; verify `grep -n "⌘1" README.md` finds the entry

## 5. Verification

- [x] 5.1 `swift build` passes without new warnings
- [x] 5.2 `swift test` passes, including `FocusCycleTests` and `OptionCursorTests`
- [x] 5.3 `openspec validate keyboard-navigation --strict` passes
- [x] 5.4 Run `scripts/bundle.sh`; if it prints `[signiert: -]`, run `scripts/reset-permissions.sh`, then the user opens `~/Applications/Roger.app` and grants microphone and accessibility
- [x] 5.5 Manual check, derived from the state matrix:
  - Window closed or onboarding key: Fenster › Verlauf/Wörterbuch/Einstellungen disabled, ⌘1 does nothing
  - ⌘1 to ⌘3 switch tabs; ⌘3 highlights Push-to-Talk; ⌘1 puts the cursor in the search field; query survives ⌘3 → ⌘2
  - Tab and Shift-Tab walk all areas of each tab in spec order and wrap; with "Keyboard navigation" off and on, no blue focus ring
  - Wörterbuch: "Gehört" only with Korrektur; form buttons skipped without a valid entry; entry kind skipped while editing
  - Mikrofon panel: arrows move the cursor without switching the device, Enter selects; unplugging the device under the cursor moves the cursor, selects nothing
  - Space toggles "Nur in der Menüleiste"; Enter on "Ändern" arms the recorder; armed recorder keeps Tab and arrows; ⌘1 while the toggle recorder is armed disarms it, binds nothing, switches to Verlauf
  - Zeitersparnis at the lowest speed: cursor starts on "+"; "Löschen" with empty history is skipped
  - Search field: arrows, Space, Enter edit text as before; Tab leaves it; Enter in "Geschrieben" adds the entry
  - Lists: up/down scroll, no entry highlighted; empty list skipped
  - Minimum window size: tabbing to Dateien scrolls it into view
  - Mouse click ends the highlight; after a mouse-only open no highlight shows
  - Control head: Enter on "Aufnahme" starts, cursor moves to "Stopp", Enter ends and injects; tabbing and ⌘1 to ⌘3 during a dictation do not disturb it, HUD unchanged
  - Push-to-talk on the down arrow: a tap moves the cursor after the hold threshold, holding dictates

## Workflow follow-up

- Archive the change with `openspec archive keyboard-navigation` as the last commit inside the pull request; it creates `openspec/specs/main-window-keyboard/spec.md`.
- Close #58 by hand after merge (German PR body, no auto-close).
