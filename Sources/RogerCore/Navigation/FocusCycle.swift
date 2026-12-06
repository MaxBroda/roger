/// The Tab order of one tab of the main window. The order is fixed; which areas
/// take part changes with the content (an empty list, a hidden field), so it is
/// passed in as the set of areas available right now.
public struct FocusCycle<Area: Hashable>: Sendable where Area: Sendable {
    public let order: [Area]
    public let available: Set<Area>

    public init(order: [Area], available: Set<Area>) {
        self.order = order
        self.available = available
    }

    /// Wraps at the end. Without a current area, or with one that is not part of
    /// this order, Tab starts at the first available area.
    public func next(after current: Area?) -> Area? {
        step(from: current, forward: true)
    }

    /// Wraps at the start. Without a current area, Shift-Tab starts at the last
    /// available area.
    public func previous(before current: Area?) -> Area? {
        step(from: current, forward: false)
    }

    public var first: Area? {
        order.first(where: available.contains)
    }

    private func step(from current: Area?, forward: Bool) -> Area? {
        let candidates = order.filter(available.contains)
        guard !candidates.isEmpty else { return nil }
        guard let current, let position = order.firstIndex(of: current) else {
            return forward ? candidates.first : candidates.last
        }
        let count = order.count
        for offset in 1...count {
            let index = (position + (forward ? offset : -offset) + count) % count
            if available.contains(order[index]) { return order[index] }
        }
        return nil
    }
}
