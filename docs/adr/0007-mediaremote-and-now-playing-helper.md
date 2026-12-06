# 0007. Control playback through MediaRemote and probe it through osascript

Status: Accepted

## Context

Roger can pause other apps' playback while the user dictates (see 0008 for when). That needs two things: send pause and play to whatever holds macOS's media controls, and find out whether a player is playing right now.

macOS has no public API for either across apps. `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter` let an app publish its own now-playing state and receive commands; they cannot command or read other apps. The system-wide media controls live in the private `MediaRemote.framework`.

Since macOS 15.4, reading now-playing info through MediaRemote requires an entitlement Apple no longer grants. Called from inside Roger's process, the read returns `nil`. Sending commands is not gated. `/usr/bin/osascript` is Apple-signed and can still read the info from its own process.

A private framework can lose a symbol in any macOS release. Dictation must keep working if it does.

## Decision

`MediaRemotePlayback` (`Sources/RogerCore/Adapters/MediaRemotePlayback.swift`) implements `MediaPlaybackControlling`:

- It loads `MediaRemote.framework` with `dlopen` on first use and looks up `MRMediaRemoteSendCommand` with `dlsym`. Load is attempted once. If the framework or symbol is missing, it logs and the feature stays off; nothing throws.
- Commands are `0` (play) and `1` (pause). A `true` return means macOS accepted the command, not that an app acted on it. Apps that never registered with the media controls ignore it.

`NowPlayingMonitor` (`Sources/RogerCore/Adapters/NowPlayingMonitor.swift`) implements `NowPlayingProbing`:

- It runs `osascript -l JavaScript` on the bundled `Resources/now-playing.js`. The script loads MediaRemote, reads `MRNowPlayingRequest.localNowPlayingItem`, and reports `{"playing": true}` when the playback rate is above zero.
- JXA writes `console.log` to stderr; the value of the script's last expression goes to stdout, so the script ends in a bare `JSON.stringify(...)`.
- Only the last line of stdout is parsed, so output a future macOS writes ahead of it does not break the probe.
- The call times out after 0.3 seconds.
- The probe answers whether a media player is playing, not whether the output device carries sound. A call, a system alert or the tail of a paused stream would make the device answer yes.

The probe fails closed. A missing script, a launch failure, a non-zero exit, a timeout or unparsable output all mean "nothing is playing". A wrong "playing" makes Roger pause and later resume, which starts music nobody had going. A wrong "not playing" at worst leaves something audible during a dictation, which is silent and recoverable.

The subprocess sits behind the internal `NowPlayingScriptRunning` protocol, so tests cover the parsing and every failure mode without spawning `osascript`. Every runner failure surfaces as `nil`, which is all the monitor can observe.

`MediaRemotePlayback` is `@unchecked Sendable`. Its mutable state (the loaded function pointer, the load flag, whether Roger paused, the route before the pause, the session epoch, the quit flag) is guarded by one `NSLock`. Commands run on a private serial queue (see 0008 for why the order matters).

## Alternatives

### Public MediaPlayer APIs

`MPNowPlayingInfoCenter` and `MPRemoteCommandCenter` only cover Roger's own playback. They cannot pause another app.

### Read now-playing info in-process through MediaRemote

The same framework Roger already loads, without a process spawn. Since macOS 15.4 it returns `nil` for an app without the entitlement.

### Fail open when the probe fails

Treating a failed probe as "playing" pauses more reliably, but leads to resuming playback the user never started. Failing closed was chosen.

## Consequences

- The feature depends on private API. Every call is optional and degrades to "do nothing"; dictation never depends on it.
- The probe costs a process spawn of up to about 0.3 seconds. 0008 keeps it off the common path and warms it up at launch.
- `now-playing.js` must be copied into the app bundle. Without it the probe always answers "not playing", and pausing then only works when the default output device is running.
- A macOS update can break the script or the symbol. The failure mode is music that is not paused, never music that starts on its own.
- Any new mutable field in `MediaRemotePlayback` must be read and written under `lock`, or the `@unchecked Sendable` claim is false.
