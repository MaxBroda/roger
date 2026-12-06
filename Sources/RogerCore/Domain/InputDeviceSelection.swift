import Foundation

public enum InputDeviceSelection: Equatable, Sendable {
    /// The macOS default input at the time of recording.
    case automatic

    /// Falls back to the system default on a Mac without a built-in microphone.
    case builtIn

    case explicit(uid: String)

    public static let recommendedDefault: InputDeviceSelection = .builtIn
}
