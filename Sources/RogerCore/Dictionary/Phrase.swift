import Foundation

public struct Phrase: Hashable, Sendable, CustomStringConvertible, Codable {
    public let text: String

    public let words: [String]

    public init?(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = trimmed
            .split { $0.isWhitespace || $0 == "-" || $0 == "\u{2011}" || $0 == "\u{2013}" }
            .map(String.init)
        guard !words.isEmpty else { return nil }
        self.text = trimmed
        self.words = words
    }

    public var comparisonKey: String {
        words.joined().lowercased()
    }

    public var isSingleWord: Bool { words.count == 1 }

    public var description: String { text }

    /// A bare string in the JSON file, so the file stays editable by hand.
    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let phrase = Phrase(raw) else {
            throw DecodingError.dataCorruptedError(
                in: try decoder.singleValueContainer(),
                debugDescription: "Leerer Ausdruck."
            )
        }
        self = phrase
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}
