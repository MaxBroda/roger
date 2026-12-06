import Foundation
import os
import Observation

/// The dictation log, stored locally only.
@MainActor
@Observable
public final class HistoryStore {
    /// Newest first.
    public private(set) var records: [DictationRecord] = []
    /// Every word ever dictated, including those from evicted entries.
    public private(set) var lifetimeWords: Int = 0

    /// Capped, because the file is rewritten in full after every dictation.
    private let limit: Int

    private static let mondayWeekday = 2

    private let file: JSONFile<HistoryArchive>

    private let now: @Sendable () -> Date

    private var week: WeekTally

    public private(set) var fileProblem: StoredFileProblem?

    public init(
        fileURL: URL = AppFiles.history,
        now: @escaping @Sendable () -> Date = Date.init,
        limit: Int = 500
    ) {
        self.file = JSONFile(url: fileURL)
        self.limit = limit
        self.now = now
        let archive: HistoryArchive
        switch file.load() {
        case .missing:
            archive = .empty
        case .readable(let stored):
            archive = stored
        case .unreadable(let error):
            archive = .empty
            fileProblem = Self.backUpUnreadable(file, at: now(), error: error)
        }
        self.records = archive.records
        self.lifetimeWords = archive.lifetimeWords
        self.week = archive.week ?? Self.tally(ofWeekContaining: now(), in: archive.records)
    }

    convenience init(fileURL: URL, clockAt date: Date, limit: Int = 500) {
        self.init(fileURL: fileURL, now: { date }, limit: limit)
    }

    public var fileURL: URL { file.url }

    @discardableResult
    public func append(_ outcome: DictationOutcome) -> DictationRecord {
        let record = DictationRecord(
            text: outcome.polished.transcript.text,
            rawText: outcome.mode == .llmCleanup ? outcome.raw.text : nil,
            corrections: outcome.polished.corrections,
            duration: outcome.duration,
            recordedAt: now()
        )
        records.insert(record, at: 0)
        if records.count > limit { records.removeLast(records.count - limit) }
        lifetimeWords += record.wordCount
        addToWeek(record, spokenSeconds: outcome.duration, now: record.recordedAt)
        persist()
        return record
    }

    private func addToWeek(_ record: DictationRecord, spokenSeconds: TimeInterval, now: Date) {
        let start = Self.weekStart(containing: now)
        if week.weekStart != start {
            week = WeekTally(weekStart: start, words: 0, spokenSeconds: 0)
        }
        week.words += record.wordCount
        week.spokenSeconds += spokenSeconds
    }

    /// Zero once `now` has left the counted week: the tally is only rewritten by
    /// the next dictation.
    public func timeSavedThisWeek(typingAt speed: TypingSpeed, now: Date = Date()) -> SavedTime {
        guard week.weekStart == Self.weekStart(containing: now) else {
            return SavedTime(words: 0, spokenSeconds: 0, typingAt: speed)
        }
        return SavedTime(words: week.words, spokenSeconds: week.spokenSeconds, typingAt: speed)
    }

    /// Monday, regardless of the region's first weekday.
    public static func weekStart(containing date: Date) -> Date {
        var calendar = Calendar.current
        calendar.firstWeekday = mondayWeekday
        return calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date
    }

    /// Entries without a duration predate its measurement; their speech time is estimated.
    private static func tally(ofWeekContaining now: Date, in records: [DictationRecord]) -> WeekTally {
        let start = weekStart(containing: now)
        let entries = records.filter { weekStart(containing: $0.recordedAt) == start }
        return WeekTally(
            weekStart: start,
            words: entries.reduce(0) { $0 + $1.wordCount },
            spokenSeconds: entries.reduce(0) { $0 + ($1.duration ?? TypingSpeed.spoken.time(forWords: $1.wordCount)) }
        )
    }

    public func search(_ query: String) -> [DictationRecord] {
        records.filter { $0.matches(query: query) }
    }

    public func remove(id: UUID) {
        records.removeAll { $0.id == id }
        persist()
    }

    /// Clears the entries but keeps the totals.
    public func clear() {
        records.removeAll()
        persist()
    }

    public func dismissFileProblem() {
        fileProblem = nil
    }

    private static func backUpUnreadable(_ file: JSONFile<HistoryArchive>, at date: Date, error: any Error) -> StoredFileProblem {
        do {
            let backup = try file.backUp(renaming: true, at: date)
            FileLog.logger.error("Unreadable \(file.url.path, privacy: .public) moved to \(backup.path, privacy: .public): \(error, privacy: .public)")
            return .startedFresh(backup: backup)
        } catch let backupError {
            FileLog.logger.error("Unreadable \(file.url.path, privacy: .public) could not be backed up: \(backupError, privacy: .public)")
            return .unreadable
        }
    }

    private func persist() {
        if case .unreadable(let error) = file.load() {
            fileProblem = Self.backUpUnreadable(file, at: now(), error: error)
            guard fileProblem != .unreadable else { return }
        }
        try? file.write(HistoryArchive(lifetimeWords: lifetimeWords, week: week, records: records))
    }
}
