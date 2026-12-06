public enum HotkeyEvent: Equatable, Sendable {
    case pressBegan
    case pressEnded
    case cancelRequested
}

/// Not `@MainActor`: the tap callback is plain C with no Swift task underneath, and
/// calling an actor-isolated method from it crashes. Implementations stay on main themselves.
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
