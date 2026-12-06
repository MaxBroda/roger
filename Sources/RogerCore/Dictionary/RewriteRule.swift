import Foundation

public struct RewriteRule: Sendable {
    public let pattern: Phrase
    public let replacement: String
    public let entryID: UUID
    public let fixesMishearing: Bool

    private let regex: NSRegularExpression

    /// `*`, not `+`: language models like to glue multi-word names together.
    private static let separator = "[\\s\\-\u{2011}\u{2013}]*"

    /// Right word boundary only; the correction pass checks the left one.
    private static let rightBoundary = "(?![\\p{L}\\p{N}_])"

    public init?(pattern: Phrase, replacement: String, entryID: UUID, fixesMishearing: Bool) {
        let body = pattern.words
            .map(NSRegularExpression.escapedPattern(for:))
            .joined(separator: Self.separator)
        guard let regex = try? NSRegularExpression(
            pattern: body + Self.rightBoundary,
            options: [.caseInsensitive]
        ) else { return nil }

        self.pattern = pattern
        self.replacement = replacement
        self.entryID = entryID
        self.fixesMishearing = fixesMishearing
        self.regex = regex
    }

    var specificity: Int {
        pattern.words.count * 1_000 + pattern.text.count
    }

    func matchLength(in text: NSString, at index: Int) -> Int? {
        let range = NSRange(location: index, length: text.length - index)
        guard let match = regex.firstMatch(
            in: text as String,
            options: [.anchored, .withoutAnchoringBounds],
            range: range
        ), match.range.length > 0 else { return nil }
        return match.range.length
    }
}
