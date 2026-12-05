# Tasks

## 1. Modifiers and the hold key

- [ ] 1.1 Add `HotkeyModifiers` (control, option, command, shift) and `modifiers` on `HotkeyBinding` with default `[]`; verify `swift build` passes and existing callers compile unchanged
- [ ] 1.2 `HoldKeyStateMachine`: `keyDown` carries modifiers and matches only on equal modifiers; `keyUp` acts only after its own `keyDown`; add `setSuspended(_:)` that passes everything and interrupts a running hold. Extend `HoldKeyStateMachineTests`: modified Esc passes without timer, unmatched Esc `keyUp` passes without replay, Shift pressed mid-hold does not end it, suspended machine passes all inputs and emits `.pressEnded` when suspended mid-dictation; verify `swift test` passes
- [ ] 1.3 `HoldKeyMonitor`: map `CGEventFlags` to `HotkeyModifiers` (ignore Caps Lock, Fn, numeric pad) and implement `setSuspended`; verify `swift build` passes

## 2. Toggle shortcut domain and adapter

- [ ] 2.1 Add `ToggleShortcut` (throws on empty modifiers and on a bare modifier key, default Control+Esc) with `ToggleShortcutTests`; verify `swift test` passes
- [ ] 2.2 Add `ToggleKeyStateMachine` per the design table with `ToggleKeyStateMachineTests`: shortcut press emits `.pressBegan` once, autorepeat swallowed, `keyUp` swallowed also after Control is released first, plain Esc emits `.cancelRequested` only while armed and passes otherwise, held Esc while armed emits one cancel and swallows its repeats and release, modified Esc never cancels, suspended passes all, `tapDisabled` forgets swallowed keys; verify `swift test` passes
- [ ] 2.3 Port: `HotkeyEvent.cancelRequested`, `setSuspended(_:)` on `HotkeyMonitoring`, new `ToggleKeyMonitoring` with `setCancelArmed(_:)`; update test fakes; verify `swift build` and `swift test` pass
- [ ] 2.4 Add `ToggleKeyMonitor` (own tap, flags mapping, effects as in `HoldKeyMonitor`, `rebind`); verify `swift build` passes
- [ ] 2.5 Add `ToggleHotkeyPreference` (keys and defaults per design, invalid stored pair falls back to default) with a test against a throwaway `UserDefaults` suite; verify `swift test` passes

## 3. Session

- [ ] 3.1 `DictationSession`: `DictationTrigger`, optional `toggleHotkey` init parameter, three-way merge, toggle press starts or ends, hold release ends only `.hold` recordings, `startDictation()` uses `.button`. Extend `DictationSessionModeTests`: toggle start then toggle press injects once and calls `onCompleted`; push-to-talk press and release during a toggle recording neither starts a second recording nor ends it; toggle press during a held recording is ignored; verify `swift test` passes
- [ ] 3.2 Cancel path: `cancelDictation()` and `.cancelRequested` handling, effective only for toggle recordings. Tests: cancel during a toggle recording ends in `.idle` without inject and without `onCompleted`; the hold monitors are suspended at the moment the cancelling Esc arrives, so that press cannot start a push-to-talk recording (together with the held-Esc test in 2.2 this covers "Esc cancel starts no new recording"); cancel during a held or button recording does nothing; verify `swift test` passes
- [ ] 3.3 Limits as init parameter (`DictationLimits`), no recording deadline for `.toggle`. Tests with short limits: a toggle recording outlives the recording limit, a held recording still ends at it, the finishing limit still fails a hanging toggle dictation; verify `swift test` passes
- [ ] 3.4 `isCancellable`, `setCancelArmed` on the toggle monitor and `setSuspended` on the hold monitors on every state change. Test with fakes that record the calls: armed and suspended only during a toggle recording, released after end, cancel, failure and shutdown; verify `swift test` passes

## 4. App

- [ ] 4.1 `RogerApp`: create `ToggleKeyMonitor` from `ToggleHotkeyPreference`, pass it to the session, `toggleShortcut` property, `rebindToggleShortcut(_:)` that cancels a running toggle recording, `cancelDictation()`; verify `swift build` passes
- [ ] 4.2 `KeyNames`: shortcut display in ⌃⌥⇧⌘ order; `HotkeyRecorder`: `requiresModifier`, reports modifiers, rejection message for a key without modifier, `onArmedChange`; verify `swift build` passes and existing recorders behave as before in the manual check
- [ ] 4.3 `SettingsView`: panel "Aufnahme umschalten" after "Push-to-Talk" with recorder and explanation; suspend the toggle monitor while any recorder is armed; verify in the app that recording Control+Option+R works and survives a relaunch
- [ ] 4.4 HUD: `HUDModel.isCancellable`, × button in `DictationHUDView`, `HUDPanel` takes mouse events only while cancellable and accepts the first click without activating Roger; verify in the app that one click on × cancels and the frontmost app keeps focus
- [ ] 4.5 README: toggle shortcut, Esc cancel and the settings panel in the usage section; verify the text matches the spec

## 5. Verification

- [ ] 5.1 `swift build` and `swift test` pass
- [ ] 5.2 Run `scripts/bundle.sh`; for an ad-hoc signature also `scripts/reset-permissions.sh`, then the user grants permissions again
- [ ] 5.3 Manual check from the state matrix, riskiest first:
  - Control+Esc starts, Control+Esc ends and injects into TextEdit; entry in history
  - Toggle recording, press Esc briefly: nothing injected, no history entry, TextEdit receives no Esc, no new recording
  - Toggle recording, hold Esc for a second: cancelled, no push-to-talk recording starts
  - Click × in the HUD: cancelled, TextEdit keeps focus
  - Release Control before Esc when ending: injects once, no stray Esc in TextEdit
  - Plain Esc hold still does push-to-talk; Shift+Esc and Control+Esc held short reach the app (Shift+Esc in a browser field) and never start push-to-talk
  - Push-to-talk key and LLM key during a toggle recording do nothing; toggle shortcut during a held recording does nothing
  - Toggle recording over 5 minutes keeps running and injects in full
  - Recording started with ⌘R: no ×, Esc does not cancel
  - Settings: rebind to Control+Option+R, key without modifier rejected, rebinding during a toggle recording cancels it
  - Type normally for a minute: no noticeable delay, Esc works in apps when idle

## Workflow follow-up

- Archive the change after the PR is merged.
- Update #46 to reference the modifier mask, the cancel path and the × button from this change.
