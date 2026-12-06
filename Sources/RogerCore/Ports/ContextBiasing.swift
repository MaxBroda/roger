/// A nudge only; the correction pass is what binds.
public protocol ContextBiasing: Sendable {
    /// Keep it short — see ``PhraseDictionary/biasPhrases(limit:)``.
    func setContextPhrases(_ phrases: [String]) async
}
