# toggle-recording Specification

## Purpose

Lets the user start a standard recording with one shortcut and end it with the same shortcut, without holding a key, and cancel it without injecting anything.

State matrix. Surfaces touched: global hotkey, HUD, settings tab. The menu bar item and the main window's control head show a toggle recording like any recording; the matrix names them only where they act on it.

| State | Hotkey (toggle shortcut, Esc, push-to-talk keys) | HUD | Settings tab | Menu bar / main window |
|---|---|---|---|---|
| Idle | Toggle shortcut starts a recording — *Start with the toggle shortcut*; push-to-talk keys as before — *Plain push-to-talk key still starts push-to-talk* | Hidden | Toggle shortcut shown and rebindable — *Rebinding the toggle shortcut* | Unchanged |
| Toggle recording | Toggle shortcut ends and injects — *End with the toggle shortcut*; Esc cancels — *Esc cancels a toggle recording*, *Held Esc during a toggle recording*; other keys do nothing — *Push-to-talk keys during a toggle recording* | Recording look plus × — *HUD shows the cancel button*, *Cancel with the × button* | Rebinding ends the recording without injecting — *Rebinding during a toggle recording* | Window button "stop" ends and injects — *Window button ends a toggle recording* |
| Toggle recording longer than 300 s | Still running — *No time limit while recording* | Stays visible | n/a, no difference | n/a, no difference |
| Push-to-talk or LLM recording (key held) | Toggle shortcut does nothing — *Toggle shortcut during a held recording*; Esc as the held key behaves as before | No × — *HUD of a held recording has no cancel button* | n/a, unchanged | Unchanged |
| Recording started from window button or ⌘R | Toggle shortcut does nothing; Esc does not cancel — *Button recording is not a toggle recording* | No × | n/a | Out of scope (#56), unchanged |
| Transcribing / injecting after a toggle recording | Toggle shortcut and Esc do nothing to it — *Keys after the toggle recording ended* | Sweeping bars, no × — *HUD after the toggle recording ended* | n/a | Unchanged |
| Transcription hangs | Watchdog fails the dictation after 30 s as before — *Finishing watchdog still applies* | Hides with the failure | n/a | Shows the failure as before |
| Cancelled | Nothing injected, no history entry, music resumes — *Esc cancels a toggle recording* | Hides | n/a | Back to idle, no history entry |
| Dictation stack not running (permissions missing, failed start) | Toggle shortcut does nothing and reaches the frontmost app — *Toggle shortcut while the stack is down* | Hidden | Rebinding still persists | Unchanged |
| Recorder armed in settings | Recorder takes the key press; no recording starts — *Recorder rejects a key without modifier* | Hidden | Captures key and modifiers | n/a |

## Requirements

### Requirement: Toggle shortcut starts a recording
When no dictation is running, pressing the toggle shortcut SHALL start a standard recording, using the same microphone, music pause and recognition as push-to-talk. The default toggle shortcut SHALL be Control+Esc. Starting SHALL react on key down, without a hold time.

#### Scenario: Start with the toggle shortcut
- **WHEN** Roger is idle and the user presses Control+Esc
- **THEN** a recording starts, music pauses if that setting is on, and the HUD appears

#### Scenario: Releasing the toggle shortcut keeps recording
- **WHEN** a toggle recording was started and the user releases Control and Esc
- **THEN** the recording continues

#### Scenario: Toggle shortcut while the stack is down
- **WHEN** the dictation stack is not running and the user presses the toggle shortcut
- **THEN** no recording starts

### Requirement: Toggle shortcut ends a recording and injects
Pressing the toggle shortcut again during a toggle recording SHALL end it. The recording SHALL then be transcribed, formatted with the dictionary, injected into the frontmost app and added to history, exactly as a released push-to-talk key does.

#### Scenario: End with the toggle shortcut
- **WHEN** a toggle recording runs and the user presses Control+Esc again
- **THEN** the recording ends, the text is injected into the frontmost app, and the dictation appears in history

#### Scenario: Releasing Control before Esc
- **WHEN** during a toggle recording the user presses Control+Esc and releases Control before Esc
- **THEN** the recording ends and injects once, and no plain Esc reaches the frontmost app

#### Scenario: Window button ends a toggle recording
- **WHEN** a toggle recording runs and the user ends it with the recording button in the main window
- **THEN** it ends and injects like the toggle shortcut does

### Requirement: Esc cancels a toggle recording
During a toggle recording, pressing Esc without a modifier SHALL cancel it: the microphone stops, nothing is transcribed or injected, and nothing is added to history. That Esc press SHALL NOT start a push-to-talk recording and SHALL NOT reach the frontmost app. Esc cancels regardless of which key push-to-talk is bound to.

#### Scenario: Esc cancels a toggle recording
- **WHEN** a toggle recording runs and the user presses and releases Esc
- **THEN** the HUD hides, no text is injected, no history entry is added, music resumes if it was paused, and Roger is idle

#### Scenario: Held Esc during a toggle recording
- **WHEN** a toggle recording runs, push-to-talk is bound to Esc, and the user holds Esc longer than the hold time
- **THEN** the toggle recording is cancelled and no push-to-talk recording starts

#### Scenario: Esc after cancelling
- **WHEN** a toggle recording was cancelled with Esc and the user presses Esc again
- **THEN** Esc behaves as it does when Roger is idle

### Requirement: HUD shows a cancel button during a toggle recording
During a toggle recording the HUD SHALL look like a push-to-talk recording plus an × button. Clicking × SHALL cancel exactly as Esc does and SHALL NOT take focus from the frontmost app. Held recordings, button recordings and the transcribing and injecting states SHALL show no × button.

#### Scenario: HUD shows the cancel button
- **WHEN** a toggle recording runs
- **THEN** the HUD shows the level bars and an × button

#### Scenario: Cancel with the × button
- **WHEN** a toggle recording runs and the user clicks ×
- **THEN** the recording is cancelled as with Esc, and the frontmost app keeps focus

#### Scenario: HUD of a held recording has no cancel button
- **WHEN** a push-to-talk or LLM cleanup recording runs
- **THEN** the HUD shows no × button and does not take clicks

#### Scenario: HUD after the toggle recording ended
- **WHEN** a toggle recording was ended with the toggle shortcut and Roger is transcribing or injecting
- **THEN** the HUD shows the sweeping bars without an × button

### Requirement: No time limit for a toggle recording
A toggle recording SHALL run until the user ends or cancels it. The time limit for transcribing and injecting SHALL still apply.

#### Scenario: No time limit while recording
- **WHEN** a toggle recording runs for more than 300 seconds
- **THEN** it keeps recording, and ending it with the toggle shortcut injects the whole dictation

#### Scenario: Finishing watchdog still applies
- **WHEN** a toggle recording was ended and transcribing does not finish within 30 seconds
- **THEN** the dictation fails with the timeout message, as for push-to-talk

### Requirement: One dictation at a time
While any dictation is recording, transcribing or injecting, a key that did not start it SHALL NOT start, end or cancel it. The only exceptions are the toggle shortcut and Esc during a toggle recording.

#### Scenario: Push-to-talk keys during a toggle recording
- **WHEN** a toggle recording runs and the user presses and releases the push-to-talk or LLM cleanup key (bound to a key other than Esc)
- **THEN** the toggle recording continues, and no second recording starts

#### Scenario: Toggle shortcut during a held recording
- **WHEN** a push-to-talk or LLM cleanup recording runs and the user presses the toggle shortcut
- **THEN** the held recording continues and ends on key release as before

#### Scenario: Button recording is not a toggle recording
- **WHEN** a recording was started from the main window or with ⌘R and the user presses the toggle shortcut or Esc
- **THEN** the recording continues and the HUD shows no × button

#### Scenario: Keys after the toggle recording ended
- **WHEN** a toggle recording was ended and Roger is transcribing or injecting, and the user presses the toggle shortcut or Esc
- **THEN** the running dictation finishes and injects, and no new recording starts

### Requirement: Push-to-talk keys match only without modifiers
The push-to-talk and LLM cleanup keys SHALL start a recording only when pressed with no modifier (Control, Option, Command, Shift) held. A press of the same key with a modifier SHALL pass through to the frontmost app unchanged. A modifier pressed or released during a held recording SHALL NOT end or change it.

#### Scenario: Plain push-to-talk key still starts push-to-talk
- **WHEN** push-to-talk is bound to Esc and the user holds Esc without a modifier
- **THEN** a push-to-talk recording starts after the hold time, as before

#### Scenario: Modified Esc does not start push-to-talk
- **WHEN** push-to-talk is bound to Esc and the user holds Shift+Esc past the hold time
- **THEN** no recording starts, and Shift+Esc reaches the frontmost app

#### Scenario: Modifier pressed during a held recording
- **WHEN** a push-to-talk recording runs and the user presses and releases Shift while holding the key
- **THEN** the recording continues and ends when the key is released

### Requirement: Toggle shortcut is rebindable with a modifier
The settings tab SHALL show the toggle shortcut and let the user record a new one. A shortcut SHALL consist of one non-modifier key and at least one of Control, Option, Command, Shift. A key without modifier SHALL be rejected with a reason and SHALL leave the binding unchanged. The binding SHALL persist across launches and SHALL take effect without a restart.

#### Scenario: Rebinding the toggle shortcut
- **WHEN** the user records Control+Option+R in the settings tab
- **THEN** the field shows ⌃⌥R, Control+Option+R starts and ends toggle recordings, Control+Esc no longer does, and the binding survives a relaunch

#### Scenario: Recorder rejects a key without modifier
- **WHEN** the user records F5 without a modifier
- **THEN** the recorder shows that the shortcut needs at least one modifier, and the previous shortcut stays

#### Scenario: Recorder rejects a bare modifier
- **WHEN** the user presses only Control while the recorder is armed
- **THEN** the recorder keeps waiting for a non-modifier key

#### Scenario: Rebinding during a toggle recording
- **WHEN** a toggle recording runs and the user changes the toggle shortcut
- **THEN** the running recording is cancelled without injecting, and the new shortcut applies from the next press
