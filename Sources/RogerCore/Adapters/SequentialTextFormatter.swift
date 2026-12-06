public struct SequentialTextFormatter: TextFormatting {
    private let first: any TextFormatting
    private let second: any TextFormatting

    public init(_ first: any TextFormatting, then second: any TextFormatting) {
        self.first = first
        self.second = second
    }

    public func format(_ transcript: Transcript) async throws -> FormattingResult {
        let afterFirst = try await first.format(transcript)
        let afterSecond = try await second.format(afterFirst.transcript)
        return FormattingResult(
            transcript: afterSecond.transcript,
            corrections: afterFirst.corrections + afterSecond.corrections
        )
    }
}
