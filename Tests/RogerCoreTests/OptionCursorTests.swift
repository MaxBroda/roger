import Testing

@testable import RogerCore

struct OptionCursorTests {
    private typealias Entry = OptionCursor<String>.Entry

    @Test func startetAufDerErstenAktivenOption() {
        let cursor = OptionCursor([Entry("−", isEnabled: false), Entry("+")])
        #expect(cursor.current == "+")
    }

    @Test func ohneAktiveOptionKeinCursor() {
        #expect(OptionCursor<String>([]).current == nil)
        #expect(OptionCursor([Entry("a", isEnabled: false)]).current == nil)
    }

    @Test func bewegtSichUndUeberspringtDeaktivierte() {
        let cursor = OptionCursor([Entry("a"), Entry("b", isEnabled: false), Entry("c")])
        #expect(cursor.moved(1).current == "c")
        #expect(cursor.moved(1).moved(-1).current == "a")
    }

    @Test func bleibtAnDenEndenStehen() {
        let cursor = OptionCursor([Entry("a"), Entry("b"), Entry("c", isEnabled: false)])
        #expect(cursor.moved(-1).current == "a")
        #expect(cursor.moved(1).moved(1).current == "b")
        #expect(cursor.moved(5).current == "b")
    }

    @Test func behaeltDieOptionWennSieBleibt() {
        let cursor = OptionCursor([Entry("a"), Entry("b"), Entry("c")]).moved(1)
        let reconciled = cursor.reconciled(with: [Entry("x"), Entry("a"), Entry("b")])
        #expect(reconciled.current == "b")
    }

    @Test func springtZurNaechstenWennDieOptionVerschwindet() {
        let cursor = OptionCursor([Entry("a"), Entry("b"), Entry("c"), Entry("d")]).moved(2)
        let reconciled = cursor.reconciled(with: [Entry("a"), Entry("b"), Entry("d")])
        #expect(reconciled.current == "d")
    }

    @Test func springtWeiterWennDieOptionDeaktiviertWird() {
        let cursor = OptionCursor([Entry("Aufnahme"), Entry("Stopp", isEnabled: false)])
        let reconciled = cursor.reconciled(with: [Entry("Aufnahme", isEnabled: false), Entry("Stopp")])
        #expect(reconciled.current == "Stopp")
    }

    @Test func letzteOptionVerschwindetCursorRuecktNachVorn() {
        let cursor = OptionCursor([Entry("a"), Entry("b"), Entry("c")]).moved(2)
        #expect(cursor.reconciled(with: [Entry("a"), Entry("b")]).current == "b")
    }

    @Test func alleOptionenWegKeinCursor() {
        let cursor = OptionCursor([Entry("a")])
        #expect(cursor.reconciled(with: []).current == nil)
    }
}
