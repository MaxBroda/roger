# Architecture decision records

One file per decision: context, the decision, the alternatives and why they lost, and the consequences. New records copy [0000-template.md](0000-template.md) and take the next number. Code does not reference them.

- [0001. Keep dictation logic behind ports, with adapters at the edge](0001-ports-and-adapters.md)
- [0002. Keep dictation state on the MainActor and the event tap free of Swift concurrency](0002-threading-model.md)
- [0003. Hold keys with replay, a toggle shortcut with a modifier, one session for all](0003-hold-and-toggle-keys.md)
- [0004. Run the main window's keyboard focus ourselves](0004-own-keyboard-focus-handling.md)
- [0005. Capture the microphone with AVCaptureSession](0005-audio-capture-with-avcapturesession.md)
- [0006. Never dictate on a Bluetooth microphone implicitly](0006-bluetooth-hfp-handling.md)
- [0007. Control playback through MediaRemote and probe it through osascript](0007-mediaremote-and-now-playing-helper.md)
- [0008. Pause music only when something plays, and resume only what Roger paused](0008-when-to-pause-music.md)
- [0009. Insert text through the pasteboard and a synthetic Cmd-V](0009-text-injection-via-pasteboard.md)
- [0010. Store history and dictionary as JSON files in Application Support](0010-history-storage-format.md)
- [0011. Dictionary as biasing plus correction, with warnings instead of a veto](0011-dictionary-risk-model.md)
- [0012. Build windows when needed and drop them when they close](0012-disposable-windows.md)
- [0013. Tear down, report and retry a failed dictation stack](0013-stack-failure-recovery.md)
- [0014. Measure saved time against the time the key is held](0014-saved-time-measurement.md)
