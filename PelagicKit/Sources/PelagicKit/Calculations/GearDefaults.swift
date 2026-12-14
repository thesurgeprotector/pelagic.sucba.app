import Foundation

/// The default kit (Serge, 2026-12-14): the gear a new dive starts with,
/// per `GearAutomationSettings.kitMode`.
public enum GearDefaults {
    /// Where a dive's starting gear came from, shown on the log form.
    public enum Source: Sendable, Equatable {
        /// The diver's most recent dive with gear.
        case lastDive(UUID)
        /// The most recent dive at the same site.
        case site(UUID)
        /// A saved kit.
        case kit(UUID)
    }

    public struct Start: Sendable, Equatable {
        public var gear: DiveGear
        public var source: Source

        public init(gear: DiveGear, source: Source) {
            self.gear = gear
            self.source = source
        }
    }

    /// The gear a new dive at `date` starts with, or nil for none.
    /// - `off`: none.
    /// - `lastDive` and `perSite` (until a site is picked): the most recent
    ///   dive with gear before `date`, else the most recent overall.
    /// - `chosenKit`: the active kit; once it ends (or if it was deleted),
    ///   the last dive's gear.
    /// Locker ids no longer in `locker` are dropped when `locker` is given.
    public static func startingGear(on date: Date, history: [DiveLog], settings: GearAutomationSettings, locker: [GearLockerItem]? = nil, calendar: Calendar = .current) -> Start? {
        let start: Start?
        switch settings.kitMode {
        case .off:
            start = nil
        case .chosenKit:
            if let kit = settings.activeKit(on: date, calendar: calendar) {
                start = Start(gear: kit.gear, source: .kit(kit.id))
            } else {
                start = lastDiveGear(before: date, history: history)
            }
        case .lastDive, .perSite:
            start = lastDiveGear(before: date, history: history)
        }
        return start.map { cleaned($0, locker: locker) }
    }

    /// The gear from the most recent dive at the same site (by registry id
    /// when both have one, else by site name, ignoring case and spaces),
    /// preferring dives before `date`. Nil without a site or a match.
    public static func siteGear(for location: DiveLocation, before date: Date, history: [DiveLog], excluding id: UUID? = nil, locker: [GearLockerItem]? = nil) -> Start? {
        let name = normalized(location.siteName)
        guard location.siteID != nil || !name.isEmpty else { return nil }
        let matches = history.filter { dive in
            guard dive.id != id, !dive.gear.isEmpty else { return false }
            if let a = location.siteID, let b = dive.location.siteID { return a == b }
            return !name.isEmpty && normalized(dive.location.siteName) == name
        }
        guard let dive = mostRecent(matches, before: date) else { return nil }
        return cleaned(Start(gear: dive.gear, source: .site(dive.id)), locker: locker)
    }

    /// The dive with its gear replaced by `start`'s (nothing else changes).
    public static func applying(_ start: Start?, to dive: DiveLog) -> DiveLog {
        guard let start else { return dive }
        var result = dive
        result.gear = start.gear
        return result
    }

    // MARK: Private

    private static func lastDiveGear(before date: Date, history: [DiveLog]) -> Start? {
        guard let dive = mostRecent(history.filter { !$0.gear.isEmpty }, before: date) else { return nil }
        return Start(gear: dive.gear, source: .lastDive(dive.id))
    }

    private static func mostRecent(_ dives: [DiveLog], before date: Date) -> DiveLog? {
        let earlier = dives.filter { $0.startTime < date }
        return (earlier.isEmpty ? dives : earlier).max { $0.startTime < $1.startTime }
    }

    private static func cleaned(_ start: Start, locker: [GearLockerItem]?) -> Start {
        guard let locker else { return start }
        var result = start
        let ids = Set(locker.map(\.id))
        result.gear.lockerItemIDs.removeAll { !ids.contains($0) }
        return result
    }

    private static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

public extension DiveGear {
    /// Nothing filled in: no weight, suit, typed gear or locker items.
    var isEmpty: Bool {
        weightKilograms == nil && suit == nil
            && bcd.trimmingCharacters(in: .whitespaces).isEmpty
            && regulator.trimmingCharacters(in: .whitespaces).isEmpty
            && computers.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
            && cameras.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
            && other.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
            && lockerItemIDs.isEmpty
    }
}
