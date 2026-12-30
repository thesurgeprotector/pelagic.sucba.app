import Foundation

/// The period the Stats page shows: all time, or one calendar year (Serge,
/// 2026-12-15, after Flighty's Passport and Slopes). A dive's year is the
/// year where it was dived, in its own time zone.
public enum StatsPeriod: Hashable, Sendable, Identifiable {
    case allTime
    case year(Int)

    public var id: String {
        switch self {
        case .allTime: "all"
        case .year(let year): String(year)
        }
    }

    public var year: Int? {
        if case .year(let year) = self { return year }
        return nil
    }
}

/// A best-ever value, with the dive that set it (tap through to it).
public struct StatRecord: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, CaseIterable {
        case deepest, longestDive, coldestWater, warmestWater, mostDivesInADay, longestDayUnderwater, bestSAC
    }

    public var kind: Kind
    /// Metric: meters, seconds, °C, a count, or bar per minute (SAC).
    public var value: Double
    public var diveID: UUID?
    public var date: Date
    public var id: Kind { kind }
}

/// One row of a ranked list: a site, country, buddy, species, centre...
public struct RankedItem: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var countryCode: String?
    public var dives: Int
    public var seconds: TimeInterval

    public init(id: String, name: String, countryCode: String? = nil, dives: Int, seconds: TimeInterval = 0) {
        self.id = id
        self.name = name
        self.countryCode = countryCode
        self.dives = dives
        self.seconds = seconds
    }
}

/// Dives whose deepest point falls in [lower, upper) meters.
public struct DepthBand: Sendable, Equatable, Identifiable {
    public var lower: Double
    /// Nil for the open-ended deepest band.
    public var upper: Double?
    public var dives: Int
    /// Time spent in the band, from each dive's profile (measured, or the
    /// estimated shape for a hand-logged dive) (Serge, 2026-12-18).
    public var seconds: TimeInterval = 0
    public var id: Double { lower }
}

/// A dated value for a trend chart.
public struct StatPoint: Sendable, Equatable, Identifiable {
    public var date: Date
    public var value: Double
    public var diveID: UUID?
    public var id: Date { date }
}

/// One piece of gear's use, by the name logged on dives.
public struct GearUse: Sendable, Equatable, Identifiable {
    public enum Role: String, Sendable, CaseIterable { case computer, regulator, bcd, suit }
    public var role: Role
    public var name: String
    public var dives: Int
    public var seconds: TimeInterval
    public var id: String { "\(role.rawValue)|\(name)" }
}

/// Everything the Stats page shows for one period. Pure: the same dives
/// always give the same numbers, on every platform. All values are metric;
/// the app converts for display.
public struct DiveStats: Sendable {
    public let period: StatsPeriod
    /// The period's dives, oldest first.
    public let dives: [DiveLog]

    // Totals.
    public let diveCount: Int
    public let totalSeconds: TimeInterval
    public let averageSeconds: TimeInterval?
    public let deepestMeters: Double?
    public let averageMaxDepthMeters: Double?
    public let siteCount: Int
    /// Country codes in the order first dived.
    public let countryCodes: [String]
    public let boatDives: Int
    public let shoreDives: Int
    public let nightDives: Int
    public let longest: StatRecord?
    public let shortestSeconds: TimeInterval?

    // Breakdowns.
    /// Dives per month, January first (12 values).
    public let byMonth: [Int]
    /// Dives per weekday, Monday first (7 values).
    public let byWeekday: [Int]
    /// Dives per year, oldest first (all-time view).
    public let byYear: [(year: Int, dives: Int)]
    public private(set) var depthBands: [DepthBand]
    public let records: [StatRecord]
    public let airDives: Int
    public let nitroxDives: Int
    public let trimixDives: Int
    /// SAC (bar/min) by dive, for the trend chart.
    public let sacTrend: [StatPoint]

    // Places.
    public let topSites: [RankedItem]
    public let countries: [RankedItem]
    /// Continent name and dive count, most dives first.
    public let continents: [RankedItem]
    public let operators: [RankedItem]
    public let buddies: [RankedItem]

    // Life and environment.
    /// Distinct species logged in the period.
    public let speciesSeen: Int
    /// Species logged for the first time ever in the period.
    public let newSpecies: Int
    public let topSpecies: [RankedItem]
    public let animalGroups: [RankedItem]
    /// Coldest and warmest water (bottom temperature, else surface).
    public let waterTemperatureRange: ClosedRange<Double>?
    public let waterTemperatures: [StatPoint]
    public let averageVisibilityMeters: Double?
    public let bestVisibilityMeters: Double?
    public let saltDives: Int
    public let freshDives: Int
    public let brackishDives: Int
    public let dayDives: Int
    public let moonPhases: [(phase: MoonPhase.Name, dives: Int)]

    // Gear.
    public let gear: [GearUse]

    /// Number of rows kept in ranked lists.
    public static let listLength = 10
    /// Depth band edges, meters.
    public static let depthBandEdges: [Double] = [0, 10, 18, 30, 40]

    public init(dives allDives: [DiveLog], period: StatsPeriod, database: SpeciesDatabase = .bundled, world: WorldMap = .bundled) {
        self.period = period
        let sorted = allDives.sorted { $0.startTime < $1.startTime }
        let dives = Self.filter(sorted, to: period)
        self.dives = dives

        diveCount = dives.count
        let durations = dives.compactMap(Self.duration)
        totalSeconds = durations.reduce(0, +)
        averageSeconds = durations.isEmpty ? nil : totalSeconds / Double(durations.count)
        shortestSeconds = durations.min()
        let depths = dives.compactMap(\.details.maxDepthMeters)
        deepestMeters = depths.max()
        averageMaxDepthMeters = depths.isEmpty ? nil : depths.reduce(0, +) / Double(depths.count)
        siteCount = Set(dives.compactMap(Self.siteKey)).count
        var codes: [String] = []
        for dive in dives {
            if let code = Self.countryCode(dive), !codes.contains(code) { codes.append(code) }
        }
        countryCodes = codes
        boatDives = dives.filter { $0.details.diveTypes.contains(.boat) }.count
        shoreDives = dives.filter { $0.details.diveTypes.contains(.shore) }.count
        nightDives = dives.filter { $0.details.diveTypes.contains(.night) }.count
        dayDives = dives.count - nightDives

        // Calendar breakdowns, in each dive's own time zone.
        var months = Array(repeating: 0, count: 12)
        var weekdays = Array(repeating: 0, count: 7)
        var years: [Int: Int] = [:]
        for dive in dives {
            let parts = Self.calendar(for: dive).dateComponents([.year, .month, .weekday], from: dive.startTime)
            if let month = parts.month { months[month - 1] += 1 }
            // Calendar weekday: 1 = Sunday. Shift so Monday is first.
            if let weekday = parts.weekday { weekdays[(weekday + 5) % 7] += 1 }
            if let year = parts.year { years[year, default: 0] += 1 }
        }
        byMonth = months
        byWeekday = weekdays
        byYear = years.sorted { $0.key < $1.key }.map { (year: $0.key, dives: $0.value) }

        let edges = Self.depthBandEdges
        depthBands = edges.indices.map { i in
            let lower = edges[i]
            let upper = i + 1 < edges.count ? edges[i + 1] : nil
            let count = depths.filter { d in d >= lower && (upper.map { d < $0 } ?? true) }.count
            return DepthBand(lower: lower, upper: upper, dives: count)
        }
        for (i, seconds) in Self.secondsByBand(dives, edges: edges).enumerated() { depthBands[i].seconds = seconds }

        // Records.
        var records: [StatRecord] = []
        func record(_ kind: StatRecord.Kind, _ pick: (DiveLog) -> Double?, highest: Bool) {
            var best: (Double, DiveLog)?
            for dive in dives {
                guard let value = pick(dive) else { continue }
                if let current = best, highest ? value <= current.0 : value >= current.0 { continue }
                best = (value, dive)
            }
            if let best { records.append(StatRecord(kind: kind, value: best.0, diveID: best.1.id, date: best.1.startTime)) }
        }
        record(.deepest, { $0.details.maxDepthMeters }, highest: true)
        record(.longestDive, Self.duration, highest: true)
        record(.coldestWater, Self.coldWater, highest: false)
        record(.warmestWater, Self.warmWater, highest: true)
        // Days, by local date.
        var days: [String: (count: Int, seconds: TimeInterval, first: DiveLog)] = [:]
        for dive in dives {
            let key = Self.dayKey(dive)
            var day = days[key] ?? (0, 0, dive)
            day.count += 1
            day.seconds += Self.duration(dive) ?? 0
            days[key] = day
        }
        let byDay = days.values.sorted { $0.first.startTime < $1.first.startTime }
        if let most = byDay.max(by: { $0.count < $1.count }), most.count > 1 {
            records.append(StatRecord(kind: .mostDivesInADay, value: Double(most.count), diveID: most.first.id, date: most.first.startTime))
        }
        if let longestDay = byDay.max(by: { $0.seconds < $1.seconds }), longestDay.seconds > 0 {
            records.append(StatRecord(kind: .longestDayUnderwater, value: longestDay.seconds, diveID: longestDay.first.id, date: longestDay.first.startTime))
        }
        record(.bestSAC, { GasConsumption.forDive($0)?.sacBarPerMinute }, highest: false)
        self.records = records
        longest = records.first { $0.kind == .longestDive }

        let kinds = dives.map { $0.gas.primary?.mix.kind ?? .air }
        airDives = kinds.filter { $0 == .air }.count
        nitroxDives = kinds.filter { $0 == .nitrox }.count
        trimixDives = kinds.filter { $0 == .trimix || $0 == .heliox }.count
        sacTrend = dives.compactMap { dive in
            GasConsumption.forDive(dive).map { StatPoint(date: dive.startTime, value: $0.sacBarPerMinute, diveID: dive.id) }
        }

        // Places.
        topSites = Self.rank(dives) { dive in
            guard let key = Self.siteKey(dive) else { return nil }
            return (key, dive.location.siteName.trimmingCharacters(in: .whitespacesAndNewlines), Self.countryCode(dive))
        }
        countries = Self.rank(dives, limit: nil) { dive in
            guard let code = Self.countryCode(dive) else { return nil }
            return (code, Countries.name(for: code, locale: Locale(identifier: "en_US")) ?? code, code)
        }
        continents = Self.rank(dives, limit: nil) { dive in
            guard let continent = world.continent(for: Self.countryCode(dive)) else { return nil }
            return (continent, continent, nil)
        }
        operators = Self.rank(dives) { dive in
            let name = dive.location.operatorName.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : (DiveMediaMatching.fold(name), name, nil)
        }
        buddies = Self.rankMany(dives) { dive in
            dive.people.buddies.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                .map { (DiveMediaMatching.fold($0), $0) }
        }

        // Life.
        let everEntries = LifeList.entries(from: sorted, database: database)
        let periodEntries = LifeList.entries(from: dives, database: database)
        speciesSeen = periodEntries.count
        let periodIDs = Set(dives.map(\.id))
        newSpecies = everEntries.filter { periodIDs.contains($0.firstDiveID) }.count
        topSpecies = Array(periodEntries.sorted { ($0.diveCount, $1.name) > ($1.diveCount, $0.name) }.prefix(Self.listLength))
            .map { RankedItem(id: $0.id, name: $0.name, dives: $0.diveCount) }
        var groups: [String: (name: String, species: Int)] = [:]
        for entry in periodEntries {
            guard let category = database.profile(id: entry.speciesID)?.category,
                  let group = database.categories.first(where: { $0.id == category }), group.id != "other" else { continue }
            groups[group.id, default: (group.name, 0)].species += 1
        }
        // For animal groups, `dives` holds the number of species in the group.
        animalGroups = groups.map { RankedItem(id: $0.key, name: $0.value.name, dives: $0.value.species) }
            .sorted { ($0.dives, $1.name) > ($1.dives, $0.name) }

        // Environment.
        let temps = dives.compactMap { dive in Self.waterTemperature(dive).map { StatPoint(date: dive.startTime, value: $0, diveID: dive.id) } }
        waterTemperatures = temps
        // Coldest (bottom) to warmest (surface), matching the records.
        let lows = dives.compactMap(Self.coldWater), highs = dives.compactMap(Self.warmWater)
        if let low = lows.min(), let high = highs.max() { waterTemperatureRange = low...high } else { waterTemperatureRange = nil }
        let visibility = dives.compactMap(\.environment.visibilityMeters)
        averageVisibilityMeters = visibility.isEmpty ? nil : visibility.reduce(0, +) / Double(visibility.count)
        bestVisibilityMeters = visibility.max()
        saltDives = dives.filter { $0.environment.water == .salt }.count
        freshDives = dives.filter { $0.environment.water == .fresh }.count
        brackishDives = dives.filter { $0.environment.water == .brackish }.count
        var phases: [MoonPhase.Name: Int] = [:]
        for dive in dives { phases[MoonPhase.at(dive.startTime).name, default: 0] += 1 }
        moonPhases = MoonPhase.Name.allCases.compactMap { phase in phases[phase].map { (phase: phase, dives: $0) } }

        // Gear, by the names logged on each dive.
        var uses: [String: GearUse] = [:]
        for dive in dives {
            let seconds = Self.duration(dive) ?? 0
            var named: [(GearUse.Role, String)] = dive.gear.computers.map { (.computer, $0) }
            named.append((.regulator, dive.gear.regulator))
            named.append((.bcd, dive.gear.bcd))
            if let suit = dive.gear.suit, suit.kind != .none { named.append((.suit, Self.suitName(suit))) }
            var seen = Set<String>()
            for (role, raw) in named {
                let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }
                let key = "\(role.rawValue)|\(DiveMediaMatching.fold(name))"
                guard seen.insert(key).inserted else { continue }
                var use = uses[key] ?? GearUse(role: role, name: name, dives: 0, seconds: 0)
                use.dives += 1
                use.seconds += seconds
                uses[key] = use
            }
        }
        gear = uses.values.sorted { ($0.dives, $1.name) > ($1.dives, $0.name) }
    }

    // MARK: - Periods

    /// All-Time, then each year with dives, newest first.
    /// Seconds spent in each depth band (`edges` as for `depthBands`), each
    /// stretch of the profile counted in the band of its middle depth.
    static func secondsByBand(_ dives: [DiveLog], edges: [Double]) -> [TimeInterval] {
        var seconds = Array(repeating: 0.0, count: edges.count)
        for dive in dives {
            guard let points = DiveProfile.make(for: dive)?.points else { continue }
            for (a, b) in zip(points, points.dropFirst()) {
                let dt = b.timeSeconds - a.timeSeconds
                guard dt > 0 else { continue }
                let middle = (a.depthMeters + b.depthMeters) / 2
                let band = edges.lastIndex { middle >= $0 } ?? 0
                seconds[band] += dt
            }
        }
        return seconds
    }

    public static func periods(for dives: [DiveLog]) -> [StatsPeriod] {
        let years = Set(dives.map(year(of:))).sorted(by: >)
        return [.allTime] + years.map { .year($0) }
    }

    public static func filter(_ dives: [DiveLog], to period: StatsPeriod) -> [DiveLog] {
        switch period {
        case .allTime: dives
        case .year(let year): dives.filter { Self.year(of: $0) == year }
        }
    }

    /// The calendar year where the dive was made.
    public static func year(of dive: DiveLog) -> Int {
        calendar(for: dive).component(.year, from: dive.startTime)
    }

    static func calendar(for dive: DiveLog) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = dive.timeZone
        return calendar
    }

    static func dayKey(_ dive: DiveLog) -> String {
        let parts = calendar(for: dive).dateComponents([.year, .month, .day], from: dive.startTime)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    // MARK: - Compare (Slopes)

    public enum CompareMetric: String, Sendable, CaseIterable {
        case dives, hours, sites, species
    }

    /// The running total through a year, by day of year (1...366): one point
    /// per dive that changed it. Species count those new to the diver that
    /// year; sites count sites new that year.
    public static func cumulative(_ dives: [DiveLog], year: Int, metric: CompareMetric, database: SpeciesDatabase = .bundled) -> [StatPoint] {
        let yearDives = filter(dives.sorted { $0.startTime < $1.startTime }, to: .year(year))
        var total = 0.0
        var points: [StatPoint] = []
        var sites = Set<String>()
        let firstSightings = Dictionary(grouping: LifeList.entries(from: yearDives, database: database), by: \.firstDiveID)
        for dive in yearDives {
            switch metric {
            case .dives: total += 1
            case .hours: total += (duration(dive) ?? 0) / 3600
            case .sites:
                guard let key = siteKey(dive), sites.insert(key).inserted else { continue }
                total += 1
            case .species:
                let new = firstSightings[dive.id]?.count ?? 0
                guard new > 0 else { continue }
                total += Double(new)
            }
            points.append(StatPoint(date: dive.startTime, value: total, diveID: dive.id))
        }
        return points
    }

    /// Day of the year (1...366) of a date, in a dive's zone.
    public static func dayOfYear(_ point: StatPoint, timeZone: TimeZone = .current) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.ordinality(of: .day, in: .year, for: point.date) ?? 1
    }

    // MARK: - Helpers

    /// Logged duration, else bottom time.
    static func duration(_ dive: DiveLog) -> TimeInterval? {
        dive.details.durationSeconds ?? dive.details.bottomTimeSeconds
    }

    static func coldWater(_ dive: DiveLog) -> Double? {
        dive.environment.bottomTemperatureCelsius ?? dive.environment.surfaceTemperatureCelsius
    }

    static func warmWater(_ dive: DiveLog) -> Double? {
        dive.environment.surfaceTemperatureCelsius ?? dive.environment.bottomTemperatureCelsius
    }

    /// Bottom temperature, else surface: the water the diver was in.
    static func waterTemperature(_ dive: DiveLog) -> Double? { coldWater(dive) }

    static func countryCode(_ dive: DiveLog) -> String? {
        if let code = dive.location.countryCode?.uppercased(), code.count == 2 { return code }
        return dive.location.resolvedCountry(locale: Locale(identifier: "en_US"))?.code.uppercased()
    }

    /// A site by registry id, else by folded name and country.
    static func siteKey(_ dive: DiveLog) -> String? {
        if let id = dive.location.siteID { return "id:\(id.uuidString)" }
        let name = DiveMediaMatching.fold(dive.location.siteName)
        return name.isEmpty ? nil : "name:\(name)|\(countryCode(dive) ?? "")"
    }

    static func suitName(_ suit: ExposureSuit) -> String {
        let kind: String = switch suit.kind {
        case .none: ""
        case .rashGuard: "Rash guard"
        case .shorty: "Shorty"
        case .wetsuit: "Wetsuit"
        case .semiDry: "Semi-dry"
        case .drysuit: "Drysuit"
        }
        guard let mm = suit.thicknessMillimeters, mm > 0 else { return kind }
        return "\(kind) \(mm.formatted(.number.precision(.fractionLength(0...1)))) mm"
    }

    /// Counts dives per key, most first, ties by name; keeps the name and
    /// country of the first dive seen.
    static func rank(_ dives: [DiveLog], limit: Int? = listLength, key: (DiveLog) -> (String, String, String?)?) -> [RankedItem] {
        var items: [String: RankedItem] = [:]
        var order: [String] = []
        for dive in dives {
            guard let item = key(dive) else { continue }
            let (id, name, code) = item
            if items[id] == nil {
                items[id] = RankedItem(id: id, name: name, countryCode: code, dives: 0)
                order.append(id)
            }
            items[id]?.dives += 1
            items[id]?.seconds += duration(dive) ?? 0
        }
        let ranked = order.compactMap { items[$0] }.sorted { ($0.dives, $1.name) > ($1.dives, $0.name) }
        return limit.map { Array(ranked.prefix($0)) } ?? ranked
    }

    /// Like `rank`, for fields with several values per dive (buddies).
    static func rankMany(_ dives: [DiveLog], limit: Int? = listLength, keys: (DiveLog) -> [(String, String)]) -> [RankedItem] {
        var items: [String: RankedItem] = [:]
        for dive in dives {
            var seen = Set<String>()
            for (id, name) in keys(dive) where seen.insert(id).inserted {
                items[id, default: RankedItem(id: id, name: name, dives: 0)].dives += 1
                items[id]?.seconds += duration(dive) ?? 0
            }
        }
        let ranked = items.values.sorted { ($0.dives, $1.name) > ($1.dives, $0.name) }
        return limit.map { Array(ranked.prefix($0)) } ?? ranked
    }
}
