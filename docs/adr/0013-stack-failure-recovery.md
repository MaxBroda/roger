# 0013. Tear down, report and retry a failed dictation stack

Status: Accepted

## Context

The dictation stack is everything `RogerApp.startDictationStack()` builds: the speech recognizer (`SpeechAnalyzerTranscriber`, including its model assets), the event taps of the hold and toggle keys, microphone capture, media control and the `DictationSession` that ties them together through ports (ADR 0001).

Each of these can fail outside Roger's control. The recognizer backend can be briefly unavailable or have no model for the chosen language. An event tap cannot be created without the permissions, and after sleep the tap is often gone and the session with it. A capture device can be busy or missing (ADR 0005). Any backend call can also stall without ever returning.

Roger has no supervisor. Nothing relaunches it, and the user reaches it only through the hotkey, the menu bar and the main window. A failure that leaves the event tap dead leaves the key dead: only a relaunch helps, and the user may not even know that.

Two kinds of failure need different handling:

- The stack fails: preparing the recognizer throws, or `session.run()` ends with an error. Nothing works until the stack is rebuilt.
- One dictation fails or hangs while the stack is fine. The next dictation should work.

## Decision

**Stack failure.** Any error from preparing the recognizer or from `session.run()` goes to `handleStackFailure`, which does three things in order:

1. Tear down. `teardownStack()` cancels the run task, unhooks the dictionary, shuts the session down (taps, microphone, media) and drops monitors and transcriber. Nothing half-built stays behind.
2. Report. The error goes to the system log, because the menu bar message does not stay. `state` becomes `.failed(message)`, which the status line in the menu bar and the main window show. The HUD does not: it shows dictation only, and a failure there looks like a recording that never ends.
3. Retry. A new `startDictationStack()` is scheduled after 5, 20 and 60 seconds. The usual cause is a backend that is briefly unavailable, which resolves itself, just not immediately. After the third failure Roger stops trying and logs it: three failures mean it is not about timing.

The attempt counter resets to zero as soon as the recognizer is ready, so a later failure gets the full budget again. A new attempt starts from `.idle`, not from the old failure.

Waking from sleep also resets the counter, cancels a pending retry and starts the stack, but only if it is down. A live session survives sleep, and rebuilding it would kill a recording in progress.

The stack starts only once onboarding reports all permissions in place, because the event tap would fail otherwise.

**Failure while the stack is up.** `.failed` is a message, not a state to stay in. While a session exists, `RogerApp` returns `.failed` to `.idle` after six seconds; the session itself does so after three seconds for an error inside a dictation. Once the stack is torn down, the failure is the truth and stays until the next attempt.

**Hangs.** `DictationSession` puts a deadline on every state, re-armed on each change (`DictationLimits`):

- Recording: 300 seconds, then it ends like a key release. What was spoken is kept, only the release was missing. A toggle recording has no limit; it runs until the user ends it.
- Transcribing and injecting: 30 seconds, then the dictation task is cancelled, the microphone closed, and the session shows a timeout failure before returning to idle.

On a timeout or cancel the session's generation counter advances. Work still running for the old dictation then belongs to no one: it cannot overwrite the state or inject text into an app the user has long left.

**Disabled taps.** When macOS disables an event tap by timeout or user input, the key monitors re-enable it and end a held dictation as if the key were released (ADR 0003). Capture devices open off the main thread, because a stalled main thread is what makes macOS revoke the tap (ADR 0002).

## Alternatives

### Stay in `.failed`

Show the error and wait for the user. The event tap would be gone with the stack: the bubble stuck, the key dead, and only a relaunch helps. The user sees a message they cannot act on.

### Crash or quit on failure

Let the process die and start fresh. Nothing restarts Roger, so the user would lose the hotkey without notice, and a transient backend outage would cost a manual relaunch.

### Retry without a limit

Keep retrying at a fixed interval. A failure that survives a minute is not transient, for example a missing permission or no model for the language. Endless retries would reload the model again and again and hide the real problem behind a recurring "Lade Sprachmodell …".

### Repair the failed component in place

Restart only the tap or only the recognizer. `DictationSession` takes its ports at construction, and a partly working stack is harder to reason about than a fresh one. Rebuilding the whole stack is one code path for every cause.

### No deadlines on dictation states

Trust every backend call to return. Any stall would then be final: the session stuck in transcribing, no new dictation accepted, only a relaunch helps.

## Consequences

- Most transient failures heal within a minute without the user doing anything. Wake covers the common case of a tap lost during sleep.
- After the third failed attempt the stack stays down until the next wake or a relaunch. The status line then shows the failure, and the toggle shortcut passes through to the frontmost app.
- Every retry reloads the recognizer and shows the loading message.
- Every new component of the stack must throw from its start or prepare step instead of swallowing errors, and must be released in `teardownStack()`.
- Every asynchronous step inside a dictation must check the generation before it writes state or injects text.
- The limits are fixed values. A dictation held longer than five minutes ends on its own.
