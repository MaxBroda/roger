# Proposal

Change issue: [MaxBroda/roger#58](https://github.com/MaxBroda/roger/issues/58)

## Why

The main window can only be used with the mouse. Switching tabs, moving between the settings panels or picking a microphone always needs a click. The settings-tab change (#52) left keyboard navigation out on purpose and planned it as this separate change.

## What Changes

- **⌘1, ⌘2, ⌘3** switch to Verlauf, Wörterbuch and Einstellungen. They are entries in the Fenster menu and act only while the main window is key.
- **Tab and Shift-Tab** move focus through the areas of the active tab and wrap around at the ends. Text fields are areas of their own.
- Areas per tab:
  - Verlauf: search field, control head (Aufnahme, Stopp), list.
  - Wörterbuch: search field, control head, entry kind (Begriff, Korrektur), the entry's text fields, the form buttons, list, file actions.
  - Einstellungen: one area per settings panel.
- Inside an area, the **arrow keys** move an option cursor between its options. **Enter or Space** triggers the option under the cursor, the same as a click. Arrows alone change no setting.
- The focused area and the option under the cursor get a **visible amber highlight**. It shows while the keyboard is being used and disappears on a mouse click in the window.
- After ⌘1 to ⌘3, focus goes to the first area of the new tab. A focused settings panel outside the visible area scrolls into view.
- The **lists** on Verlauf and Wörterbuch are one area each: the arrow keys scroll them, no entry gets selected.
- An armed hotkey recorder keeps every key press, except ⌘1 to ⌘3: those disarm it and switch the tab, so they can no longer be recorded as a toggle shortcut.
- Works with the macOS setting "Keyboard navigation" turned off; Roger runs its own focus order.

## Capabilities

### New Capabilities

- `main-window-keyboard`: keyboard control of the main window: tab shortcuts, focus order of the areas per tab, option cursor, confirm keys, focus highlight and how they interact with text fields and the hotkey recorder.

### Modified Capabilities

None. The requirements of `main-window` stay as they are; the new capability builds on its tabs and on `MainWindowNavigation`.

## Out of Scope

Tracked in [MaxBroda/roger#59](https://github.com/MaxBroda/roger/issues/59), a sub-issue of the out-of-scope epic #51.

- **Selecting entries in Verlauf and Wörterbuch** with the arrow keys, plus Enter and Delete on a selected entry. This includes the per-entry buttons (re-insert, copy, delete, edit, enable). Reason: needs its own change, because first it has to be decided what Enter and Delete do per kind of entry.

## Impact

- New in RogerCore: `FocusCycle` and `OptionCursor` (pure focus logic) with tests.
- `Sources/Roger/Main/`: `MainWindowNavigation` (focus state, keyboard mode), `MainWindowView`, `MainWindowController` (key monitor), `ControlHeadView`, `TranscriptLogView`, `DictionaryPanelView`; new `KeyboardNavigationMonitor.swift` and `KeyboardArea.swift`.
- `Sources/Roger/Settings/SettingsView.swift` (areas, scroll into view), `HotkeyRecorder.swift` (lets ⌘1 to ⌘3 through).
- `Sources/Roger/MainMenu.swift`, `AppDelegate.swift`: tab entries in the Fenster menu.
- `Sources/Roger/Design/`: focus highlight.
- `README.md`: keyboard shortcuts.
- No change to persisted preferences, the HUD or the global hotkeys.
