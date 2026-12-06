import Foundation

public enum DictationState: Equatable, Sendable {
    case idle
    case recording
    case transcribing
    case injecting
    case failed(String)

    public var acceptsNewDictation: Bool { self == .idle }
}
