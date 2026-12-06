import Carbon.HIToolbox
import Foundation

// `UserDefaults` is thread-safe but not annotated `Sendable`.
public struct LLMHotkeyPreference: @unchecked Sendable {
    private static let keyCodeKey = "com.mbr.roger.llmHotkey.keyCode"
    private static let thresholdKey = "com.mbr.roger.llmHotkey.holdMilliseconds"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// F13 has no job of its own and, unlike a modifier, emits real key events.
    public static let defaultBinding = HotkeyBinding(
        keyCode: UInt16(kVK_F13),
        holdThreshold: .milliseconds(220),
        replaysShortPress: true
    )

    public var binding: HotkeyBinding {
        guard let stored = defaults.object(forKey: Self.keyCodeKey) as? Int else {
            return Self.defaultBinding
        }
        let milliseconds = defaults.object(forKey: Self.thresholdKey) as? Int
            ?? Int(Self.defaultBinding.holdThreshold.timeInterval * 1000)
        return HotkeyBinding(
            keyCode: UInt16(truncatingIfNeeded: stored),
            holdThreshold: .milliseconds(milliseconds),
            replaysShortPress: HotkeyBinding.needsReplay(keyCode: UInt16(truncatingIfNeeded: stored))
        )
    }

    public func store(_ binding: HotkeyBinding) {
        defaults.set(Int(binding.keyCode), forKey: Self.keyCodeKey)
        defaults.set(Int(binding.holdThreshold.timeInterval * 1000), forKey: Self.thresholdKey)
    }
}
