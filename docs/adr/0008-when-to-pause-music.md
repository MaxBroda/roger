# 0008. Pause music only when something plays, and resume only what Roger paused

Status: Accepted

## Context

Music playing while the user dictates competes with the voice, and with a Bluetooth headset the switch to call mode is audible over it (see 0006). Pausing for the length of a dictation hides both. Doing it wrong is worse than not doing it: music that stops for good, or music that starts although the user had paused it.

The facts that shape the decision:

- Telling whether a player is playing costs an `osascript` spawn (see 0007): about 50 milliseconds when warm, cut off at 0.3 seconds. A Bluetooth headset's switch to call mode happens as soon as the microphone opens, so the microphone must wait for the pause.
- MediaRemote accepts a pause even when nothing plays and sends it to whichever app holds the media controls. Its answer says nothing about whether a player acted on it.
- Once paused, every player reports paused. Whether it was playing can only be asked before the pause.
- CoreAudio's `kAudioDevicePropertyDeviceIsRunningSomewhere` on the default output answers instantly, but a call, a video in the browser or a system sound make it run too.
- Pause and resume are fired from the main actor, while a resume on Bluetooth waits two seconds. A new dictation can start during that wait.
- On quit there may be no process left to finish asynchronous work.

## Decision

The feature is off by default (`MusicPausePreference`): reaching into other apps' playback is not something to start unasked. The preference is read at every dictation, so a change applies on the next press.

Pause, in `MediaRemotePlayback.pauseForDictation()`:

- `DictationSession` calls it right after entering `recording`. The call returns a task that ends once the pause is sent or skipped, and the dictation awaits it before opening the microphone, so a headset's call-mode switch happens while nothing is audible. The start of the recording moves by the probe's time.
- If Roger still holds the music down from a dictation whose resume was superseded, nothing is re-decided.
- It asks the now-playing probe first and pauses only if a player is playing. Any other sound on the output is not its business.
- `didPause` is set only after MediaRemote accepted the pause. The output route at that moment is stored for the resume's Bluetooth wait.

Resume, in `resumeAfterDictation(waitingForRoute:)`:

- It resumes only what Roger paused. Without `didPause` it does nothing, so a player the user had paused stays paused. It is safe to call twice or without a pause.
- `DictationSession` calls it from one place: the `state` observer, whenever the state leaves `recording`. Release, error, watchdog and cancel all pass through there, so no path can forget it.
- When the stored route was Bluetooth, it waits two seconds first (see 0006).

Ordering contract: every call returns at once and takes effect in the order it was made. All commands run on one serial queue. A resume that overtakes its pause finds nothing to resume and leaves the music down with nobody to bring it back. The queue also keeps CoreAudio off the main thread; the first CoreAudio query takes tens of milliseconds, and a stalled main thread costs Roger its event tap (see 0002).

A session epoch guards the Bluetooth wait. `pauseForDictation()` bumps it before dispatching, and `resumeAfterDictation(waitingForRoute:)` reads it at the call, not on the queue, so a press in between already counts as newer. A waiting resume ends its wait as soon as the epoch moves on, because the newer dictation's pause, and with it its microphone, waits behind it on the queue. It then leaves the music paused; the newer dictation owns it and resumes it itself.

Warm-up: at launch, if the feature is on, `warmUp()` loads the framework and runs the probe once on the queue. Both costs would otherwise land in the first dictation.

Quit: `DictationSession.shutdown()` calls `resumeAfterDictation(waitingForRoute: false)`. This sets a terminating flag, which cuts a running Bluetooth wait short, and runs the resume synchronously on the queue. The call blocks until the play command is sent, a matter of milliseconds. Music Roger paused comes back even when the user quits mid-dictation.

## Alternatives

### Always pause on key press

No detection cost. But the matching play on release would start music the user had paused, since Roger could not tell its own pause from theirs.

### Pause on a running default output, probe only when it is idle

Instant in the common case. But a call or a video runs the output too, the pause then reaches a player the user had paused, and the matching play starts it. Checking afterwards does not help, since a paused player reports paused.

### Ask the player while the hotkey is held, before the dictation starts

Hides the probe's time inside the hold threshold. It needs a new key-down signal from the hotkey monitors, and the toggle shortcut has no hold threshold to hide it in. At about 50 milliseconds the delay is not worth that.

### Use only the CoreAudio check

Instant, but cannot tell a player from a call, and misses players on AirPlay or an app-selected output.

### Pause and resume directly from the main actor

Avoids the queue, but blocks the main thread on CoreAudio and the probe, and leaves the order of pause and resume to whichever call finishes first.

## Consequences

- With the feature on, a dictation never starts music that was not playing before it, and quitting never leaves Roger's pause in place.
- Every dictation with the feature on waits for the probe before the microphone opens: about 50 milliseconds, at most 0.3 seconds if `osascript` hangs.
- A probe that fails reads as nothing playing, so the music keeps playing rather than being started later.
- Back-to-back dictations on Bluetooth keep the music down until the last one ends.
- Any new exit from `recording` gets the resume for free. Besides the state observer, only `shutdown()` calls the resume.
- Any new call into `MediaRemotePlayback` must go through its queue, or the ordering contract breaks.
