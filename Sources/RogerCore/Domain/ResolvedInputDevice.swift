/// What Roger records from, and whether the user asked for it: an unseen
/// substitution is how a dictation lands on the headset the setting avoids.
public struct ResolvedInputDevice: Equatable, Sendable {
    public let device: InputDevice
    /// ``device`` stands in for a missing pin; the stored preference is untouched.
    public let isSubstitute: Bool

    public init(device: InputDevice, isSubstitute: Bool) {
        self.device = device
        self.isSubstitute = isSubstitute
    }
}
