# Proposal

Change issue: [MaxBroda/roger#55](https://github.com/MaxBroda/roger/issues/55)

## Why

Roger only records while a key is held. A longer dictation ties one hand to Esc, and every recording is cut off by the 300 s recording watchdog. A toggle shortcut lets the user start a recording, let go of the keyboard and end it later.

## What Changes

- New **toggle shortcut**, default **Control+Esc**. The first press starts a standard recording, the second press ends it. The text is then transcribed, formatted and injected exactly as after releasing the push-to-talk key, and lands in history the same way.
- Command+Esc is a system shortcut and Option+Esc triggers word completion, so the default is Control+Esc.
- **Esc cancels** a running toggle recording: no transcription, no injection, no history entry. That Esc press neither starts a push-to-talk recording nor reaches the frontmost app.
- A toggle recording has **no time limit**. The watchdog for transcribing and injecting stays.
- The **HUD** looks like a normal recording and shows an **× button** that cancels like Esc.
- The toggle shortcut is **rebindable in the settings tab** and needs **at least one modifier** (Control, Option, Command, Shift).
- Hotkey bindings learn **modifiers**. The push-to-talk and LLM cleanup keys keep binding without modifiers and from now on only match while no modifier is held. **BREAKING (behaviour):** Control+Esc, Shift+Esc and so on no longer start push-to-talk; a short press of them reaches the frontmost app untouched.
- `DictationSession` gets a cancel path that stops the microphone and discards the recording. Today every way out of a recording injects.

## Capabilities

### New Capabilities

- `toggle-recording`: starting, ending and cancelling a recording with the toggle shortcut, its HUD, its time limit, its binding rules, and how it coexists with the push-to-talk keys.

### Modified Capabilities

- `main-window`: the settings tab offers one more setting, the toggle shortcut. The requirement "Settings tab offers the existing settings" lists the panels and changes accordingly.

## Out of Scope

Tracked in [MaxBroda/roger#56](https://github.com/MaxBroda/roger/issues/56), a sub-issue of the out-of-scope epic #51.

- **Toggle for the LLM cleanup hotkey.** Reason: the change stays limited to one mode, so the new hotkey path and the cancel path can be checked on their own first.
- **Cancel and no time limit for recordings started from the window button or ⌘R in the menu.** They keep today's behaviour: no Esc cancel, no × button, 300 s limit. Reason: the change covers recordings started by the toggle shortcut only; the button path is decided separately.

## Impact

- RogerCore: `HotkeyBinding` (modifier mask), `HoldKeyStateMachine` and `HoldKeyMonitor` (modifier matching), new toggle key state machine and monitor, `HotkeyMonitoring` port (cancel event, cancel arming), `DictationSession` (toggle trigger, cancel path, watchdog), new `ToggleHotkeyPreference`.
- Roger app: `RogerApp` (wiring, rebinding), `SettingsView` and `HotkeyRecorder` (modifier capture), `KeyNames` (modifier symbols), HUD (`HUDModel`, `DictationHUDView`, `HUDPanel`: × button, mouse events while cancellable).
- Tests: `HoldKeyStateMachineTests`, `DictationSessionModeTests`, new toggle state machine tests.
- Persisted preferences: one new key pair for the toggle shortcut; existing push-to-talk and LLM keys need no migration.
- Overlap with [#46](https://github.com/MaxBroda/roger/issues/46) (live transcript): it needs the same modifier mask and cancel path. This change builds both; #46 reuses them and the × button.
