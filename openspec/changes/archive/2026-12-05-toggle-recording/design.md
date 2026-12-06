# Design

## Context

- `HoldKeyMonitor` owns one event tap (`keyDown`/`keyUp` only) and translates events into `HoldKeyStateMachine` inputs. The machine matches `keyCode` only, so Control+Esc starts push-to-talk today. Its `keyUp` branch acts on any matching key code, even when its own `keyDown` was not taken.
- Every monitor has its own tap; the LLM cleanup key already runs a second `HoldKeyMonitor`. Both taps use `headInsertEventTap`.
- `DictationSession` merges the hotkey streams, tagged with `DictationMode`, and guards with `state.acceptsNewDictation` and `activeMode`. A release of a key with the same mode as the running dictation ends it, whatever started it.
- Every way out of `recording` goes through `end()`, which closes the microphone and lets the task transcribe and inject. There is no discard path. `timedOut` already shows the pattern for dropping a dictation: cancel the task, close the microphone, bump `generation`.
- The watchdog caps `recording` at 300 s via the static `Limit` enum.
- `HUDPanel` sets `ignoresMouseEvents = true` and is a `nonactivatingPanel`. `HUDModel` only knows `DictationState`.
- `HotkeyRecorder` is a local `NSEvent` monitor. A global tap that swallows a key press sees it first, so the recorder never gets it.

## Goals / Non-Goals

**Goals:**
- The toggle key logic and the modifier rules are testable without a tap, like `HoldKeyStateMachine`.
- The Esc cancel works no matter which key push-to-talk is bound to and no matter in which order macOS runs the taps.

**Non-Goals:**
- No change to `DictationMode` or history: a toggle recording is a `.standard` dictation.
- No single shared event tap for all keys. That would be a larger refactor of `HoldKeyMonitor`.

## Decisions

### Modifiers as a value type in the domain

New `HotkeyModifiers: OptionSet` (`control`, `option`, `command`, `shift`) in `Domain/`. Caps Lock, Fn and the numeric pad flag are ignored: arrow and function keys report Fn on their own, and Caps Lock is a state, not a chord. `HoldKeyMonitor` and the new toggle monitor map `CGEventFlags` into it; the domain never sees CoreGraphics.

`HotkeyBinding` gets `modifiers: HotkeyModifiers` with default `[]`, and `HoldKeyStateMachine` matches a `keyDown` only when the held modifiers equal the binding's exactly. Push-to-talk and LLM cleanup bindings stay at `[]`. #46 can then bind Shift+Esc without touching the matcher again.

*Alternative:* hard-code "no modifiers" in the hold machine without a field. Rejected because #55 names the mask as the shared base for #46, and the field costs one property with a default.

### Hold machine: own key-up only, and a suspended mode

Two changes in `HoldKeyStateMachine`:

1. `keyUp` acts only when `isKeyDown` is set, i.e. the machine took the matching `keyDown`. Otherwise it passes. Without this, a Control+Esc release that the hold machine did not start would be swallowed and replayed as plain Esc.
2. `setSuspended(Bool)`: while suspended, every input passes through untouched. Suspending runs the existing `interrupt()` so a half-pressed key does not hang.

The mode is still decided on `keyDown`; modifier changes during a hold are not inputs at all (the tap does not listen for `flagsChanged`), so pressing or releasing Shift mid-hold cannot end it.

### Toggle key: its own state machine and monitor

New `Domain/ToggleKeyStateMachine.swift` and `Adapters/ToggleKeyMonitor.swift`, the same split as the hold key.

The machine knows the `ToggleShortcut`, whether cancel is armed, and which key codes it swallowed on the way down:

| Input | Condition | Decision |
|---|---|---|
| `keyDown` | key and modifiers equal the shortcut, not autorepeat | swallow, emit `.pressBegan`, remember key code |
| `keyDown` | autorepeat of a remembered key | swallow |
| `keyDown` | Esc (53), no modifier, cancel armed | swallow, emit `.cancelRequested`, remember 53 |
| `keyUp` | remembered key code | swallow, forget it |
| anything else | | pass |
| `tapDisabled` | | re-enable tap, forget remembered keys |

Remembering by key code is what makes "release Control before Esc" safe: the `keyUp` of Esc is swallowed whatever the flags say.

No hold timer and no replay: the shortcut acts on key down, and the shortcut itself is not given back to the app.

*Alternative:* a mode on `HoldKeyStateMachine` with a zero hold threshold. Rejected: the hold machine's rules (threshold, replay, replay counter) do not apply, and the cancel key would need a second binding inside it.

### Port: one event, two switches

`HotkeyEvent` gains `.cancelRequested`. `HotkeyMonitoring` gains `setSuspended(_:)`, implemented by both monitors. The toggle monitor additionally implements a new port `ToggleKeyMonitoring: HotkeyMonitoring` with `setCancelArmed(_:)`.

Both switches are called by `DictationSession` from the main actor. The monitors keep their state on the main thread already, so no new synchronisation.

### Session: trigger, cancel, watchdog

New `DictationTrigger { case hold, toggle, button }` alongside `activeMode`. `begin(mode:trigger:)` records both. Rules:

- Hold key release (`end(mode:)`): ends only if `activeTrigger == .hold` and the mode matches. A stray release can no longer end a toggle or button recording.
- Toggle `.pressBegan`: `recording` with trigger `.toggle` → `end()`; otherwise `begin(mode: .standard, trigger: .toggle)`, which the state guard drops when busy.
- `.cancelRequested` and the HUD's ×: `cancelDictation()`, effective only for `recording` with trigger `.toggle`. It cancels `dictationTask`, closes the microphone, bumps `generation` and sets `.idle`. `onCompleted` is never called; the `state` didSet resumes music.
- `startDictation()` (button, ⌘R) uses trigger `.button`; `stopDictation()` still ends any recording.
- Watchdog: in `recording` with trigger `.toggle` no deadline is armed. The limits move from a static enum into an init parameter `limits: DictationLimits = .default`, so a test can use short limits.
- On every state change the session sets `isCancellable = state == .recording && activeTrigger == .toggle`, calls `toggleHotkey.setCancelArmed(isCancellable)` and `setSuspended(isCancellable)` on the hold monitors.

Suspending the hold monitors during a toggle recording means Esc reaches the toggle tap through the hold tap (which passes it) or directly (if the toggle tap runs first). Either tap order gives the same result. The hold monitors also cannot start a second recording or end the toggle one.

`run()` merges up to three streams. `merge` becomes a list of `(stream, source)` with the primary still deciding when the merged stream ends.

### Persisted shortcut

New `ToggleShortcut` value object: `keyCode: UInt16`, `modifiers: HotkeyModifiers`; the initializer throws `ToggleShortcut.Invalid.missingModifier` for empty modifiers and `.modifierOnly` for a bare modifier key. Default: Esc + Control.

New `ToggleHotkeyPreference`, same shape as `LLMHotkeyPreference`:

| Key | Type | Default | Migration |
|---|---|---|---|
| `com.mbr.roger.toggleHotkey.keyCode` | Int | 53 | none, new |
| `com.mbr.roger.toggleHotkey.modifiers` | Int (`HotkeyModifiers.rawValue`) | `control` | none, new |

A stored pair that fails validation falls back to the default. Existing `hotkey.*` and `llmHotkey.*` keys are untouched; bindings read from them get `modifiers = []`.

### Settings and recorder

`HotkeyRecorder` gets a `requiresModifier` flag and reports `(keyCode, HotkeyModifiers)`. With the flag set it ignores `flagsChanged`, reads `event.modifierFlags` on `keyDown`, and rejects a press without modifier with its own message. Existing callers pass `false` and ignore the modifiers.

`KeyNames` gets a display string for a shortcut in macOS order (⌃⌥⇧⌘ then key name).

New panel "Aufnahme umschalten" directly after "Push-to-Talk" in `SettingsView`, with the recorder and one explanatory sentence (start and end with the shortcut, Esc cancels).

While a recorder is armed, `RogerApp` suspends the toggle monitor; otherwise the global tap swallows Control+Esc before the local recorder sees it. `HotkeyRecorder` reports arming through a new `onArmedChange` callback.

`RogerApp.rebindToggleShortcut(_:)` stores, rebinds the monitor and cancels a running toggle recording (spec: *Rebinding during a toggle recording*).

### HUD

`HUDModel` gets `isCancellable`, set from the session in `RogerApp.apply`. `DictationHUDView` shows an × at the trailing end of the bubble while it is true. `HUDPanel` sets `ignoresMouseEvents = !isCancellable`. The panel stays `nonactivatingPanel`, so a click does not take focus from the frontmost app. The hosting view must accept the first mouse click, or the first click only activates the panel.

### Files

| File | Change |
|---|---|
| `Sources/RogerCore/Domain/HotkeyModifiers.swift` | new |
| `Sources/RogerCore/Domain/ToggleShortcut.swift` | new |
| `Sources/RogerCore/Domain/ToggleKeyStateMachine.swift` | new |
| `Sources/RogerCore/Domain/HotkeyBinding.swift` | `modifiers` field |
| `Sources/RogerCore/Domain/HoldKeyStateMachine.swift` | modifier match, own key-up only, suspended |
| `Sources/RogerCore/Adapters/HoldKeyMonitor.swift` | flags → modifiers, `setSuspended` |
| `Sources/RogerCore/Adapters/ToggleKeyMonitor.swift` | new |
| `Sources/RogerCore/Ports/HotkeyMonitoring.swift` | `.cancelRequested`, `setSuspended`, `ToggleKeyMonitoring` |
| `Sources/RogerCore/DictationSession.swift` | trigger, toggle stream, cancel, watchdog, limits, `isCancellable` |
| `Sources/RogerCore/ToggleHotkeyPreference.swift` | new |
| `Sources/Roger/RogerApp.swift` | wiring, rebind, recorder suspension, cancel |
| `Sources/Roger/Settings/SettingsView.swift`, `HotkeyRecorder.swift`, `KeyNames.swift` | panel, modifier capture, display |
| `Sources/Roger/HUD/HUDModel.swift`, `DictationHUDView.swift`, `HUDPanel.swift` | × button, mouse events |
| `Tests/RogerCoreTests/HoldKeyStateMachineTests.swift`, `ToggleKeyStateMachineTests.swift` (new), `DictationSessionModeTests.swift`, `ToggleShortcutTests.swift` (new) | tests |
| `README.md` | toggle shortcut in usage |

## Risks / Trade-offs

- [A third event tap adds latency to every key press] → The callback compares key code and flags and returns; same cost as the LLM tap. Checked by typing normally in the manual check.
- [Control+Esc is already used by some app or by accessibility settings on the user's machine] → Rebindable; the manual check confirms it reaches Roger on the target machine.
- [Forgotten toggle recording keeps the microphone open and music paused for hours] → Accepted per #55; the HUD stays visible on every Space and shows the ×.
- [HUD takes clicks while cancellable and covers a small area of the screen] → Only during toggle recordings; the panel stays the size of the bubble.
- [Suspending the hold monitors while a hold key is half pressed] → `interrupt()` resets the machine; the key's later `keyUp` passes through to the app, which ignores an unmatched release.
- [Behaviour change: modified Esc no longer starts push-to-talk] → Intended and listed as BREAKING in the proposal; the push-to-talk short-press replay for plain Esc is unchanged.
