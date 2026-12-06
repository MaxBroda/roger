import Foundation

/// What dictating saved over typing the same words.
public struct SavedTime: Equatable, Sendable {
    public let seconds: TimeInterval

    /// Clamped at zero: speaking slower than typing gains nothing but loses nothing.
    public init(words: Int, spokenSeconds: TimeInterval, typingAt speed: TypingSpeed) {
        self.seconds = max(0, speed.time(forWords: words) - spokenSeconds)
    }

    private static let nothingMeasuredLabel = "—"

    public var label: String {
        let minutes = Int(seconds / 60)
        guard minutes > 0 else { return seconds < 1 ? Self.nothingMeasuredLabel : "< 1min" }
        guard minutes >= 60 else { return "\(minutes)min" }
        return "\(minutes / 60):\(String(format: "%02d", minutes % 60))h"
    }
}
