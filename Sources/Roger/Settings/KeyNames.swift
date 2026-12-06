import Carbon.HIToolbox
import Foundation
import RogerCore

/// A table instead of `UCKeyTranslate`: translating through the keyboard layout
/// yields control codes for Esc, F5 or the arrow keys, not readable characters.
enum KeyNames {
    static func name(of keyCode: UInt16) -> String {
        table[keyCode] ?? layoutName(of: keyCode) ?? "Taste \(keyCode)"
    }

    /// "⌃⌥R", modifiers in the order macOS menus use.
    static func name(of shortcut: ToggleShortcut) -> String {
        var symbols = ""
        if shortcut.modifiers.contains(.control) { symbols += "⌃" }
        if shortcut.modifiers.contains(.option) { symbols += "⌥" }
        if shortcut.modifiers.contains(.shift) { symbols += "⇧" }
        if shortcut.modifiers.contains(.command) { symbols += "⌘" }
        return symbols + name(of: shortcut.keyCode)
    }

    /// Letters and digits are only bindable with a modifier, in the toggle
    /// shortcut. For them the layout is right — on a German keyboard the key
    /// next to T is Z — and they translate to plain characters.
    private static func layoutName(of keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var deadKeyState: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { buffer -> OSStatus in
            guard let layout = buffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else {
                return OSStatus(paramErr)
            }
            return UCKeyTranslate(
                layout,
                keyCode,
                UInt16(kUCKeyActionDisplay),
                0,
                UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit),
                &deadKeyState,
                characters.count,
                &length,
                &characters
            )
        }
        guard status == noErr, length > 0 else { return nil }
        let text = String(utf16CodeUnits: characters, count: length)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        return text.isEmpty ? nil : text
    }

    /// "Esc halten · 220 ms".
    static func description(of binding: HotkeyBinding) -> String {
        let milliseconds = Int(binding.holdThreshold.timeInterval * 1000)
        return "\(name(of: binding.keyCode)) halten · \(milliseconds) ms"
    }

    private static let table: [UInt16: String] = [
        53: "Esc",
        48: "Tab",
        36: "Return",
        49: "Leertaste",
        51: "Rückschritt",
        117: "Entf",
        114: "Hilfe",
        71: "Löschen (Ziffernblock)",
        76: "Enter (Ziffernblock)",

        123: "Pfeil links", 124: "Pfeil rechts", 125: "Pfeil ab", 126: "Pfeil auf",
        115: "Pos1", 119: "Ende", 116: "Bild auf", 121: "Bild ab",

        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18",
        80: "F19", 90: "F20",

        55: "Befehl links", 54: "Befehl rechts",
        56: "Umschalt links", 60: "Umschalt rechts",
        58: "Wahl links", 61: "Wahl rechts",
        59: "Strg links", 62: "Strg rechts",
        57: "Feststelltaste", 63: "Funktionstaste",
    ]
}
