# 0001. Keep dictation logic behind ports, with adapters at the edge

Status: Accepted

## Context

A dictation touches almost every system service macOS has: a global key tap, the microphone, a speech model, the pasteboard and synthetic key events, the media controls of other apps, and optionally an on-device language model. Each of these is slow to start, can be missing, can change between macOS versions, or needs a permission. The flow that ties them together (key down, record, key up, transcribe, format, insert) is the part with the subtle bugs: races between a release and a microphone that is still opening, stray releases of a second key, watchdogs, cancellation. That flow has to be testable without any of the services present.

The recognition and formatting backends are not settled. Today recognition is Apple's on-device `SpeechAnalyzer`; a local model (Parakeet, Whisper) or a cloud service are realistic replacements. Formatting is a dictionary pass, optionally followed by an LLM cleanup.

## Decision

The package has two targets with a hard boundary.

- `RogerCore` holds everything that does not need AppKit or SwiftUI. Its ports in `Sources/RogerCore/Ports/` are protocols: `HotkeyMonitoring`, `ToggleKeyMonitoring`, `AudioCapturing`, `Transcribing`, `TextFormatting`, `TextInjecting`, `MediaPlaybackControlling`, `NowPlayingProbing`. The implementations that talk to the system live in `Sources/RogerCore/Adapters/`.
- `Roger` is the app: menu bar item, HUD, windows, settings. It builds the adapters and hands them to the core.

`DictationSession` is the state machine (`idle`, `recording`, `transcribing`, `injecting`, `failed`). It knows only its ports and receives them all through its initialiser. Everything that is optional for a given configuration (the LLM hotkey, its formatter, the toggle key) is an optional constructor parameter; `nil` makes the session behave exactly as it does without that feature. The spectrum band count is a constructor parameter too, because a meter whose count was forgotten would be silently dead.

Capabilities that only some backends have are separate ports beside `Transcribing`, not members of it:

- `ContextBiasing` for backends that accept a list of expected words.
- `LocaleConfigurable` for backends whose language is switched at runtime. A multilingual model with auto-detection has nothing to say here.

An adapter adopts the capabilities it has. `SpeechAnalyzerTranscriber` adopts all three.

Formatting is composable. `TextFormatting` returns the text and the trace of what changed, so the log can show whether the dictionary fired. `SequentialTextFormatter` chains two passes and merges their traces; the LLM path is `DictionaryCorrector` followed by `FoundationModelsFormatter`, so the deterministic, auditable pass runs first and its hits stay visible even when the model rewrites the prose.

Optional features never block a dictation. The rule applies to every adapter that is not on the critical path:

- LLM cleanup returns the untouched transcript when Apple Intelligence is unavailable, the model fails, or it returns nothing usable. Losing a dictation to a model hiccup is worse than skipping cleanup.
- Context biasing that fails is ignored. Recognition is worse without it, but it still recognises.
- Media pause treats "did nothing" as a valid outcome and loads its private framework defensively (see 0007).

Only the hotkey, the microphone, the transcriber and the injector may fail a dictation.

The app layer wires it in three parts:

- `AppDelegate` is the composition root. It builds `RogerApp`, the windows and the menu bar and connects them. It holds no state of its own.
- `RogerApp` is the application service. It owns the dictation stack (builds adapters, the session, retries; see 0013) and holds what both sides need: state, available languages, what is loading, what went wrong. It is `@MainActor @Observable`.
- SwiftUI windows observe `RogerApp` directly. The menu bar item and the HUD are AppKit and do not observe; `RogerApp` calls them through closures (`onStateChange`, `onSpectrum`, `onStatusChange`). Switching the activation policy belongs to the process, so `RogerApp` only reports the mode change and the delegate acts on it.

Threading rules for the ports (which ones are `@MainActor`, which run off the main thread) are in 0002.

## Alternatives

### One transcriber protocol with every capability

`Transcribing` with `setContextPhrases`, `activeLocale`, `use(_:)` and so on. Every backend would have to stub methods it cannot honour, and the caller could not tell a real no-op from a missing feature. Separate capability ports let the app ask "can this backend do it?" with a type check.

### Session talks to the frameworks directly

Fewer types, but the state machine could then only be tested by running the app with real keys and a microphone. The race conditions it guards against need fake ports that release a key at a chosen moment.

### LLM cleanup as a hard step

Fail the dictation when the model is unavailable or errors. The model is an optional beta on hardware that may not support it; the user would lose spoken text to a feature they could live without.

### Everything in the app target

Simpler package, but RogerCore's tests would need an app host, and AppKit types would leak into the logic.

## Consequences

- The session and the formatters are tested with fakes; adapters are thin and tested by hand in the app.
- Replacing the recognition backend means writing one adapter. Biasing and language switching follow automatically if it adopts the capability ports, and degrade to nothing if it does not.
- Turning on an optional feature that the session takes at construction (the LLM hotkey and formatter) rebuilds the stack. This costs a short model reload and is acceptable for a setting that rarely changes.
- New features that are not essential to getting text into the target app must follow the degradation rule: catch, log, and continue with the unchanged input.
- AppKit surfaces that need state get a closure on `RogerApp`, not a reference to the session.
