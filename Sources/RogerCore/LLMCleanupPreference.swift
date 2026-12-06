import Foundation

// `UserDefaults` is thread-safe but not annotated `Sendable`.
public struct LLMCleanupPreference: @unchecked Sendable {
    private static let key = "com.mbr.roger.llmCleanupEnabled"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Off by default: an experimental pass is not turned on unasked.
    public var isEnabled: Bool {
        defaults.bool(forKey: Self.key)
    }

    public func store(_ isEnabled: Bool) {
        defaults.set(isEnabled, forKey: Self.key)
    }
}
