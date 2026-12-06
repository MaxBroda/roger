import Foundation

public enum DictationMode: Sendable, Equatable {
    case standard
    case llmCleanup
}

public struct DictationOutcome: Sendable {
    public let raw: Transcript
    public let polished: FormattingResult
    public let mode: DictationMode
    /// How long the key was held, without transcription and formatting.
    public let duration: TimeInterval

    public init(
        raw: Transcript,
        polished: FormattingResult,
        mode: DictationMode,
        duration: TimeInterval
    ) {
        self.raw = raw
        self.polished = polished
        self.mode = mode
        self.duration = duration
    }
}
