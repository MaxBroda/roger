import Foundation
import Testing

@testable import RogerCore

struct JSONFileTests {
    private let folder: URL = {
        let folder = FileManager.default.temporaryDirectory.appending(path: "jsonfile-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    private var file: JSONFile<[String]> { JSONFile(url: folder.appending(path: "data.json")) }

    private let brokenBytes = Data("[\"eins\",".utf8)

    private func backupName(_ url: URL) -> String { url.lastPathComponent }

    @Test
    func fehlendeDateiIstMissing() {
        guard case .missing = file.load() else { Issue.record("expected missing"); return }
    }

    @Test
    func gültigeDateiIstReadable() throws {
        try file.write(["eins", "zwei"])
        guard case .readable(let payload) = file.load() else { Issue.record("expected readable"); return }
        #expect(payload == ["eins", "zwei"])
    }

    @Test
    func kaputteDateiIstUnreadable() throws {
        try brokenBytes.write(to: file.url)
        guard case .unreadable = file.load() else { Issue.record("expected unreadable"); return }
    }

    @Test
    func umbenennenBehältDieBytesUndEntferntDasOriginal() throws {
        try brokenBytes.write(to: file.url)
        let backup = try file.backUp(renaming: true, at: Date())

        #expect(try Data(contentsOf: backup) == brokenBytes)
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
        #expect(backupName(backup).wholeMatch(of: /data\.unreadable-\d{4}-\d{2}-\d{2}-\d{6}\.json/) != nil)
    }

    @Test
    func kopierenBehältDasOriginal() throws {
        try brokenBytes.write(to: file.url)
        let backup = try file.backUp(renaming: false, at: Date())

        #expect(try Data(contentsOf: backup) == brokenBytes)
        #expect(try Data(contentsOf: file.url) == brokenBytes)
    }

    @Test
    func zweiteSicherungInDerselbenSekundeBekommtEinSuffix() throws {
        try brokenBytes.write(to: file.url)
        let date = Date()
        let first = try file.backUp(renaming: false, at: date)
        let second = try file.backUp(renaming: false, at: date)

        #expect(first != second)
        #expect(backupName(second).hasSuffix("-2.json"))
    }
}
