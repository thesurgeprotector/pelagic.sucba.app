import Foundation

/// How the dive page is laid out: the order of its cards, which cards are
/// hidden, and which numbers the stat cards show. A device-local display
/// setting; every platform's dive page reads the same value.
public struct DivePageLayout: Codable, Sendable, Equatable {
    /// One card on the dive page. The map header always comes first and is
    /// not listed.
    public enum Card: String, Codable, Sendable, CaseIterable, Identifiable {
        case stats, profile, gas, gear, diveType, conditions, photos, species, buddies, notes, site
        public var id: Self { self }
    }

    /// One number in the stat cards.
    public enum Stat: String, Codable, Sendable, CaseIterable, Identifiable {
        case maxDepth, diveTime, waterTemperature, consumption, visibility, surfaceInterval
        public var id: Self { self }
    }

    /// Every card, in display order.
    public var order: [Card]
    public var hiddenCards: Set<Card>
    /// The stat cards shown, in display order.
    public var stats: [Stat]

    public init(order: [Card] = DivePageLayout.defaultOrder, hiddenCards: Set<Card> = [], stats: [Stat] = DivePageLayout.defaultStats) {
        self.order = order
        self.hiddenCards = hiddenCards
        self.stats = stats
        normalize()
    }

    public static let defaultOrder: [Card] = [.stats, .profile, .gas, .gear, .diveType, .conditions, .photos, .species, .buddies, .notes, .site]
    public static let defaultStats: [Stat] = [.maxDepth, .diveTime, .waterTemperature, .consumption, .surfaceInterval]

    /// The cards to draw, in order.
    public var visibleCards: [Card] { order.filter { !hiddenCards.contains($0) } }

    /// Stats not currently shown, in their natural order (for "add" lists).
    public var hiddenStats: [Stat] { Stat.allCases.filter { !stats.contains($0) } }

    // MARK: Editing

    public mutating func moveCards(from source: IndexSet, to destination: Int) {
        order = Self.moving(order, from: source, to: destination)
    }

    public mutating func setCard(_ card: Card, visible: Bool) {
        if visible { hiddenCards.remove(card) } else { hiddenCards.insert(card) }
    }

    public mutating func moveStats(from source: IndexSet, to destination: Int) {
        stats = Self.moving(stats, from: source, to: destination)
    }

    public mutating func setStat(_ stat: Stat, shown: Bool) {
        if shown {
            if !stats.contains(stat) { stats.append(stat) }
        } else {
            stats.removeAll { $0 == stat }
        }
    }

    /// List-style move: `destination` is an index in the original array,
    /// like SwiftUI's onMove (kept here so it doesn't need SwiftUI).
    static func moving<T>(_ items: [T], from source: IndexSet, to destination: Int) -> [T] {
        let moved = source.filter { $0 < items.count }.map { items[$0] }
        var result: [T] = []
        for (index, item) in items.enumerated() {
            if index == destination { result += moved }
            if !source.contains(index) { result.append(item) }
        }
        if destination >= items.count { result += moved }
        return result
    }

    /// Keeps the order complete and unique: cards added in a later app
    /// version appear at their default position, unknown or repeated ones
    /// are dropped.
    mutating func normalize() {
        var seen = Set<Card>()
        var fixed = order.filter { seen.insert($0).inserted }
        for (index, card) in Self.defaultOrder.enumerated() where !seen.contains(card) {
            // Insert after the card that precedes it by default, if present.
            let previous = Self.defaultOrder[..<index].last { fixed.contains($0) }
            let position = previous.flatMap { fixed.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            fixed.insert(card, at: position)
            seen.insert(card)
        }
        order = fixed
        var seenStats = Set<Stat>()
        stats = stats.filter { seenStats.insert($0).inserted }
    }

    // MARK: Codable (lenient)

    private enum CodingKeys: String, CodingKey { case order, hiddenCards, stats }

    /// Unknown card or stat names (from a newer version) are skipped rather
    /// than failing the whole setting.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let order = (try c.decodeIfPresent([String].self, forKey: .order) ?? []).compactMap(Card.init(rawValue:))
        let hidden = (try c.decodeIfPresent([String].self, forKey: .hiddenCards) ?? []).compactMap(Card.init(rawValue:))
        let stats = try c.decodeIfPresent([String].self, forKey: .stats).map { $0.compactMap(Stat.init(rawValue:)) } ?? Self.defaultStats
        self.init(order: order, hiddenCards: Set(hidden), stats: stats)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(order.map(\.rawValue), forKey: .order)
        try c.encode(hiddenCards.map(\.rawValue).sorted(), forKey: .hiddenCards)
        try c.encode(stats.map(\.rawValue), forKey: .stats)
    }
}
