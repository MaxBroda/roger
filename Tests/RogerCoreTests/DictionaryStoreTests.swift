import Foundation
import Testing

@testable import RogerCore

@MainActor
struct DictionaryStoreTests {
    private let folder: URL = {
        let folder = FileManager.default.temporaryDirectory.appending(path: "dictionary-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    private var url: URL { folder.appending(path: "dictionary.json") }

    private let brokenBytes = Data("[ { \"written\" : ".utf8)

    private let seed = [DictionaryEntry(written: "Anthropic")!]

    private func store() -> DictionaryStore {
        DictionaryStore(fileURL: url, seed: seed, now: { Date(timeIntervalSince1970: 1_800_000_000) })
    }

    private func backups() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("dictionary.unreadable-") }
    }

    private func write(_ entries: [DictionaryEntry]) throws {
        try JSONFile<[DictionaryEntry]>(url: url).write(entries)
    }

    private func names(_ backup: URL, in problem: StoredFileProblem?) -> Bool {
        problem?.backup?.lastPathComponent == backup.lastPathComponent
    }

    @Test
    func fehlendeDateiSchreibtDasBeispiel() throws {
        let store = store()

        #expect(store.dictionary.entries.map(\.written) == seed.map(\.written))
        #expect(store.fileProblem == nil)
        #expect(try JSONFile<[DictionaryEntry]>(url: url).load().readableValue?.map(\.written) == seed.map(\.written))
    }

    @Test
    func gültigeDateiWirdGeladenUndNichtNeuGeschrieben() throws {
        let own = [DictionaryEntry(written: "Claude Code")!]
        try write(own)
        let written = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date

        let store = store()

        #expect(store.dictionary.entries.map(\.written) == own.map(\.written))
        #expect(store.fileProblem == nil)
        #expect(try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date == written)
    }

    @Test
    func kaputteDateiBeimStartWirdGesichertUndDasBeispielGenommen() throws {
        try brokenBytes.write(to: url)

        let store = store()
        let backup = try #require(try backups().first)

        #expect(try Data(contentsOf: backup) == brokenBytes)
        #expect(store.dictionary.entries.map(\.written) == seed.map(\.written))
        #expect(names(backup, in: store.fileProblem))
        guard case .startedFresh = store.fileProblem else { Issue.record("expected a fresh start"); return }
        #expect(try JSONFile<[DictionaryEntry]>(url: url).load().readableValue?.map(\.written) == seed.map(\.written))
    }

    @Test
    func dateiDieImBetriebKaputtGehtWirdNichtAngefasst() throws {
        let own = [DictionaryEntry(written: "Claude Code")!]
        try write(own)
        let store = store()

        try brokenBytes.write(to: url)
        store.reloadFromDisk()

        #expect(store.dictionary.entries.map(\.written) == own.map(\.written))
        #expect(store.fileProblem == .unreadable)
        #expect(try Data(contentsOf: url) == brokenBytes)
        #expect(try backups().isEmpty)
    }

    @Test
    func reparierteDateiWirdGeladenUndDerHinweisVerschwindet() throws {
        let store = store()
        try brokenBytes.write(to: url)
        store.reloadFromDisk()

        let fixed = [DictionaryEntry(written: "Claude Code")!]
        try write(fixed)
        store.reloadFromDisk()

        #expect(store.dictionary.entries.map(\.written) == fixed.map(\.written))
        #expect(store.fileProblem == nil)
    }

    @Test
    func ändernBeiKaputterDateiSichertSieVorDemSchreiben() throws {
        let store = store()
        try brokenBytes.write(to: url)
        store.reloadFromDisk()

        store.upsert(DictionaryEntry(written: "Claude Code")!)
        let backup = try #require(try backups().first)

        #expect(try Data(contentsOf: backup) == brokenBytes)
        #expect(names(backup, in: store.fileProblem))
        guard case .savedOver = store.fileProblem else { Issue.record("expected a save over the file"); return }
        #expect(try JSONFile<[DictionaryEntry]>(url: url).load().readableValue?.count == 2)
    }

    @Test
    func ohneMöglichkeitZurSicherungWirdNichtGeschrieben() throws {
        try brokenBytes.write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }

        let store = store()
        store.upsert(DictionaryEntry(written: "Claude Code")!)

        #expect(store.fileProblem == .unreadable)
        #expect(try Data(contentsOf: url) == brokenBytes)
    }

    @Test
    func ausblendenEntferntDenHinweis() throws {
        try brokenBytes.write(to: url)
        let store = store()

        store.dismissFileProblem()

        #expect(store.fileProblem == nil)
    }
}

private extension JSONFileContents {
    var readableValue: Payload? {
        guard case .readable(let payload) = self else { return nil }
        return payload
    }
}
