import Foundation
import os
import Observation

/// Owns the dictionary: holds it in memory, writes it to disk and reads it back
/// when the file changes from outside. On the MainActor, because every change
/// comes from a user action.
@MainActor
@Observable
public final class DictionaryStore {
    public private(set) var dictionary: PhraseDictionary

    /// Kept around because every rule carries a compiled regular expression.
    public private(set) var rules: [RewriteRule]

    /// The context list for recognition hangs off this.
    public var onChange: ((PhraseDictionary) -> Void)?

    public let fileURL: URL

    private let file: JSONFile<[DictionaryEntry]>
    private let now: @Sendable () -> Date
    private var watcher: DirectoryWatcher?
    private var lastWrittenAt: Date?

    public private(set) var fileProblem: StoredFileProblem?

    public init(
        fileURL: URL = AppFiles.dictionary,
        seed: [DictionaryEntry] = DictionarySeed.entries,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.fileURL = fileURL
        self.file = JSONFile(url: fileURL)
        self.now = now

        let entries: [DictionaryEntry]
        var startsFromSeed = false
        switch file.load() {
        case .missing:
            entries = seed
            startsFromSeed = true
        case .readable(let stored):
            entries = stored
        case .unreadable(let error):
            entries = seed
            do {
                let backup = try file.backUp(renaming: true, at: now())
                FileLog.logger.error("Unreadable \(fileURL.path, privacy: .public) moved to \(backup.path, privacy: .public): \(error, privacy: .public)")
                fileProblem = .startedFresh(backup: backup)
                startsFromSeed = true
            } catch let backupError {
                FileLog.logger.error("Unreadable \(fileURL.path, privacy: .public) could not be backed up: \(backupError, privacy: .public)")
                fileProblem = .unreadable
            }
        }
        let initial = PhraseDictionary(entries: entries)
        self.dictionary = initial
        self.rules = initial.rules

        if startsFromSeed { persist() }
        startWatching()
    }

    public func upsert(_ entry: DictionaryEntry) {
        dictionary.upsert(entry)
        commit()
    }

    public func remove(id: UUID) {
        dictionary.remove(id: id)
        commit()
    }

    public func setEnabled(_ isEnabled: Bool, for id: UUID) {
        guard let entry = dictionary.entry(id: id),
              let updated = entry.with(isEnabled: isEnabled)
        else { return }
        upsert(updated)
    }

    public func resetToSeed() {
        dictionary = PhraseDictionary(entries: DictionarySeed.entries)
        commit()
    }

    /// Re-reads the file and discards what was in memory — editing the dictionary
    /// in an editor shows up in the window without a relaunch.
    public func reloadFromDisk() {
        switch file.load() {
        case .missing:
            return
        case .unreadable(let error):
            if fileProblem != .unreadable {
                FileLog.logger.error("Unreadable \(self.fileURL.path, privacy: .public), keeping the last read dictionary: \(error, privacy: .public)")
            }
            fileProblem = .unreadable
        case .readable(let entries):
            if fileProblem == .unreadable { fileProblem = nil }
            let reloaded = PhraseDictionary(entries: entries)
            guard reloaded != dictionary else { return }
            dictionary = reloaded
            rules = reloaded.rules
            onChange?(reloaded)
        }
    }

    public func dismissFileProblem() {
        fileProblem = nil
    }

    private func commit() {
        rules = dictionary.rules
        persist()
        onChange?(dictionary)
    }

    private func persist() {
        var backup: URL?
        if case .unreadable = file.load() {
            do {
                backup = try file.backUp(renaming: false, at: now())
            } catch {
                FileLog.logger.error("Unreadable \(self.fileURL.path, privacy: .public) could not be backed up, not writing: \(error, privacy: .public)")
                fileProblem = .unreadable
                return
            }
        }
        do {
            try file.write(dictionary.entries)
            if let backup {
                FileLog.logger.error("Unreadable \(self.fileURL.path, privacy: .public) copied to \(backup.path, privacy: .public) before writing")
                fileProblem = .savedOver(backup: backup)
            }
        } catch {
            FileLog.logger.error("Writing \(self.fileURL.path, privacy: .public) failed: \(error, privacy: .public)")
            if backup != nil { fileProblem = .unreadable }
        }
        // The watcher reports our own write too — without this mark every change
        // would drag a pointless reload behind it.
        lastWrittenAt = file.modificationDate
    }

    private func startWatching() {
        watcher = DirectoryWatcher(url: fileURL.deletingLastPathComponent()) { [weak self] in
            guard let self else { return }
            let current = self.file.modificationDate
            guard current != self.lastWrittenAt else { return }
            self.lastWrittenAt = current
            self.reloadFromDisk()
        }
    }
}
