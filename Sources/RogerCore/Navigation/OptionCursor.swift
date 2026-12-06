/// The option the arrow keys point at inside one area. Moving it never triggers
/// anything; only confirming does.
public struct OptionCursor<Option: Hashable & Sendable>: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        public let id: Option
        public let isEnabled: Bool

        public init(_ id: Option, isEnabled: Bool = true) {
            self.id = id
            self.isEnabled = isEnabled
        }
    }

    public private(set) var entries: [Entry]
    public private(set) var current: Option?

    public init(_ entries: [Entry]) {
        self.entries = entries
        current = entries.first(where: \.isEnabled)?.id
    }

    /// Positive steps move forward, negative backward. Disabled options are
    /// skipped; at the last enabled option in a direction the cursor stays.
    public func moved(_ step: Int) -> OptionCursor {
        guard step != 0, let position = currentIndex else { return self }
        var result = self
        var index = position
        var remaining = abs(step)
        let direction = step > 0 ? 1 : -1
        var probe = index + direction
        while remaining > 0, entries.indices.contains(probe) {
            if entries[probe].isEnabled {
                index = probe
                remaining -= 1
            }
            probe += direction
        }
        result.current = entries[index].id
        return result
    }

    /// Keeps the current option while it is still there and enabled. Otherwise
    /// the cursor lands on the enabled option closest to where it was, so a
    /// vanished microphone row does not throw it back to the top.
    public func reconciled(with newEntries: [Entry]) -> OptionCursor {
        var result = OptionCursor(newEntries)
        guard let current else { return result }
        if newEntries.contains(where: { $0.id == current && $0.isEnabled }) {
            result.current = current
            return result
        }
        let formerPosition = currentIndex ?? 0
        let enabled = newEntries.indices.filter { newEntries[$0].isEnabled }
        let nearest = enabled.min { lhs, rhs in
            let left = abs(lhs - formerPosition), right = abs(rhs - formerPosition)
            return left == right ? lhs < rhs : left < right
        }
        result.current = nearest.map { newEntries[$0].id }
        return result
    }

    private var currentIndex: Int? {
        current.flatMap { current in entries.firstIndex { $0.id == current } }
    }
}
