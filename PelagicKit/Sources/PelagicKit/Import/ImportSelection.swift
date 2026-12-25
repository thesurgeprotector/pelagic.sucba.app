import Foundation

/// The dives a diver ticked to import. Nothing starts ticked: with every
/// dive ticked, tapping the one dive you want takes it off the list and
/// brings in all the others (Serge, 2026-12-24).
public struct ImportSelection: Sendable, Equatable {
    /// Every dive on offer, in the order shown.
    public let offered: [UUID]
    /// The ones Select All ticks. The rest may not be dives, so they are
    /// only ever ticked one by one.
    public let suggested: Set<UUID>
    public private(set) var chosen: Set<UUID> = []

    public init(offered: [UUID], suggested: Set<UUID>) {
        self.offered = offered
        self.suggested = suggested.intersection(offered)
    }

    public var hasAllSuggested: Bool { !suggested.isEmpty && suggested.isSubset(of: chosen) }

    public func contains(_ id: UUID) -> Bool { chosen.contains(id) }

    public mutating func toggle(_ id: UUID) {
        guard offered.contains(id) else { return }
        if chosen.remove(id) == nil { chosen.insert(id) }
    }

    /// Ticks every suggested dive, or unticks them when all are ticked.
    public mutating func toggleAllSuggested() {
        if hasAllSuggested { chosen.subtract(suggested) } else { chosen.formUnion(suggested) }
    }
}
