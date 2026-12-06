import FoundationModels

/// Returns the transcript unchanged when Apple Intelligence is unavailable or generation fails.
public struct FoundationModelsFormatter: TextFormatting {
    public init() {}

    public func format(_ transcript: RogerCore.Transcript) async throws -> FormattingResult {
        guard case .available = SystemLanguageModel.default.availability else {
            return FormattingResult(transcript: transcript)
        }

        let session = LanguageModelSession(instructions: Self.instructions)
        do {
            let response = try await session.respond(to: transcript.text)
            guard let cleaned = RogerCore.Transcript(response.content) else {
                return FormattingResult(transcript: transcript)
            }
            return FormattingResult(transcript: cleaned)
        } catch {
            return FormattingResult(transcript: transcript)
        }
    }

    private static let instructions = """
        Du bereitest ein Diktat für die Weitergabe auf: entferne Füllwörter und \
        Selbstkorrekturen, ergänze Interpunktion, Groß-/Kleinschreibung und \
        Absätze. Ändere niemals den fachlichen Inhalt, erfinde nichts hinzu, \
        gib nur den bereinigten Text zurück.
        """
}
