import Foundation

public struct TypingSpeed: Equatable, Sendable {
    /// Clamped, not rejected: values come back from `UserDefaults`, and zero would divide by zero.
    public static let range = 20...200

    public static let `default` = TypingSpeed(wordsPerMinute: 40)

    /// Estimated speech rate for history entries recorded without a duration.
    public static let spoken = TypingSpeed(wordsPerMinute: 130)

    public let wordsPerMinute: Int

    public init(wordsPerMinute: Int) {
        self.wordsPerMinute = min(max(wordsPerMinute, Self.range.lowerBound), Self.range.upperBound)
    }

    public func time(forWords words: Int) -> TimeInterval {
        TimeInterval(words) / TimeInterval(wordsPerMinute) * 60
    }
}
