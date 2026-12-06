/// Whether a media player is playing, not whether the output carries sound:
/// a call or a system alert makes the output run too.
public protocol NowPlayingProbing: Sendable {
    func isPlaying() -> Bool
}
