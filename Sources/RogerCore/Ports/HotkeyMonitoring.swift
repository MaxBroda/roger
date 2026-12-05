public enum HotkeyEvent: Equatable, Sendable {
    case pressBegan
    case pressEnded
    /// Discard the running dictation without injecting.
    case cancelRequested
}

/// Watches the push-to-talk key.
///
/// Deliberately *not* `@MainActor`: the tap callback is plain C without a Swift
/// task underneath, and jumping into an actor-isolated method crashed Roger
/// reproducibly. Implementations keep their state on the main thread themselves.
public protocol HotkeyMonitoring: AnyObject, Sendable {
    func start() throws -> AsyncStream<HotkeyEvent>
    func stop()
    /// While suspended, the key does nothing and every event passes to the app.
    func setSuspended(_ suspended: Bool)
}

/// The toggle shortcut. Also owns the cancel key, which only acts while armed.
public protocol ToggleKeyMonitoring: HotkeyMonitoring {
    func setCancelArmed(_ armed: Bool)
}
