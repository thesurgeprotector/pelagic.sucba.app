import Foundation

/// Lifetime numbers for the Profile tab. Metric, like everything stored.
public struct LogbookTotals: Sendable, Equatable {
    public var diveCount: Int
    /// Sum of logged durations, seconds.
    public var totalTimeSeconds: TimeInterval
    public var deepestMeters: Double?
    public var longestSeconds: TimeInterval?
    public var coldestCelsius: Double?
    /// Distinct countries, by ISO code when known, else by typed name.
    public var countryCount: Int
    /// Distinct site names (case-insensitive).
    public var siteCount: Int
    public var firstDive: Date?
    public var lastDive: Date?

    public init(dives: [DiveLog]) {
        diveCount = dives.count
        totalTimeSeconds = dives.compactMap(\.details.durationSeconds).reduce(0, +)
        deepestMeters = dives.compactMap(\.details.maxDepthMeters).max()
        longestSeconds = dives.compactMap(\.details.durationSeconds).max()
        coldestCelsius = dives.compactMap { $0.environment.bottomTemperatureCelsius ?? $0.samples.compactMap(\.temperatureCelsius).min() }.min()
        let countries = dives.compactMap { dive -> String? in
            if let code = dive.location.countryCode, !code.isEmpty { return code.uppercased() }
            let name = (dive.location.country ?? "").trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : name.lowercased()
        }
        countryCount = Set(countries).count
        siteCount = Set(dives.map { $0.location.siteName.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }).count
        firstDive = dives.map(\.startTime).min()
        lastDive = dives.map(\.startTime).max()
    }
}

public extension GearLockerItem {
    /// How many dives list this locker item.
    static func diveCounts(in dives: [DiveLog]) -> [UUID: Int] {
        var counts: [UUID: Int] = [:]
        for dive in dives {
            for id in Set(dive.gear.lockerItemIDs) { counts[id, default: 0] += 1 }
        }
        return counts
    }

    /// Dive counts where a second stage or octopus attached to a first stage
    /// or set also counts every dive that one is on (once per dive).
    static func diveCounts(in dives: [DiveLog], locker: [GearLockerItem]) -> [UUID: Int] {
        let parents = Dictionary(locker.compactMap { item in item.specs.attachedToID.map { (item.id, $0) } }, uniquingKeysWith: { a, _ in a })
        var counts: [UUID: Int] = [:]
        for dive in dives {
            var ids = Set(dive.gear.lockerItemIDs)
            for (child, parent) in parents where ids.contains(parent) { ids.insert(child) }
            for id in ids { counts[id, default: 0] += 1 }
        }
        return counts
    }
}
