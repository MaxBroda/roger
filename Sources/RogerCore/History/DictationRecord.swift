import Foundation

public struct DictationRecord: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public let recordedAt: Date
    public let text: String
    /// The transcript before LLM cleanup; `nil` when cleanup did not run.
    public let rawText: String?
    public let corrections: [AppliedCorrection]
    /// `nil` for entries recorded before Roger measured the duration.
    public let duration: TimeInterval?

    public init(
        text: String,
        rawText: String? = nil,
        corrections: [AppliedCorrection] = [],
        duration: TimeInterval? = nil,
        id: UUID = UUID(),
        recordedAt: Date = Date()
    ) {
        self.id = id
        self.recordedAt = recordedAt
        self.text = text
        self.rawText = rawText
        self.corrections = corrections
        self.duration = duration
    }

    /// Anything separated by whitespace — punctuation sticks to its word.
    public var wordCount: Int {
        text.split { $0.isWhitespace || $0.isNewline }.count
    }

    func matches(query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return true }
        return text.lowercased().contains(needle)
            || corrections.contains { $0.from.lowercased().contains(needle) || $0.to.lowercased().contains(needle) }
    }
}

struct WeekTally: Codable, Sendable, Equatable {
    var weekStart: Date
    var words: Int
    var spokenSeconds: TimeInterval

    static let none = WeekTally(weekStart: .distantPast, words: 0, spokenSeconds: 0)
}

struct HistoryArchive: Codable, Sendable {
    var lifetimeWords: Int
    var week: WeekTally?
    var records: [DictationRecord]

    static let empty = HistoryArchive(lifetimeWords: 0, week: .none, records: [])
}
