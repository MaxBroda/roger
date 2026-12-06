# 0005. Capture the microphone with AVCaptureSession

Status: Accepted

## Context

Roger records only while a key is held or a toggle recording runs. Every dictation opens the microphone, streams audio into the transcriber and closes it again. The transcriber names the format it wants, usually 16 kHz mono PCM.

The capture path has to work with every input a user may pick: the built-in microphone, USB and Thunderbolt interfaces, aggregate devices and Bluetooth headsets. Which device is used is a separate decision (see 0006); this record covers how audio is read from it.

On macOS, `AVAudioEngine`'s input node is backed by an AUHAL unit. With a Bluetooth headset as input, the HFP link comes up, carries zero SCO packets, and macOS tears it down after about three seconds. This happens with the headset pinned to the engine and with the headset as system default. The capture stack (`AVCaptureSession`) drives the same headset for minutes.

The user's device choice is persisted as a CoreAudio device UID. `AVCaptureDevice.uniqueID` is that same string.

## Decision

`MicrophoneCapture` (`Sources/RogerCore/Adapters/MicrophoneCapture.swift`) builds a fresh `AVCaptureSession` per dictation:

- The input is `AVCaptureDevice(uniqueID:)` with the UID the preference resolves to. No lookup table and no AudioUnit re-pointing. If nothing resolves, it falls back to `AVCaptureDevice.default(for: .audio)`.
- The output is an `AVCaptureAudioDataOutput` whose `audioSettings` request the transcriber's format directly: linear PCM with the target's sample rate, channel count, bit depth, float, endianness and interleaving flags. macOS honours these settings for audio outputs, so buffers usually arrive ready to use.
- An `AVAudioConverter` is the fallback for a device that refuses those settings. It is built once per input format and cached, because building one costs a few milliseconds and would otherwise run for every buffer. It is rebuilt only when the delivered format changes.
- Formats are compared by sample rate, channel count, sample type and interleaving. `AVAudioFormat`'s own equality also compares the channel layout object, which the capture stack fills in differently for the same mono stream, so it would force needless conversions.
- `AVAudioConverter`'s input block must yield exactly one buffer and then nothing. `SingleBufferSource` does that; it is `@unchecked Sendable` because the block runs synchronously inside `convert(to:)` on the calling thread.

How the stream ends:

- `stop()` stops the session, releases the device and finishes the `AsyncStream`. Releasing matters: a Bluetooth headset stays in low-quality HFP mode as long as any process holds its input.
- The session stops itself on a runtime error, such as an unplugged device or a dropped Bluetooth link. `MicrophoneCapture` observes `AVCaptureSession.runtimeErrorNotification`, calls `stop()`, and the stream ends. The dictation cannot continue; the session's watchdog takes over (see 0013).
- If `startRunning()` does not leave the session running, `start` throws instead of returning a stream that never yields.

The stream buffers without limit. Audio is never dropped between capture and transcriber.

Mutable capture state is guarded by two locks, one for the session and stream, one for the converter cache. Sample buffers arrive on a private serial queue.

## Alternatives

### AVAudioEngine input node

The usual choice for live audio on Apple platforms, with a tap on the input node. It lost because it records nothing from Bluetooth headsets: the HFP link carries no SCO packets and closes after about three seconds. Selecting a non-default device also means re-pointing the engine's underlying AudioUnit behind the framework's back.

### Always capture in the device format and convert

Simpler setup code, but every dictation would pay a conversion per buffer. Requesting the target format in `audioSettings` removes that step for the common case and keeps the converter as a rarely used fallback.

## Consequences

- Dictation works on Bluetooth headsets when the user picks one.
- The device a user chose is addressed by the same UID everywhere: preference, enumerator, capture.
- A new session per dictation costs some setup time on each press. In exchange no state survives between dictations, and the device is released the moment a dictation ends.
- Code that needs audio must go through `AudioCapturing.start(outputFormat:)` and treat the end of the stream as the end of capture, whatever caused it.
- Format equality in this adapter means the four fields above. Comparing `AVAudioFormat` with `==` reintroduces conversions for identical streams.
