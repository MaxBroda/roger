import Foundation

/// How the running dictation was started — which decides what may end it.
/// Independent of ``DictationMode``, which only picks the formatter.
public enum DictationTrigger: Sendable, Equatable {
    /// A push-to-talk key: ends on its own release.
    case hold
    /// The toggle shortcut: ends on the next press, Esc or × cancel it.
    case toggle
    /// The window button or ⌘R.
    case button
}

/// Ceilings so no state can hang — without them any backend stall is final and
/// only a relaunch brings Roger back.
public struct DictationLimits: Sendable {
    /// Not applied to a toggle recording: it runs until the user ends it.
    public var recording: Duration
    public var finishing: Duration

    public init(recording: Duration, finishing: Duration) {
        self.recording = recording
        self.finishing = finishing
    }

    public static let `default` = DictationLimits(recording: .seconds(300), finishing: .seconds(30))
}
