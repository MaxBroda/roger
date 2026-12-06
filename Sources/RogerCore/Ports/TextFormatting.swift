/// The result carries the trace of its changes, so the log shows whether the dictionary fired.
public protocol TextFormatting: Sendable {
    func format(_ transcript: Transcript) async throws -> FormattingResult
}
