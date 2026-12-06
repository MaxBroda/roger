import Foundation

/// A non-empty, trimmed dictation text. `nil` from the initialiser means nothing
/// was spoken, not an error.
public struct Transcript: Equatable, Sendable, CustomStringConvertible {
    public let text: String

    public init?(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        self.text = trimmed
    }

    /// Keeps the old text if the new one is empty.
    public func replacingText(_ newText: String) -> Transcript {
        Transcript(newText) ?? self
    }

    public var description: String { text }
}
