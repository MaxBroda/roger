/// Playback of other apps. Every call returns at once and takes effect in call
/// order: a resume that overtakes its pause would leave the music down for good.
public protocol MediaPlaybackControlling: Sendable {
    func warmUp()
    /// Doing nothing is a valid outcome: the user may not want it, or nothing plays.
    /// The task ends once the pause is sent or skipped.
    @discardableResult func pauseForDictation() -> Task<Void, Never>
    /// Resumes only what ``pauseForDictation()`` paused; safe to repeat or call unpaired.
    /// `waitingForRoute: false` (quit) skips the Bluetooth route wait and blocks until done.
    func resumeAfterDictation(waitingForRoute: Bool)
}
