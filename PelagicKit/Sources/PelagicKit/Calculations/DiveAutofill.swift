import Foundation

/// Autofill for the log form: copy from the last dive, and per-field
/// "most used" suggestions.
public enum DiveAutofill {
    /// The most recent dive that started before `date`, else the most
    /// recent dive overall (for logging an older dive after newer ones).
    public static func lastDive(before date: Date, in dives: [DiveLog]) -> DiveLog? {
        let earlier = dives.filter { $0.startTime < date }
        return (earlier.isEmpty ? dives : earlier).max { $0.startTime < $1.startTime }
    }

    /// A blank manual dive with the diver's defaults from Settings. Water
    /// type starts on the default, else the most used value, else salt,
    /// since the form has no "not set" for it.
    public static func newDive(
        id: UUID = UUID(),
        startTime: Date,
        timeZone: TimeZone,
        history: [DiveLog],
        defaults: LoggingDefaults = .init(),
        units: UnitPreferences = .metric
    ) -> DiveLog {
        var dive = DiveLog(id: id, startTime: startTime, timeZoneIdentifier: timeZone.identifier)
        dive.environment.water = defaults.water ?? suggestions(from: history).water ?? .salt
        dive.details.diveTypes = defaults.diveTypes
        if defaults.logsSafetyStop { dive.details.safetyStop = defaults.safetyStop(for: units) }
        let preset = TankPreset.preset(id: defaults.tankPresetID)
        if defaults.gas != nil || preset != nil {
            dive.gas.tanks = [TankUse(tank: preset?.spec ?? .init(), mix: defaults.gas ?? .air)]
        }
        return dive
    }

    /// "Copy last dive": takes what usually repeats between dives and keeps
    /// what is unique to this one.
    ///
    /// Copied: location, environment (minus looked-up conditions), gear, tech extras, buddies and guide, dive types,
    /// and each tank's size, gas and start pressure.
    /// Kept from `draft`: id, number, title, start time, duration, depths,
    /// stops, end pressures, notes, rating, source and samples.
    public static func copyingLastDive(_ last: DiveLog, into draft: DiveLog) -> DiveLog {
        var result = draft
        result.location = last.location
        // Looked-up conditions belong to the other dive's hour; the new dive gets its own.
        result.environment = ConditionsAutofill.withoutLookup(last.environment)
        result.gear = last.gear
        result.people = last.people
        result.tech = last.tech
        result.details.diveTypes = last.details.diveTypes
        result.gas.tanks = last.gas.tanks.enumerated().map { index, tank in
            TankUse(
                tank: tank.tank,
                mix: tank.mix,
                startPressureBar: tank.startPressureBar,
                endPressureBar: index < draft.gas.tanks.count ? draft.gas.tanks[index].endPressureBar : nil
            )
        }
        return result
    }

    /// Most used values across past dives, offered as one-tap chips.
    public static func suggestions(from dives: [DiveLog], recentLimit: Int = 100) -> DiveSuggestions {
        // Newest first, so ties go to the most recent value.
        let recent = dives.sorted { $0.startTime > $1.startTime }.prefix(recentLimit)
        return DiveSuggestions(
            weightKilograms: mostCommon(recent.map(\.gear.weightKilograms)),
            suit: mostCommon(recent.map(\.gear.suit)),
            tankSetup: mostCommon(recent.map { $0.gas.primary?.setup }),
            startPressureBar: mostCommon(recent.map { $0.gas.primary?.startPressureBar }),
            water: mostCommon(recent.map(\.environment.water)),
            siteName: mostCommon(recent.map { nonEmpty($0.location.siteName) }),
            operatorName: mostCommon(recent.map { nonEmpty($0.location.operatorName) }),
            computer: mostCommon(recent.map { nonEmpty($0.gear.computer) }),
            buddies: ranked(recent.flatMap { $0.people.buddies.compactMap(nonEmpty) }, limit: 5),
            diveTypes: ranked(recent.flatMap { $0.details.diveTypes.sorted { $0.rawValue < $1.rawValue } }, limit: 5),
            tags: ranked(recent.flatMap { $0.notes.tags.compactMap(nonEmpty) }, limit: 8)
        )
    }

    /// The value that appears most often, ignoring nils. Ties go to the
    /// value seen first (callers pass newest first).
    public static func mostCommon<T: Hashable>(_ values: some Sequence<T?>) -> T? {
        ranked(values.compactMap { $0 }, limit: 1).first
    }

    /// Distinct values, most frequent first; ties keep first-seen order.
    public static func ranked<T: Hashable>(_ values: [T], limit: Int) -> [T] {
        var counts: [T: Int] = [:]
        var firstSeen: [T: Int] = [:]
        for (index, value) in values.enumerated() {
            counts[value, default: 0] += 1
            if firstSeen[value] == nil { firstSeen[value] = index }
        }
        return counts.keys
            .sorted { a, b in
                if counts[a]! != counts[b]! { return counts[a]! > counts[b]! }
                return firstSeen[a]! < firstSeen[b]!
            }
            .prefix(limit)
            .map { $0 }
    }

    private static func nonEmpty(_ string: String) -> String? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Per-field "most used" values. Nil / empty means no history yet.
public struct DiveSuggestions: Sendable, Equatable {
    public var weightKilograms: Double?
    public var suit: ExposureSuit?
    public var tankSetup: TankSetup?
    public var startPressureBar: Double?
    public var water: WaterType?
    public var siteName: String?
    public var operatorName: String?
    public var computer: String?
    public var buddies: [String]
    public var diveTypes: [DiveType]
    /// Tags used most, most used first.
    public var tags: [String]

    public init(weightKilograms: Double? = nil, suit: ExposureSuit? = nil, tankSetup: TankSetup? = nil, startPressureBar: Double? = nil, water: WaterType? = nil, siteName: String? = nil, operatorName: String? = nil, computer: String? = nil, buddies: [String] = [], diveTypes: [DiveType] = [], tags: [String] = []) {
        self.weightKilograms = weightKilograms
        self.suit = suit
        self.tankSetup = tankSetup
        self.startPressureBar = startPressureBar
        self.water = water
        self.siteName = siteName
        self.operatorName = operatorName
        self.computer = computer
        self.buddies = buddies
        self.diveTypes = diveTypes
        self.tags = tags
    }

    public static let none = DiveSuggestions()
}
