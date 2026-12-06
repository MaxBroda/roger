import Foundation
import Testing

@testable import RogerCore

@MainActor
struct HistoryStoreTests {
    // Built from `Calendar.current` like the store, not from fixed UTC strings,
    // so the week boundary does not move with the machine's time zone.
    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        return calendar
    }

    private var fridayNoon: Date {
        DateComponents(calendar: calendar, year: 2026, month: 9, day: 18, hour: 12).date!
    }

    private var monday: Date { calendar.dateInterval(of: .weekOfYear, for: fridayNoon)!.start }
    private var wednesday: Date { monday.addingTimeInterval(2 * 24 * 3600 + 10 * 3600) }
    private var lastSunday: Date { monday.addingTimeInterval(-3600) }
    private var nextMonday: Date { monday.addingTimeInterval(7 * 24 * 3600) }

    private let tenWords = "eins zwei drei vier fünf sechs sieben acht neun zehn"

    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "history-\(UUID().uuidString).json")
    }

    private func archive(_ entries: [(at: Date, duration: TimeInterval?)]) -> String {
        let formatter = ISO8601DateFormatter()
        let records = entries.map { entry in
            """
            {
              "corrections" : [],
              \(entry.duration.map { "\"duration\" : \($0)," } ?? "")
              "id" : "\(UUID().uuidString)",
              "recordedAt" : "\(formatter.string(from: entry.at))",
              "text" : "\(tenWords)"
            }
            """
        }
        return "{ \"lifetimeWords\" : 40, \"records\" : [\(records.joined(separator: ","))] }"
    }

    private func store(_ entries: [(at: Date, duration: TimeInterval?)]) throws -> HistoryStore {
        let url = temporaryFile()
        try Data(archive(entries).utf8).write(to: url)
        return HistoryStore(fileURL: url, clockAt: fridayNoon)
    }

    private func outcome(_ text: String, duration: TimeInterval) -> DictationOutcome {
        DictationOutcome(
            raw: Transcript(text)!,
            polished: FormattingResult(transcript: Transcript(text)!),
            mode: .standard,
            duration: duration
        )
    }

    private func saving(_ store: HistoryStore, at date: Date? = nil) -> TimeInterval {
        store.timeSavedThisWeek(typingAt: .default, now: date ?? fridayNoon).seconds
    }

    @Test
    func lädtEinträgeAusDerZeitVorDerZeitmessung() throws {
        let store = try store([(at: wednesday, duration: nil)])

        #expect(store.records.count == 1)
        #expect(store.lifetimeWords == 40)
        #expect(store.records.first?.duration == nil)
    }

    @Test
    func zähltNurDieDiktateDerLaufendenWoche() throws {
        let store = try store([
            (at: wednesday, duration: 5),
            (at: monday.addingTimeInterval(-6 * 24 * 3600), duration: 5),
        ])

        // Ten words at 40 WPM are 15 s of typing, 5 s of it spoken.
        #expect(abs(saving(store) - 10) < 0.001)
    }

    @Test
    func nimmtDenMontagDieserWocheMitUndDenSonntagDavorNicht() throws {
        let store = try store([
            (at: monday, duration: 5),
            (at: lastSunday, duration: 5),
        ])

        #expect(abs(saving(store) - 10) < 0.001)
    }

    @Test
    func schätztDieSprechzeitFürEinträgeOhneMessung() throws {
        let store = try store([
            (at: wednesday, duration: nil),
            (at: wednesday, duration: 5),
        ])

        // 20 words at 40 WPM are 30 s of typing.
        #expect(abs(saving(store) - (30 - 5 - TypingSpeed.spoken.time(forWords: 10))) < 0.001)
    }

    @Test
    func ziehtDerMessungDieSchätzungNichtVor() throws {
        let store = try store([(at: wednesday, duration: 5)])

        #expect(abs(saving(store) - 10) < 0.001)
    }

    @Test
    func zeigtOhneDiktateDieserWocheNichts() throws {
        let store = try store([(at: lastSunday, duration: 5)])

        #expect(store.timeSavedThisWeek(typingAt: .default, now: fridayNoon).label == "—")
    }

    @Test
    func eineHöhereTippgeschwindigkeitSenktDieErsparnisRückwirkend() throws {
        let store = try store([(at: wednesday, duration: 5)])

        let fast = store.timeSavedThisWeek(typingAt: TypingSpeed(wordsPerMinute: 80), now: fridayNoon)

        #expect(saving(store) > fast.seconds)
        // Ten words at 80 WPM are 7.5 s of typing, 5 s of it spoken.
        #expect(abs(fast.seconds - 2.5) < 0.001)
    }

    @Test
    func überlebtDasVerdrängenAlterEinträgeDerselbenWoche() {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        // Small cap: every append rewrites the whole file, and hundreds of appends
        // starve the other @MainActor suites.
        let store = HistoryStore(fileURL: url, clockAt: fridayNoon, limit: 5)

        for _ in 1...8 { store.append(outcome("drei kleine Wörter", duration: 1)) }

        #expect(store.records.count == 5)
        // 24 words are 36 s of typing, 8 s spoken.
        #expect(abs(saving(store) - (36 - 8)) < 0.001)
    }

    @Test
    func fälltZumWochenwechselAufNullZurückAuchOhneNeuesDiktat() throws {
        let store = try store([(at: wednesday, duration: 5)])

        #expect(abs(saving(store) - 10) < 0.001)
        #expect(store.timeSavedThisWeek(typingAt: .default, now: nextMonday).label == "—")
    }

    @Test
    func beginntInDerNeuenWocheBeiNull() {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = HistoryStore(fileURL: url, clockAt: fridayNoon)
        store.append(outcome("drei kleine Wörter", duration: 1))

        let reopened = HistoryStore(fileURL: url, clockAt: nextMonday)

        #expect(reopened.timeSavedThisWeek(typingAt: .default, now: nextMonday).label == "—")
        #expect(reopened.lifetimeWords == 3)
    }

    @Test
    func buchtEinDiktatNachDemWochenwechselInDieNeueWoche() {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let clock = MovingClock(fridayNoon)
        let store = HistoryStore(fileURL: url, now: { clock.now })

        store.append(outcome(tenWords, duration: 5))
        #expect(abs(saving(store) - (15 - 5)) < 0.001)

        clock.now = nextMonday
        store.append(outcome("drei kleine Wörter", duration: 1))

        // Three words are 4.5 s of typing, 1 s spoken.
        #expect(saving(store) == 0)
        #expect(abs(saving(store, at: nextMonday) - (4.5 - 1)) < 0.001)
    }

    @Test
    func schreibtDieGemesseneDauerInDenEintrag() {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = HistoryStore(fileURL: url, clockAt: fridayNoon)

        store.append(outcome("drei kleine Wörter", duration: 4.5))

        #expect(store.records.first?.duration == 4.5)
        #expect(store.lifetimeWords == 3)
        #expect(HistoryStore(fileURL: url, clockAt: fridayNoon).records.first?.duration == 4.5)
    }

    private func backups(next url: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: url.deletingLastPathComponent(), includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix(url.deletingPathExtension().lastPathComponent + ".unreadable-") }
    }

    @Test
    func fehlendeDateiStartetLeerOhneZuSchreiben() {
        let url = temporaryFile()
        let store = HistoryStore(fileURL: url, clockAt: fridayNoon)

        #expect(store.records.isEmpty)
        #expect(store.fileProblem == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test
    func gültigeDateiZeigtKeinenHinweis() throws {
        let store = try store([(at: wednesday, duration: 5)])

        #expect(store.records.count == 1)
        #expect(store.fileProblem == nil)
    }

    @Test
    func kaputteDateiWirdGesichertUndLeerBegonnen() throws {
        let url = temporaryFile()
        let broken = Data("{ \"records\" : [".utf8)
        try broken.write(to: url)

        let store = HistoryStore(fileURL: url, clockAt: fridayNoon)
        let backup = try #require(try backups(next: url).first)

        #expect(store.records.isEmpty)
        guard case .startedFresh(let reported) = store.fileProblem else { Issue.record("expected a backup"); return }
        #expect(reported.lastPathComponent == backup.lastPathComponent)
        #expect(try Data(contentsOf: backup) == broken)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test
    func diktierenNachDerSicherungLässtSieUnberührt() throws {
        let url = temporaryFile()
        let broken = Data("{ \"records\" : [".utf8)
        try broken.write(to: url)
        let store = HistoryStore(fileURL: url, clockAt: fridayNoon)

        store.append(outcome(tenWords, duration: 5))
        let backup = try #require(try backups(next: url).first)

        #expect(try Data(contentsOf: backup) == broken)
        #expect(HistoryStore(fileURL: url, clockAt: fridayNoon).records.count == 1)
    }

    @Test
    func ausblendenOhneSicherungÜberschreibtDieDateiNicht() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "history-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "history.json")
        let broken = Data("{ \"records\" : [".utf8)
        try broken.write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        let store = HistoryStore(fileURL: url, clockAt: fridayNoon)
        #expect(store.fileProblem == .unreadable)

        store.dismissFileProblem()
        store.append(outcome(tenWords, duration: 5))
        #expect(try Data(contentsOf: url) == broken)

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        store.append(outcome(tenWords, duration: 5))
        let backup = try #require(try backups(next: url).first)

        #expect(try Data(contentsOf: backup) == broken)
        #expect(store.fileProblem?.backup?.lastPathComponent == backup.lastPathComponent)
        #expect(HistoryStore(fileURL: url, clockAt: fridayNoon).records.count == 2)
    }

    @Test
    func ausblendenEntferntDenHinweis() throws {
        let url = temporaryFile()
        try Data("kaputt".utf8).write(to: url)
        let store = HistoryStore(fileURL: url, clockAt: fridayNoon)

        store.dismissFileProblem()

        #expect(store.fileProblem == nil)
    }

}

// `@unchecked Sendable`: only touched on the MainActor the store runs on.
private final class MovingClock: @unchecked Sendable {
    var now: Date

    init(_ now: Date) {
        self.now = now
    }
}
