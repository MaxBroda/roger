import Foundation
import Testing

@testable import RogerCore

// CI runners are several times slower than a Mac: each test takes the fastest of
// several runs, and the budget only catches order-of-magnitude regressions.
struct TextCorrectorPerformanceTests {
    private static let budget = Duration.milliseconds(500)

    private static func corrector() -> TextCorrector {
        TextCorrector(rules: PhraseDictionary(entries: DictionarySeed.entries).rules)
    }

    private static func longDictation(repeats: Int = 12) -> String {
        String(
            repeating: "Ich starte cloud code und mache einen kommit im Repository, dann ein pull rikwest. ",
            count: repeats
        )
    }

    private static func fastestRun(of corrector: TextCorrector, on text: String) -> Duration {
        var fastest: Duration?
        for _ in 0..<5 {
            let start = ContinuousClock.now
            _ = corrector.apply(to: text)
            let elapsed = ContinuousClock.now - start
            fastest = fastest.map { min($0, elapsed) } ?? elapsed
        }
        return fastest!
    }

    private static func seconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) * 1e-18
    }

    @Test func bleibtUnterEinerHalbenSekundeProDiktat() {
        let elapsed = Self.fastestRun(of: Self.corrector(), on: Self.longDictation())

        #expect(elapsed < Self.budget)
    }

    // Linear growth is 4×, quadratic 16×; the limit sits between, clear of runner noise.
    @Test func waechstNichtQuadratischMitDerTextlaenge() {
        let corrector = Self.corrector()
        let short = Self.fastestRun(of: corrector, on: Self.longDictation())
        let long = Self.fastestRun(of: corrector, on: Self.longDictation(repeats: 48))

        let ratio = Self.seconds(long) / Self.seconds(short)
        #expect(ratio < 8, "4× the text took \(ratio)× the time")
    }
}
