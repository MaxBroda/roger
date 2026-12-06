import Testing

@testable import RogerCore

struct ToggleKeyStateMachineTests {
    private let esc: UInt16 = 53

    private func down(
        _ keyCode: UInt16,
        _ modifiers: HotkeyModifiers = [],
        repeat isAutorepeat: Bool = false,
        synthetic: Bool = false
    ) -> ToggleKeyStateMachine.Input {
        .keyDown(keyCode: keyCode, modifiers: modifiers, isAutorepeat: isAutorepeat, isSynthetic: synthetic)
    }

    @Test func meldetDenShortcutGenauEinmalUndSchlucktIhn() {
        var machine = ToggleKeyStateMachine(shortcut: .controlEsc)

        #expect(machine.handle(down(esc, .control)) == .swallow([.emit(.pressBegan)]))
        #expect(machine.handle(down(esc, .control, repeat: true)) == .swallow([]))
        #expect(machine.handle(.keyUp(keyCode: esc)) == .swallow([]))
    }

    @Test func schlucktDasKeyUpAuchWennControlZuerstLosgelassenWird() {
        var machine = ToggleKeyStateMachine(shortcut: .controlEsc)
        _ = machine.handle(down(esc, .control))

        // Control is up; the repeat and the release arrive without a modifier.
        #expect(machine.handle(down(esc, [], repeat: true)) == .swallow([]))
        #expect(machine.handle(.keyUp(keyCode: esc)) == .swallow([]))
        #expect(machine.swallowedKeys.isEmpty)
    }

    @Test func lässtEscOhneScharfeAbbruchtasteDurch() {
        var machine = ToggleKeyStateMachine(shortcut: .controlEsc)
        #expect(machine.handle(down(esc)) == .pass)
        #expect(machine.handle(.keyUp(keyCode: esc)) == .pass)
    }

    @Test func escBrichtImScharfenZustandAb() {
        var machine = ToggleKeyStateMachine(shortcut: .controlEsc)
        machine.setCancelArmed(true)

        #expect(machine.handle(down(esc)) == .swallow([.emit(.cancelRequested)]))
        #expect(machine.handle(.keyUp(keyCode: esc)) == .swallow([]))
    }

    /// The cancelling Esc must not turn into a push-to-talk press or a second
    /// cancel: the session disarms right after the first, and every repeat and
    /// the release stay swallowed.
    @Test func gehaltenesEscBrichtEinmalAbUndBleibtGeschluckt() {
        var machine = ToggleKeyStateMachine(shortcut: .controlEsc)
        machine.setCancelArmed(true)

        #expect(machine.handle(down(esc)) == .swallow([.emit(.cancelRequested)]))
        machine.setCancelArmed(false)
        for _ in 0..<5 {
            #expect(machine.handle(down(esc, repeat: true)) == .swallow([]))
        }
        #expect(machine.handle(.keyUp(keyCode: esc)) == .swallow([]))

        // The next Esc is an ordinary one again.
        #expect(machine.handle(down(esc)) == .pass)
    }

    @Test func escMitModifierBrichtNieAb() {
        var machine = ToggleKeyStateMachine(shortcut: .controlEsc)
        machine.setCancelArmed(true)
        #expect(machine.handle(down(esc, .shift)) == .pass)
        #expect(machine.handle(down(esc, .option)) == .pass)
    }

    @Test func controlEscBeendetStattAbzubrechen() {
        var machine = ToggleKeyStateMachine(shortcut: .controlEsc)
        machine.setCancelArmed(true)
        #expect(machine.handle(down(esc, .control)) == .swallow([.emit(.pressBegan)]))
    }

    @Test func lässtImPausiertenZustandAllesDurch() {
        var machine = ToggleKeyStateMachine(shortcut: .controlEsc)
        machine.setCancelArmed(true)
        machine.setSuspended(true)
        #expect(machine.handle(down(esc, .control)) == .pass)
        #expect(machine.handle(down(esc)) == .pass)
        #expect(machine.handle(.keyUp(keyCode: esc)) == .pass)
    }

    @Test func bleibtNachDemNeustartDesTapsPausiert() {
        var machine = ToggleKeyStateMachine(shortcut: .controlEsc)
        machine.setSuspended(true)
        machine.reset()
        #expect(machine.handle(down(esc, .control)) == .pass)
    }

    @Test func lässtSynthetischeUndFremdeTastenDurch() {
        var machine = ToggleKeyStateMachine(shortcut: .controlEsc)
        machine.setCancelArmed(true)
        #expect(machine.handle(down(esc, synthetic: true)) == .pass)
        #expect(machine.handle(down(40, .control)) == .pass)
    }

    @Test func vergisstGeschluckteTastenWennDerTapAusfällt() {
        var machine = ToggleKeyStateMachine(shortcut: .controlEsc)
        _ = machine.handle(down(esc, .control))

        let disabled = machine.handle(.tapDisabled)
        #expect(disabled.effects == [.reEnableTap])
        #expect(machine.swallowedKeys.isEmpty)
        #expect(machine.handle(.keyUp(keyCode: esc)) == .pass)
    }

    @Test func hörtNachDemUmbindenAufDenNeuenShortcut() throws {
        var machine = ToggleKeyStateMachine(shortcut: .controlEsc)
        machine.rebind(to: try ToggleShortcut(keyCode: 15, modifiers: [.control, .option]))

        #expect(machine.handle(down(esc, .control)) == .pass)
        #expect(machine.handle(down(15, [.control, .option])) == .swallow([.emit(.pressBegan)]))
    }
}
