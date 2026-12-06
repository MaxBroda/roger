import Foundation

/// Menu bar only: no Dock icon or window on launch; the window opens on request.
// `UserDefaults` is thread-safe but not annotated `Sendable`.
public struct MenuBarModePreference: @unchecked Sendable {
    private static let key = "com.mbr.roger.menuBarOnly"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Off by default, so the first launch shows a window.
    public var isMenuBarOnly: Bool {
        defaults.bool(forKey: Self.key)
    }

    public func store(_ isMenuBarOnly: Bool) {
        defaults.set(isMenuBarOnly, forKey: Self.key)
    }
}
