import Foundation
import os

/// `~/Library/Application Support/Roger/` rather than `UserDefaults`: the
/// dictionary should be editable in a text editor, and defaults get cached —
/// values changed from outside would arrive unreliably.
public enum AppFiles {
    public static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? URL(fileURLWithPath: NSHomeDirectory()).appending(path: "Library/Application Support")
        let directory = base.appending(path: "Roger", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    public static var dictionary: URL { directory.appending(path: "dictionary.json") }
    public static var history: URL { directory.appending(path: "history.json") }
}

/// A JSON file a human may touch: indented, sorted keys, ISO dates. The sorting
/// also keeps `git diff` quiet.
public struct JSONFile<Payload: Codable & Sendable>: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    public func load() -> JSONFileContents<Payload> {
        guard FileManager.default.fileExists(atPath: url.path) else { return .missing }
        do {
            return .readable(try Self.decoder.decode(Payload.self, from: Data(contentsOf: url)))
        } catch {
            return .unreadable(error)
        }
    }

    public func backUp(renaming: Bool, at date: Date) throws -> URL {
        let backup = freeBackupURL(at: date)
        if renaming {
            try FileManager.default.moveItem(at: url, to: backup)
        } else {
            try FileManager.default.copyItem(at: url, to: backup)
        }
        return backup
    }

    private func freeBackupURL(at date: Date) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let stem = "\(url.deletingPathExtension().lastPathComponent).unreadable-\(formatter.string(from: date))"
        let folder = url.deletingLastPathComponent()
        var candidate = folder.appending(path: "\(stem).json")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appending(path: "\(stem)-\(counter).json")
            counter += 1
        }
        return candidate
    }

    public func write(_ payload: Payload) throws {
        try Self.encoder.encode(payload).write(to: url, options: .atomic)
    }

    /// Tells whether a watcher notification concerns us at all.
    public var modificationDate: Date? {
        try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
    }
}

public enum JSONFileContents<Payload> {
    case missing
    case readable(Payload)
    case unreadable(any Error)
}

public enum StoredFileProblem: Equatable, Sendable {
    case startedFresh(backup: URL)
    case savedOver(backup: URL)
    case unreadable

    public var backup: URL? {
        switch self {
        case .startedFresh(let backup), .savedOver(let backup): backup
        case .unreadable: nil
        }
    }
}

enum FileLog {
    static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.mbr.roger", category: "files")
}
