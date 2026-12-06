import Testing

@testable import RogerCore

struct FocusCycleTests {
    private let order = ["suche", "kopf", "liste"]

    @Test func tabGehtZumNaechstenBereich() {
        let cycle = FocusCycle(order: order, available: Set(order))
        #expect(cycle.next(after: "suche") == "kopf")
        #expect(cycle.previous(before: "liste") == "kopf")
    }

    @Test func springtAmEndeZumAnfang() {
        let cycle = FocusCycle(order: order, available: Set(order))
        #expect(cycle.next(after: "liste") == "suche")
        #expect(cycle.previous(before: "suche") == "liste")
    }

    @Test func ueberspringtNichtVerfuegbareBereiche() {
        let cycle = FocusCycle(order: order, available: ["suche", "liste"])
        #expect(cycle.next(after: "suche") == "liste")
        #expect(cycle.previous(before: "liste") == "suche")
    }

    @Test func ohneAktuellenBereichErsterOderLetzter() {
        let cycle = FocusCycle(order: order, available: ["kopf", "liste"])
        #expect(cycle.next(after: nil) == "kopf")
        #expect(cycle.previous(before: nil) == "liste")
        #expect(cycle.first == "kopf")
    }

    @Test func fremderBereichZaehltWieKeiner() {
        let cycle = FocusCycle(order: order, available: Set(order))
        #expect(cycle.next(after: "anderer Tab") == "suche")
    }

    @Test func aktuellerBereichNichtMehrVerfuegbar() {
        let cycle = FocusCycle(order: order, available: ["suche", "liste"])
        #expect(cycle.next(after: "kopf") == "liste")
        #expect(cycle.previous(before: "kopf") == "suche")
    }

    @Test func einzigerBereichBleibt() {
        let cycle = FocusCycle(order: order, available: ["kopf"])
        #expect(cycle.next(after: "kopf") == "kopf")
    }

    @Test func ohneVerfuegbareBereicheNil() {
        let cycle = FocusCycle(order: order, available: [])
        #expect(cycle.next(after: "suche") == nil)
        #expect(cycle.previous(before: nil) == nil)
        #expect(cycle.first == nil)
    }
}
