# Proposal

Change issue: [MaxBroda/roger#52](https://github.com/MaxBroda/roger/issues/52)

## Why

Settings live in a separate fixed-size window, while history and dictionary sit in the main window. Opening settings from the main window puts a second floating window on top of it, and both windows feed the activation policy logic for menu bar only mode. One window with three tabs keeps everything in one place and leaves one window to manage.

## What Changes

- The main window gets a tab row directly below its title bar: **Verlauf**, **Wörterbuch**, **Einstellungen**. It replaces the current two-way selector.
- The search field moves to the right end of the tab row. It shows on Verlauf and Wörterbuch and is hidden on Einstellungen. The query stays shared between those two tabs, as today.
- The control head (level meter and readouts) shows on Verlauf and Wörterbuch and is hidden on Einstellungen.
- The Einstellungen tab shows the existing settings unchanged: same panels, same order, same behaviour. The content scrolls inside the tab.
- **BREAKING (UI):** the separate settings window is removed.
- ⌘, in the app menu and "Einstellungen …" in the menu bar item open the main window on the Einstellungen tab, from any window state.
- "Roger öffnen", Fenster › Roger (⌘0), a click on the Dock icon, the window shown at launch and the window shown after onboarding always open on Verlauf.
- README and the project context in `openspec/config.yaml` stop describing a separate settings window.

## Capabilities

### New Capabilities

- `main-window`: layout and navigation of the main window: the tabs, what each tab shows, and which entry point opens which tab.

### Modified Capabilities

None. There are no existing specs yet.

## Out of Scope

Tracked in [MaxBroda/roger#53](https://github.com/MaxBroda/roger/issues/53), a sub-issue of the out-of-scope epic #51.

- **Keyboard navigation for the tabs** (tab switching by shortcut such as ⌘1 to ⌘3, focus order, reaching the search field without the mouse). Reason: planned as a separate, later change; this one stays limited to layout and entry points.
- **Reworking the settings content** (new settings, regrouping or renaming panels). Reason: the settings move without changing, so a regression points clearly at the move.
- **Searching inside settings.** Reason: the list is short, and the search field is hidden on that tab by design.

## Impact

- `Sources/Roger/Main/MainWindowView.swift`, `MainWindowController.swift`: tab row, tab state, entry point per tab.
- `Sources/Roger/Settings/SettingsView.swift`: drops its fixed window frame and background, fits into the tab.
- `Sources/Roger/Settings/SettingsWindowController.swift`: removed.
- `Sources/Roger/AppDelegate.swift`: settings entry points route to the main window; the settings window drops out of the visible-window check.
- `README.md`, `openspec/config.yaml` (context).
- No change to RogerCore, persisted preferences, the HUD or the global hotkey.
