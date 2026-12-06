import AVFAudio

public protocol Transcribing: Sendable {
    /// Once at launch: loads models, reserves the locale, settles permissions.
    func prepare() async throws

    func preferredAudioFormat() async -> AVAudioFormat?

    /// Consumes audio until the stream ends. `nil` means nothing usable was spoken.
    func transcribe(_ audio: AsyncStream<AudioChunk>) async throws -> Transcript?
}
