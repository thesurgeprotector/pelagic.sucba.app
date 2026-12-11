import Foundation

/// How divers get to a site.
public enum SiteAccess: String, Codable, Sendable, CaseIterable {
    case shore, boat, liveaboard

    public var title: String {
        switch self {
        case .shore: String(localized: "Shore")
        case .boat: String(localized: "Day boat")
        case .liveaboard: String(localized: "Liveaboard")
        }
    }

    public var symbol: String {
        switch self {
        case .shore: "figure.walk"
        case .boat: "sailboat"
        case .liveaboard: "ferry"
        }
    }
}

/// The lowest certification a site is commonly recommended for.
public enum DiverLevel: String, Codable, Sendable, CaseIterable {
    case openWater = "open_water"
    case advanced
    case tech

    public var title: String {
        switch self {
        case .openWater: String(localized: "Open Water or higher")
        case .advanced: String(localized: "Advanced Open Water or higher")
        case .tech: String(localized: "Technical diver")
        }
    }
}

/// Training that helps at a site, beyond the level.
public enum SiteSpecialty: String, Codable, Sendable, CaseIterable {
    case deep, wreck, drift, night, cavern, cave
    case drySuit = "dry_suit"
    case nitrox, boat, altitude, sidemount

    public var title: String {
        switch self {
        case .deep: String(localized: "Deep")
        case .wreck: String(localized: "Wreck")
        case .drift: String(localized: "Drift")
        case .night: String(localized: "Night")
        case .cavern: String(localized: "Cavern")
        case .cave: String(localized: "Cave")
        case .drySuit: String(localized: "Dry suit")
        case .nitrox: String(localized: "Nitrox")
        case .boat: String(localized: "Boat")
        case .altitude: String(localized: "Altitude")
        case .sidemount: String(localized: "Sidemount")
        }
    }
}

/// Typical current at a site.
public enum CurrentStrength: String, Codable, Sendable, CaseIterable {
    case none, mild, moderate, strong, variable

    public var title: String {
        switch self {
        case .none: String(localized: "Little or none")
        case .mild: String(localized: "Mild")
        case .moderate: String(localized: "Moderate")
        case .strong: String(localized: "Strong")
        case .variable: String(localized: "Varies, can be strong")
        }
    }
}

/// A dive shop or operator that runs trips to a site.
public struct SiteShop: Codable, Sendable, Equatable, Hashable {
    public var name: String
    public var url: String?

    public init(name: String, url: String? = nil) {
        self.name = name
        self.url = url
    }
}

/// What a diver wants to know before diving a site. Every value is
/// optional, and filled only from the sources listed with it.
/// Metric: meters and °C.
public struct SiteDetails: Codable, Sendable, Equatable, Hashable {
    /// Why the site is notable.
    public var summary: String?
    /// Marine life and features commonly seen.
    public var commonlySeen: [String]
    public var access: [SiteAccess]
    /// Best months, 1 = January. Empty when not known.
    public var bestMonths: [Int]
    /// Good all year (bestMonths may still name the peak).
    public var yearRound: Bool
    public var level: DiverLevel?
    public var specialties: [SiteSpecialty]
    public var depthMinMeters: Double?
    public var depthMaxMeters: Double?
    public var waterTempMinC: Double?
    public var waterTempMaxC: Double?
    public var visibilityMinMeters: Double?
    public var visibilityMaxMeters: Double?
    public var current: CurrentStrength?
    public var nitroxRecommended: Bool?
    /// Things to watch for: down currents, boat traffic, depth.
    public var hazards: [String]
    /// How you get in and out of the water.
    public var entryNotes: String?
    /// Marine park, permits, fees and seasonal closures.
    public var parkRules: String?
    /// Nearest town or airport, or "liveaboard only".
    public var gettingThere: String?
    public var diveShops: [SiteShop]
    /// URLs backing these details.
    public var sources: [String]

    public init(summary: String? = nil, commonlySeen: [String] = [], access: [SiteAccess] = [], bestMonths: [Int] = [], yearRound: Bool = false, level: DiverLevel? = nil, specialties: [SiteSpecialty] = [], depthMinMeters: Double? = nil, depthMaxMeters: Double? = nil, waterTempMinC: Double? = nil, waterTempMaxC: Double? = nil, visibilityMinMeters: Double? = nil, visibilityMaxMeters: Double? = nil, current: CurrentStrength? = nil, nitroxRecommended: Bool? = nil, hazards: [String] = [], entryNotes: String? = nil, parkRules: String? = nil, gettingThere: String? = nil, diveShops: [SiteShop] = [], sources: [String] = []) {
        self.summary = summary
        self.commonlySeen = commonlySeen
        self.access = access
        self.bestMonths = bestMonths
        self.yearRound = yearRound
        self.level = level
        self.specialties = specialties
        self.depthMinMeters = depthMinMeters
        self.depthMaxMeters = depthMaxMeters
        self.waterTempMinC = waterTempMinC
        self.waterTempMaxC = waterTempMaxC
        self.visibilityMinMeters = visibilityMinMeters
        self.visibilityMaxMeters = visibilityMaxMeters
        self.current = current
        self.nitroxRecommended = nitroxRecommended
        self.hazards = hazards
        self.entryNotes = entryNotes
        self.parkRules = parkRules
        self.gettingThere = gettingThere
        self.diveShops = diveShops
        self.sources = sources
    }

    private enum CodingKeys: String, CodingKey {
        case summary, commonlySeen, access, bestMonths, yearRound, level, specialties
        case depthMinMeters, depthMaxMeters, waterTempMinC, waterTempMaxC, visibilityMinMeters, visibilityMaxMeters
        case current, nitroxRecommended, hazards, entryNotes, parkRules, gettingThere, diveShops, sources
    }

    /// Missing keys read as empty, so older and partial rows decode.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        summary = try c.decodeIfPresent(String.self, forKey: .summary)
        commonlySeen = try c.decodeIfPresent([String].self, forKey: .commonlySeen) ?? []
        access = try c.decodeIfPresent([SiteAccess].self, forKey: .access) ?? []
        bestMonths = try c.decodeIfPresent([Int].self, forKey: .bestMonths) ?? []
        yearRound = try c.decodeIfPresent(Bool.self, forKey: .yearRound) ?? false
        level = try c.decodeIfPresent(DiverLevel.self, forKey: .level)
        specialties = try c.decodeIfPresent([SiteSpecialty].self, forKey: .specialties) ?? []
        depthMinMeters = try c.decodeIfPresent(Double.self, forKey: .depthMinMeters)
        depthMaxMeters = try c.decodeIfPresent(Double.self, forKey: .depthMaxMeters)
        waterTempMinC = try c.decodeIfPresent(Double.self, forKey: .waterTempMinC)
        waterTempMaxC = try c.decodeIfPresent(Double.self, forKey: .waterTempMaxC)
        visibilityMinMeters = try c.decodeIfPresent(Double.self, forKey: .visibilityMinMeters)
        visibilityMaxMeters = try c.decodeIfPresent(Double.self, forKey: .visibilityMaxMeters)
        current = try c.decodeIfPresent(CurrentStrength.self, forKey: .current)
        nitroxRecommended = try c.decodeIfPresent(Bool.self, forKey: .nitroxRecommended)
        hazards = try c.decodeIfPresent([String].self, forKey: .hazards) ?? []
        entryNotes = try c.decodeIfPresent(String.self, forKey: .entryNotes)
        parkRules = try c.decodeIfPresent(String.self, forKey: .parkRules)
        gettingThere = try c.decodeIfPresent(String.self, forKey: .gettingThere)
        diveShops = try c.decodeIfPresent([SiteShop].self, forKey: .diveShops) ?? []
        sources = try c.decodeIfPresent([String].self, forKey: .sources) ?? []
    }

    // MARK: Display text

    /// "Year round", "Year round, best Apr–Jun", "Mar–May, Sep–Nov", or nil.
    /// Runs of months wrap around the year end ("Nov–Feb").
    public func seasonText(calendar: Calendar = Calendar(identifier: .gregorian), locale: Locale = .current) -> String? {
        let months = Array(Set(bestMonths.filter { (1...12).contains($0) })).sorted()
        let runs = SiteDetails.monthRuns(months)
        var formatter = calendar
        formatter.locale = locale
        let names = formatter.shortMonthSymbols
        let runText = runs.map { run in
            run.count == 1 ? names[run[0] - 1] : "\(names[run.first! - 1])–\(names[run.last! - 1])"
        }.joined(separator: ", ")
        if yearRound {
            return runText.isEmpty || months.count == 12 ? String(localized: "Year round") : String(localized: "Year round, best \(runText)")
        }
        if months.count == 12 { return String(localized: "Year round") }
        return runText.isEmpty ? nil : runText
    }

    /// Consecutive months grouped, joining December to January.
    static func monthRuns(_ sorted: [Int]) -> [[Int]] {
        guard !sorted.isEmpty else { return [] }
        var runs: [[Int]] = []
        for month in sorted {
            if let last = runs.last?.last, month == last + 1 { runs[runs.count - 1].append(month) } else { runs.append([month]) }
        }
        if runs.count > 1, runs.first?.first == 1, runs.last?.last == 12 {
            runs[0] = runs.removeLast() + runs[0]
        }
        return runs
    }

    /// True when nothing is filled in yet.
    public var isEmpty: Bool { self == SiteDetails() }
}

public extension UnitPreferences {
    /// "5–30 m", "up to 30 m", "from 5 m" in the user's length unit, whole numbers.
    func lengthRangeText(min: Double?, max: Double?) -> String? {
        rangeText(min.map(displayLength), max.map(displayLength), symbol: lengthSymbol)
    }

    /// "24–29 °C" in the user's temperature unit, whole degrees.
    func temperatureRangeText(min: Double?, max: Double?) -> String? {
        rangeText(min.map(displayTemperature), max.map(displayTemperature), symbol: temperatureSymbol)
    }

    private func rangeText(_ low: Double?, _ high: Double?, symbol: String) -> String? {
        let fmt: (Double) -> String = { $0.formatted(.number.precision(.fractionLength(0))) }
        switch (low, high) {
        case let (low?, high?) where fmt(low) == fmt(high): return "\(fmt(low)) \(symbol)"
        case let (low?, high?): return "\(fmt(low))–\(fmt(high)) \(symbol)"
        case let (nil, high?): return String(localized: "up to \(fmt(high)) \(symbol)")
        case let (low?, nil): return String(localized: "from \(fmt(low)) \(symbol)")
        default: return nil
        }
    }
}
