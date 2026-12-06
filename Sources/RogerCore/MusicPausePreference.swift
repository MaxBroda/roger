import Foundation

// `UserDefaults` is thread-safe but not annotated `Sendable`.
public struct MusicPausePreference: @unchecked Sendable {
    private static let key = "com.mbr.roger.pausesMusicWhileDictating"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Off by default: Roger does not reach into other apps' playback unasked.
    public var pausesMusic: Bool {
        defaults.bool(forKey: Self.key)
    }

    public func store(_ pausesMusic: Bool) {
        defaults.set(pausesMusic, forKey: Self.key)
    }
}
