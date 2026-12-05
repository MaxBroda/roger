# Design

## Context

- `MainWindowView` keeps the selected section (`log`, `dictionary`) and the query as view `@State`. The order is title bar → `ControlHeadView` → selector row (`SegmentedSelector` + `FieldTextField`) → content.
- `MainWindowController.windowWillClose` drops the window and its hosting view on every close, so view `@State` never survives a close. Whoever opens the window cannot set state inside the view.
- `SettingsView` pins itself to 560×640, brings its own `ScrollView` and background, and is hosted by `SettingsWindowController` (fixed 560×740 window).
- `AppDelegate` wires both controllers. `hasVisibleWindow` counts main, settings and onboarding windows for the menu bar only activation policy.
- Entry points today: `MainMenu` (⌘, → `showSettings`, ⌘0 → `showMainWindow`), `StatusItemController` (`onOpenSettings`, `onOpenMainWindow`), `applicationShouldHandleReopen`, launch, `onboarding.onCompleted`.

## Goals / Non-Goals

**Goals:**
- One window, with the tab chosen by whoever opens it.
- Settings content moves without changing its code paths.

**Non-Goals:**
- No RogerCore change. Tab routing is pure UI, so it stays in the app target and gets no RogerCore tests.
- No persisted tab: the window always opens on the tab its entry point names.

## Decisions

### Tab state lives in a small observable model owned by the controller

New `Sources/Roger/Main/MainWindowNavigation.swift`:

```swift
enum MainWindowTab: Hashable { case log, dictionary, settings }

@MainActor @Observable
final class MainWindowNavigation {
    var tab: MainWindowTab = .log
    var query = ""
}
```

`MainWindowController` owns one instance and passes it to `MainWindowView`. `present(_ tab: MainWindowTab)` sets `navigation.tab` first, then builds or fronts the window. Because the model outlives the hosting view, setting the tab works for both a closed and an open window.

On `windowWillClose` the controller resets `query` to `""`, which keeps today's behaviour (query gone after close). `tab` needs no reset because every `present` sets it.

*Alternatives:* a `@Binding` from the controller (a controller cannot hold SwiftUI state), or rebuilding the hosting view with an initial tab (does not cover an already open window). A closure or notification per entry point would spread the routing over several places.

### Entry points pass their tab explicitly

`present` takes no default argument, so each call site has to name its tab:

| Entry point | Call |
|---|---|
| ⌘, (`AppDelegate.showSettings`), `statusItem.onOpenSettings` | `present(.settings)` |
| ⌘0 (`showMainWindow`), `statusItem.onOpenMainWindow`, reopen, launch, `onboarding.onCompleted` | `present(.log)` |

"Roger öffnen" and ⌘0 switch an open window to Verlauf too. That follows from "always open on Verlauf". Recorded as an assumption; it is easy to change at this one table.

### Layout order: title bar → tab row → control head → content

The tab row moves directly below the title bar, above the control head. That way hiding the control head on Einstellungen does not move the tabs (spec: *Tab row below the title bar*). The row is `SegmentedSelector` with three options, a `Spacer`, then the search field at a fixed width (260 pt, like today's selector) on Verlauf/Wörterbuch. On Einstellungen the field is not rendered. The row gets a fixed minimum height equal to the field's height, so it does not shrink.

`ControlHeadView` is rendered only on Verlauf and Wörterbuch. Removing it from the tree on Einstellungen also stops the level meter's ~50 Hz redraws while settings are shown.

### SettingsView fits into the tab

`SettingsView` keeps its panels and its `ScrollView`. It drops `.frame(width: 560, height: 640)` and its own background. Instead the inner `VStack` gets `.frame(maxWidth: 560)`, centred, and the `ScrollView` fills the tab. The main window's own padding replaces the old outer padding, so the panels line up with the other tabs. The doc comment changes from "Settings window" wording to the tab.

### Settings window removed

`Sources/Roger/Settings/SettingsWindowController.swift` is deleted. `AppDelegate` loses the `settings` property, its wiring, and its term in `hasVisibleWindow`. The `Settings/` folder stays for `SettingsView`, `HotkeyRecorder` and `KeyNames`.

### Files

| File | Change |
|---|---|
| `Sources/Roger/Main/MainWindowNavigation.swift` | new: `MainWindowTab`, `MainWindowNavigation` |
| `Sources/Roger/Main/MainWindowView.swift` | takes the navigation model; new layout order; three tabs; search and control head per tab |
| `Sources/Roger/Main/MainWindowController.swift` | owns the navigation model; `present(_:)`; resets query on close |
| `Sources/Roger/Settings/SettingsView.swift` | drops fixed frame and background; width cap |
| `Sources/Roger/Settings/SettingsWindowController.swift` | deleted |
| `Sources/Roger/AppDelegate.swift` | entry points per table above; settings controller removed |
| `README.md` | ⌘, opens the Einstellungen tab; layout tree `Settings/` description |
| `docs/design-tokens.md` | drop the 560×740 settings window example |
| `openspec/config.yaml` | context: surfaces list names the settings tab in the main window instead of a settings window |

### Persisted settings

None added or changed. The frame autosave `RogerMainWindow` stays. The old settings window stored no frame, so there is nothing to migrate or clean up.

## Risks / Trade-offs

- [The settings content is narrower than the window, so wide windows show empty space on both sides] → accepted; a centred column at 560 pt reads better than stretched panels.
- [The content jumps up on Einstellungen because the control head is gone] → the tab row stays fixed; only the content below it moves, which is what the user chose.
- [The hotkey recorder's local key monitor now runs in the window that also has the search field] → the recorder swallows every key while armed, as before, and `onDisappear` disarms it on a tab switch. Covered by a manual check.
- [Menu bar only mode loses the settings window as a second "visible window"] → `hasVisibleWindow` now depends on main and onboarding windows only; the manual check covers opening and closing settings in this mode.
- [⌘0 / "Roger öffnen" pulling an open window from Wörterbuch to Verlauf may feel abrupt] → follows the agreed rule; one table row to change if it bothers in use.
