import Testing

@testable import RogerCore

struct ToggleShortcutTests {
    @Test func verlangtMindestensEinenModifier() {
        #expect(throws: ToggleShortcut.Invalid.missingModifier) {
            try ToggleShortcut(keyCode: 96, modifiers: [])
        }
    }

    @Test func lehntEineReineModifierTasteAb() {
        #expect(throws: ToggleShortcut.Invalid.modifierOnly) {
            try ToggleShortcut(keyCode: 59, modifiers: .control)
        }
    }

    @Test func erlaubtBuchstabenMitModifier() throws {
        let shortcut = try ToggleShortcut(keyCode: 15, modifiers: [.control, .option])
        #expect(shortcut.matches(keyCode: 15, modifiers: [.option, .control]))
    }

    @Test func standardIstControlEsc() {
        #expect(ToggleShortcut.controlEsc.keyCode == 53)
        #expect(ToggleShortcut.controlEsc.modifiers == .control)
    }

    @Test func passtNurAufGenauDieseModifier() {
        let shortcut = ToggleShortcut.controlEsc
        #expect(!shortcut.matches(keyCode: 53, modifiers: []))
        #expect(!shortcut.matches(keyCode: 53, modifiers: [.control, .shift]))
        #expect(!shortcut.matches(keyCode: 48, modifiers: .control))
    }
}
