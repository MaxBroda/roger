# 0003. Hold keys with replay, a toggle shortcut with a modifier, one session for all

Status: Accepted

## Context

Roger starts a dictation from a global key. Two ways of pressing are supported: hold a key and talk (push-to-talk), or press a shortcut once to start and again to stop (toggle). An optional second hold key runs the same dictation through the LLM cleanup formatter.

The default push-to-talk key is Esc, which already has a job in every app. Swallowing it outright would kill it system-wide. Letters, digits and other typing keys are worse: a held-back typing key breaks typing. Modifier keys on their own only produce `flagsChanged`, never `keyDown` or `keyUp`, which are the events the taps watch.

Each hotkey kind needs its own `CGEvent` tap. macOS runs several taps in an order Roger does not control. The tap logic itself cannot run in CI: `CGEvent.tapCreate` needs accessibility permission. The failures that matter show up only after minutes of idling, which makes them hard to reproduce by hand.

## Decision

**Hold key.** `HoldKeyMonitor` swallows every plain press of the bound key and starts a timer (`HotkeyBinding.holdThreshold`, 220 ms by default). If the timer elapses, the press is push-to-talk and stays swallowed until its release ends the dictation. If the key is released first, the press is replayed as an ordinary keystroke; the cost is the threshold as latency. A higher threshold makes the key feel more sluggish.

- Replay is a property of the key, not a preference: every key except a modifier has a job and gets it back (`HotkeyBinding.needsReplay`).
- The replay is posted at `cghidEventTap`. Posted at the session end, the event would land behind all taps, where Raycast, Spotlight or Alfred never see it. At the HID end Roger's own tap sees it too, so replayed events carry a marker in `eventSourceUserData`. A counter of expected replays, reset after 250 ms, ends the loop if the marker gets lost, and keeps a later real press from being taken for a replay if a replayed event never comes back.
- The binding must match its modifiers exactly. Control+Esc, Shift+Esc and a key-up whose key-down Roger did not take pass through. Modifiers pressed during a held dictation change nothing.
- Typing keys and bare modifiers cannot be bound (`HotkeyBinding.unusableReason`); the recorder says why. The LLM key defaults to F13, which has no job of its own and produces real key events.
- When macOS disables the tap, every event of the stall is lost, a key-up included. The monitor re-enables the tap and gives up the hold state instead of waiting for that key-up; a running hold dictation ends.
- Rebinding keeps the tap (it listens to all keys anyway, and rebuilding it would trigger the TCC check again) but ends a dictation running on the old key, or its session would never hear the release.

**Toggle shortcut.** `ToggleKeyMonitor` acts on key-down, with no hold time and no replay; the shortcut is never given back. So it needs at least one modifier, or a bare key would be taken from every app (`ToggleShortcut.init` throws `missingModifier`). The default is Control+Esc: Command+Esc is taken by the system, and Option+Esc opens word completion in text fields. Once a press is taken, its repeats and its release are swallowed too, whatever the modifiers say by then, so releasing Control before Esc does not hand a lone Esc release to the frontmost app.

**Key arbitration.** Each hotkey kind has its own tap and state machine: the rules differ too much for one. While a toggle recording runs, `DictationSession` arms plain Esc as the cancel key on the toggle monitor and suspends both hold monitors. Because the hold keys stand down entirely, Esc reaches the cancel whatever order macOS runs the taps in and whatever key push-to-talk is bound to. The toggle monitor ignores marked events, so a replayed Esc is never taken as cancel. While a hotkey recorder in settings is armed, the toggle monitor is suspended: the recorder is a local monitor, and the toggle tap would swallow Control+Esc before it got there. The two hold keys cannot share a key code, or both monitors race over the same press.

**One session.** All hotkeys feed one `DictationSession`. Each stream is tagged with its source and merged; the merged stream ends with the primary stream. The mode (`DictationMode`, which picks the formatter) is chosen per press, not per session. `DictationTrigger` records how the running dictation was started and therefore what may end it: a hold dictation ends only on the release of the key that started it, a toggle recording on the next shortcut press, and only a toggle recording may be cancelled. A toggle recording has no recording time limit; the finishing limit still applies. Rebinding the toggle shortcut cancels a running toggle recording, because Roger's own window is in front and there is nowhere to inject.

**Functional core, imperative shell.** The rules live in `HoldKeyStateMachine` and `ToggleKeyStateMachine` in `RogerCore/Domain`. They take inputs and return a `Decision`: whether the event passes through, plus effects (start or cancel the timer, replay, re-enable the tap, emit an event). They decide and do not act. The monitors in `RogerCore/Adapters` only translate `CGEvent`s into inputs and effects back into CoreGraphics calls.

## Alternatives

### Swallow the hold key outright

No timer and no replay. Esc, or any other bound key, would be dead in every app.

### One tap for all hotkeys

One callback would have to mix hold time and replay with act-on-key-down and never-give-back. Separate taps keep each machine small. The cost is undefined tap order, which suspension while armed makes irrelevant.

### A second `DictationSession` for the LLM key

Two sessions would compete for one microphone, one music pause and one HUD. One session already allows only one dictation at a time through its state; tagging the source and checking `activeMode` and `activeTrigger` is enough to keep the other key's press and release from acting on it.

### Modifier keys as push-to-talk

Would need `flagsChanged` handling in the tap, which watches only key-down and key-up. The recorder rejects bare modifiers instead.

## Consequences

- The state machines are tested without a tap (`HoldKeyStateMachineTests`, `ToggleKeyStateMachineTests`, `DictationSessionModeTests`). New hotkey rules go into the machines, not the monitors.
- A short press of the push-to-talk key reaches apps one threshold late.
- A new hotkey kind needs its own monitor and a defined interaction with suspension and the cancel key.
- The second hold tap exists only while the LLM cleanup beta is on. Turning it on or off rebuilds the stack, since the session takes its hotkeys at construction.
