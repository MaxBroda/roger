import AVFAudio

/// `@unchecked Sendable`: the buffer is only read after creation and belongs to
/// the receiver from the `yield` on, as with Apple's `AnalyzerInput`.
public struct AudioChunk: @unchecked Sendable {
    public let buffer: AVAudioPCMBuffer

    public init(_ buffer: AVAudioPCMBuffer) {
        self.buffer = buffer
    }
}
