# 0002. Keep dictation state on the MainActor and the event tap free of Swift concurrency

Status: Accepted

## Context

Roger watches global keys through `CGEvent` taps. A tap's run-loop source sits on the main run loop, so its callback runs on the main thread, as plain C, with no Swift task underneath. The callback has to return its verdict (pass the event on or swallow it) synchronously, and it has to be fast: macOS disables a tap that answers too slowly and reports `tapDisabledByTimeout`. A stalled main thread has the same effect, because the callback cannot run while the main thread is busy.

Inside the callback, any use of the concurrency runtime is fatal. `MainActor.assumeIsolated` makes the runtime check its executor on every keystroke, and that check crashes Roger reproducibly with SIGSEGV in `swift_task_isCurrentExecutorWithFlags`. An actor hop into an isolated method crashes the same way.

Other work does block: opening a capture device can take seconds, the first CoreAudio query for the output route costs tens of milliseconds, and the now-playing probe spawns a process. Audio buffers arrive on a capture queue, not on the main thread.

## Decision

The MainActor owns all dictation and UI state: `DictationSession`, `RogerApp`, the windows, `HUDModel`, `HistoryStore` and `DictionaryStore` (every change to the stores comes from a user action). `DirectoryWatcher` delivers on the main queue and enters the MainActor with `assumeIsolated`.

The hotkey monitors are not `@MainActor`. `HotkeyMonitoring` is a plain `Sendable` protocol, and `HoldKeyMonitor` and `ToggleKeyMonitor` are `@unchecked Sendable` classes whose state is only touched on the main thread: the tap callback, the `DispatchSourceTimer`s on `.main`, and the setters called from the MainActor. Nothing in the callback touches the concurrency runtime. Events leave through an `AsyncStream` continuation, which may be fed from any thread; `DictationSession` consumes the streams on the MainActor. `CoreGraphics` is imported with `@preconcurrency` because `CGEvent` is not `Sendable`.

AppKit's local event monitors (`KeyboardNavigationMonitor`, `HotkeyRecorder`) do use `MainActor.assumeIsolated`. `NSEvent` is not `Sendable`, so only the verdict (consumed or not) leaves the isolated closure.

Anything that can block runs off the main thread:

- `DictationSession.openMicrophone` is `nonisolated`, and `closeMicrophone` runs in a detached task that the caller does not wait for. The audio stream ends once capture stops.
- `MediaRemotePlayback` runs every command on one serial `DispatchQueue`. Order is the main reason: a resume that overtakes its pause finds nothing to resume, and the music stays down with nobody left to bring it back. Keeping CoreAudio and the probe off the main thread is the second reason. Its mutable state is guarded by an `NSLock`.
- `MicrophoneCapture` receives sample buffers on its own serial queue. Its session and stream state sit behind one lock, the converter cache behind another.
- `SpeechAnalyzerTranscriber` is an actor.

`@unchecked Sendable` is used only where the compiler cannot see a guarantee that holds:

- Lock- or queue-guarded classes: `MediaRemotePlayback`, `MicrophoneCapture`.
- Main-thread-only classes: the two hotkey monitors.
- Preference wrappers around `UserDefaults`, which is thread-safe but not annotated as `Sendable`.
- `AudioChunk`: its buffer is only read after creation and belongs to the receiver from the `yield` on, the same contract Apple uses for `AnalyzerInput`.
- `SingleBufferSource` in `MicrophoneCapture`: its block runs synchronously inside `AVAudioConverter.convert(to:)`, on the calling thread.

`DictationSession` runs each dictation as a task. Every dictation bumps a generation counter, and a task checks it after every suspension point before it changes state, opens or closes the microphone, or injects. A straggler from a cancelled or timed-out dictation therefore cannot overwrite the state of the next one.

The microphone is only partly covered. After `cancelDictation()`, the next dictation awaits the cancelled task before it opens the microphone. A timeout cancels its task without keeping it, so the next dictation does not wait for it. And `closeMicrophone` sends `audio.stop()` from a detached task that nothing awaits. In both cases a late stop from the old dictation can still reach a new recording. Closing this gap needs a capture handle per dictation, whose stop ends only its own capture.

## Alternatives

### `@MainActor` monitors with `assumeIsolated` in the tap callback

The natural fit for state that lives on the main thread. It crashes with SIGSEGV in the executor check on every keystroke.

### Hop to the MainActor from the callback

Does not work: the callback must return its pass-or-swallow verdict synchronously, and a hop goes through the concurrency runtime, which crashes in the callback.

### An actor for media playback

Commands are issued from synchronous MainActor code, so they would reach an actor as unstructured tasks, which carry no ordering guarantee. A pause and its resume could arrive in the wrong order. The serial queue gives FIFO order for free.

## Consequences

- The compiler does not check the monitors. Every new piece of monitor state must be touched on the main thread only, and nothing reachable from the tap callback may use `async`, actors or `assumeIsolated`.
- Any main-thread stall costs the event tap. New blocking work (device I/O, process spawns, CoreAudio queries) belongs on a queue or in a `nonisolated` function, never on the MainActor.
- The monitors handle `tapDisabledByTimeout` and `tapDisabledByUserInput` by re-enabling the tap; how a lost key-up is treated is in ADR 0003.
- The tap holds an `Unmanaged` retain of its monitor as `userInfo`. `stop()` releases it only after the tap is invalidated, so no callback can reach freed memory.
- Each `@unchecked Sendable` needs a short reason at the type; the reasons above are the accepted ones.
- Async code in `DictationSession` must re-check the generation after every `await`.
