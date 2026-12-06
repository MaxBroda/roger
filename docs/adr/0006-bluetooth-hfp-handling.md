# 0006. Never dictate on a Bluetooth microphone implicitly

Status: Accepted

## Context

A Bluetooth headset can play high-quality stereo or carry a microphone, not both. As soon as any process opens its input, macOS switches the link to HFP: mono, low quality in both directions. The switch costs around a second at recording start, recognition gets worse, and the headset lingers in call mode for up to about two seconds after the microphone closes. For as long as anyone holds the input, music on the headset stays degraded.

The macOS default input usually becomes the headset the moment it connects. Following the system default therefore puts dictation on the headset for most users who wear one, while the built-in microphone would do better and leave the music untouched.

Other inputs cause different failures:

- Loopback and virtual drivers (Teams Audio, BlackHole, Loopback) and AirPlay receivers carry what other programs play. Recording from one succeeds in every measurable way: the device opens, buffers arrive on time, and every sample is digital silence. From the outside this looks like Roger being broken.
- CoreAudio labels Continuity microphones (iPhone, iPad, Apple Watch) as built-in.
- Aggregate devices often wrap a real microphone.

## Decision

The promise of the microphone setting is negative: no dictation on a Bluetooth microphone unless the user picked it.

`InputDeviceSelection` has three cases: `.automatic` (follow the system default), `.builtIn` (the default for a fresh install) and `.explicit(uid:)`. The preference stores the semantic choice and the CoreAudio UID, never the numeric device ID, which changes across reboots and reconnects. A pinned device's name is stored as a label only, so the UI can say which device is missing.

`AudioDeviceEnumerator.resolve(_:available:systemDefault:)` decides the device without touching CoreAudio, so the rules are covered by `InputDeviceResolutionTests` rather than by whatever happens to be plugged in. It returns a `ResolvedInputDevice` that says whether the device is the user's choice or a substitute. A substitution nobody sees is how a dictation ends up on the headset the setting was meant to avoid.

- `.explicit`: the pinned device if connected and able to carry a voice. Otherwise the built-in microphone, then the system default, then any voice-capable device. Built-in comes before the system default because, with a headset connected, the system default is the headset. The pin itself stays stored and wins again when the device returns.
- `.builtIn`: the built-in microphone. A Mac without one (Mac Pro, external-only setups) uses the system default as the normal choice, not as a substitute, unless it cannot carry a voice.
- `.automatic`: the system default, unless it cannot carry a voice; then built-in, then any voice-capable device.

`InputDevice.canCaptureVoice` is false for the `.virtual` transport (virtual, AirPlay, AVB). Such devices are not offered in settings. A connected pin that cannot carry a voice counts as absent, because silence is worse than a substitution. A pin to such a device is dropped to `.builtIn` at launch, and the settings panel names the dropped device; a pin to an absent device is kept, since the device may come back. Aggregate devices stay usable.

Continuity microphones are reclassified from built-in to `.continuity` by name, so `.builtIn` never picks an iPhone.

The settings panel marks Bluetooth devices with a warning and explains the mono switch. When the system default input is a Bluetooth headset that Roger does not use, it says that any program opening that input switches the headset to mono, and that Roger is not the cause.

Where Roger does run alongside HFP, it plans around the route switch:

- The music pause goes out before the microphone opens, so the switch to call mode happens while nothing is audible (see 0008).
- The resume waits a fixed two seconds when the output route before the pause was Bluetooth, so playback does not start in mono over the call channel and end on a dropout. Built-in and wired outputs never switch modes and resume at once. The output sample rate is not a reliable tell across headsets, so the wait is a fixed span; it is cut short on quit.
- The dictation's start timestamp is taken before the state change and the route switch, so the switch counts as time the user spends holding the key in the saved-time figure.
- The spectrum display analyses at a fixed 30 frames per second, because chunk sizes differ by device (10 ms built-in, 20 ms Bluetooth), and smooths the rise, because a headset microphone rides its own automatic gain.

## Alternatives

### Use the macOS default input

The obvious choice and what `.automatic` still offers. As the default it lost: once a headset connects, the system default is the headset, and every dictation degrades the music.

### Fall back to the system default when a pinned device is missing

The natural fallback, and it puts the dictation on the headset whenever a pinned external microphone is unplugged and a headset is connected. Built-in comes first instead.

### Offer every input device

The list macOS shows under Sound › Input includes loopback drivers. Offering it unfiltered lets a user pin one and get silent dictations with no explanation. Roger leaves them out instead and drops an existing pin with a visible notice.

## Consequences

- Users with a Bluetooth headset keep full-quality music while dictating, unless they pin the headset.
- Device resolution is one pure function used by both capture and settings, so the panel cannot claim a different device than the one that records.
- A substitution is visible: the settings panel shows the missing device by name and what Roger records from instead.
- New transports must decide `canCaptureVoice` and `isRecommendedForDictation` explicitly.
- Detecting Continuity microphones by name ("iphone", "ipad", "watch") is a heuristic and breaks if Apple renames them.
- Every Bluetooth resume costs two seconds of silence after the key is released.
