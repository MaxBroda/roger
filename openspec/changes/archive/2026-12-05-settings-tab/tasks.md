# Tasks

## 1. Tab model and layout

- [x] 1.1 Add `Sources/Roger/Main/MainWindowNavigation.swift` with `MainWindowTab` (`log`, `dictionary`, `settings`) and the `@Observable` `MainWindowNavigation` (`tab`, `query`); verify `swift build` passes
- [x] 1.2 Make `MainWindowController` own one `MainWindowNavigation`, replace `present()` with `present(_ tab: MainWindowTab)` (no default), set the tab before building or fronting the window, and reset `query` in `windowWillClose`; verify `swift build` passes
- [x] 1.3 Rework `MainWindowView` to take the navigation model: order title bar → tab row → control head → content; three tabs; search field at fixed width on the right, shown only on Verlauf/Wörterbuch and faded out (keeping its space) on Einstellungen; `ControlHeadView` only on Verlauf/Wörterbuch; `SettingsView` as the Einstellungen content; verify `swift build` passes

## 2. Settings into the tab

- [x] 2.1 In `SettingsView`, drop `.frame(width: 560, height: 640)` and the own background, let the `ScrollView` and its panels fill the full width and height of the tab, update the doc comment; verify `swift build` passes
- [x] 2.2 Delete `SettingsWindowController.swift`; in `AppDelegate` remove the `settings` property, its wiring and its term in `hasVisibleWindow`; verify `swift build` passes and `grep -r SettingsWindowController Sources` finds nothing

## 3. Entry points

- [x] 3.1 Route `showSettings` (⌘,) and `statusItem.onOpenSettings` to `mainWindow.present(.settings)`; verify `swift build` passes
- [x] 3.2 Route `showMainWindow` (⌘0), `statusItem.onOpenMainWindow`, `applicationShouldHandleReopen`, launch and `onboarding.onCompleted` to `mainWindow.present(.log)`; verify `swift build` passes and every `present(` call site names a tab

## 4. Documentation

- [x] 4.1 Update `README.md`: ⌘, opens the Einstellungen tab of the main window, menu bar only paragraph mentions one window, layout tree describes `Settings/` as settings tab content and hotkey recorder; verify `grep -n -i "settings window" README.md` finds nothing
- [x] 4.2 Update `docs/design-tokens.md` (drop the 560 × 740 settings window example) and the context in `openspec/config.yaml` (surfaces: main window with history, dictionary and settings tabs; no settings window); verify `grep -rn -i "settings window\|Einstellungen\b.*560" docs openspec/config.yaml` finds no stale mention

## 5. Verification

- [x] 5.1 `swift build` passes without new warnings
- [x] 5.2 `swift test` passes (no RogerCore change, so no new tests; the existing suite must stay green)
- [x] 5.3 `openspec validate settings-tab --strict` passes
- [x] 5.4 Run `scripts/bundle.sh`; if it prints `[signiert: -]`, run `scripts/reset-permissions.sh`, then the user opens `~/Applications/Roger.app` and grants microphone and accessibility
- [x] 5.5 Manual check, derived from the state matrix:
  - Window closed: launch, ⌘0 and Dock open on Verlauf; ⌘, opens on Einstellungen; menu bar "Einstellungen …" opens on Einstellungen, "Roger öffnen" on Verlauf
  - Window open on Verlauf / Wörterbuch: search right in the tab row with the right placeholder, control head visible; query carries over between the two; ⌘, and menu bar "Einstellungen …" switch to Einstellungen
  - Window open on Einstellungen: no search field, no control head, tab row does not move or change height; ⌘, keeps the tab and fronts the window; "Roger öffnen" switches to Verlauf
  - Query set, switch to Einstellungen and back: query still applied; close and reopen: query empty
  - Close on Einstellungen, reopen via Dock: Verlauf
  - Window behind another app: menu bar entries bring Roger front on the named tab
  - Minimum window size on Einstellungen: everything reachable by scrolling, nothing cut off horizontally
  - Wide window on Einstellungen: panels span the full content width, aligned with the tab row
  - Every setting changes and persists as before (hotkey, hold threshold, LLM cleanup and its key, language, microphone, operation mode, typing speed, files, clear history)
  - Hotkey recorder armed, click another tab: recorder disarms, key unchanged
  - Menu bar only mode: settings from the menu bar show the Dock icon and take focus; closing the window hides it; switching the mode in the tab takes effect after closing
  - Onboarding incomplete (`Einrichtung …`): settings tab reachable and usable; finishing onboarding opens Verlauf
  - Dictation running while switching tabs or pressing ⌘,: dictation completes and injects, HUD unchanged
  - No separate settings window appears from any entry point

## Workflow follow-up

- After merge: archive the change with `openspec archive settings-tab`, which creates `openspec/specs/main-window/spec.md`.
- Close #52 by hand after merge (German PR body, no auto-close).
