# 0008. Pause music only when something plays, and resume only what Roger paused

Status: Accepted

## Context

Music playing while the user dictates competes with the voice, and with a Bluetooth headset the switch to call mode is audible over it (see 0006). Pausing for the length of a dictation hides both. Doing it wrong is worse than not doing it: music that stops for good, or music that starts although the user had paused it.

The facts that shape the decision:

- Telling whether a player is playing costs an `osascript` spawn of up to about 0.3 seconds (see 0007). A Bluetooth headset's switch to call mode happens as soon as the microphone opens, so a slow check lets that switch play over still-running music.
- CoreAudio's `kAudioDevicePropertyDeviceIsRunningSomewhere` on the default output answers instantly whether anything is coming out of it. It does not see a player that sends elsewhere, such as AirPlay or an output chosen inside the app.
- Pause and resume are fired from the main actor, while a resume on Bluetooth waits two seconds. A new dictation can start during that wait.
- On quit there may be no process left to finish asynchronous work.

## Decision

The feature is off by default (`MusicPausePreference`): reaching into other apps' playback is not something to start unasked. The preference is read at every dictation, so a change applies on the next press.

Pause, in `MediaRemotePlayback.pauseForDictation()`:

- `DictationSession` calls it right after entering `recording` and before the microphone opens, so a headset's call-mode switch happens while nothing is audible.
- If Roger still holds the music down from a dictation whose resume was superseded, nothing is re-decided.
- It pauses when the default output is running. Only if the default output is idle does it pay for the now-playing probe, to catch a player sending elsewhere. If neither says something plays, it does nothing.
- `didPause` is set only after MediaRemote accepted the pause. The output route at that moment is stored for the resume's Bluetooth wait.

Resume, in `resumeAfterDictation(waitingForRoute:)`:

- It resumes only what Roger paused. Without `didPause` it does nothing, so a player the user had paused stays paused. It is safe to call twice or without a pause.
- `DictationSession` calls it from one place: the `state` observer, whenever the state leaves `recording`. Release, error, watchdog and cancel all pass through there, so no path can forget it.
- When the stored route was Bluetooth, it waits two seconds first (see 0006).

Ordering contract: every call returns at once and takes effect in the order it was made. All commands run on one serial queue. A resume that overtakes its pause finds nothing to resume and leaves the music down with nobody to bring it back. The queue also keeps CoreAudio off the main thread; the first CoreAudio query takes tens of milliseconds, and a stalled main thread costs Roger its event tap (see 0002).

A session epoch guards the Bluetooth wait. `pauseForDictation()` bumps it before dispatching, so it is in effect while an earlier resume is still waiting on the queue. A resume that finds a newer epoch after its wait leaves the music paused; the newer dictation owns it and resumes it itself.

Warm-up: at launch, if the feature is on, `warmUp()` loads the framework and runs the probe once on the queue. Both costs would otherwise land in the first dictation.

Quit: `DictationSession.shutdown()` calls `resumeAfterDictation(waitingForRoute: false)`. This sets a terminating flag, which cuts a running Bluetooth wait short, and runs the resume synchronously on the queue. The call blocks until the play command is sent, a matter of milliseconds. Music Roger paused comes back even when the user quits mid-dictation.

## Alternatives

### Always pause on key press

No detection cost. But the matching play on release would start music the user had paused, since Roger could not tell its own pause from theirs.

### Probe now-playing first, every time

One source of truth, but each press waits up to 0.3 seconds for `osascript` before the pause goes out, and the headset switch becomes audible. The CoreAudio check covers the common case instantly.

### Use only the CoreAudio check

Instant, but misses players on AirPlay or an app-selected output.

### Pause and resume directly from the main actor

Avoids the queue, but blocks the main thread on CoreAudio and the probe, and leaves the order of pause and resume to whichever call finishes first.

## Consequences

- With the feature on, a dictation never starts music that was not playing before it, and quitting never leaves Roger's pause in place.
- A running default output does not prove a media player is the source. A call or a system sound counts as running, and the pause then goes to whatever holds the media controls.
- Back-to-back dictations on Bluetooth keep the music down until the last one ends.
- Any new exit from `recording` gets the resume for free. Besides the state observer, only `shutdown()` calls the resume.
- Any new call into `MediaRemotePlayback` must go through its queue, or the ordering contract breaks.
