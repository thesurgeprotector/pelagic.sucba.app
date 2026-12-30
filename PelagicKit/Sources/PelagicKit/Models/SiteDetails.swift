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

/// A named dive within a larger site, such as one section of a long reef.
/// Metric: meters.
public struct SiteSpot: Codable, Sendable, Equatable, Hashable {
    public var name: String
    public var depthMinMeters: Double?
    public var depthMaxMeters: Double?
    /// What makes this part of the site worth a dive.
    public var note: String?

    public init(name: String, depthMinMeters: Double? = nil, depthMaxMeters: Double? = nil, note: String? = nil) {
        self.name = name
        self.depthMinMeters = depthMinMeters
        self.depthMaxMeters = depthMaxMeters
        self.note = note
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
    /// Named dives within the site, in the order a diver meets them.
    public var spots: [SiteSpot]
    /// URLs backing these details.
    public var sources: [String]

    public init(summary: String? = nil, commonlySeen: [String] = [], access: [SiteAccess] = [], bestMonths: [Int] = [], yearRound: Bool = false, level: DiverLevel? = nil, specialties: [SiteSpecialty] = [], depthMinMeters: Double? = nil, depthMaxMeters: Double? = nil, waterTempMinC: Double? = nil, waterTempMaxC: Double? = nil, visibilityMinMeters: Double? = nil, visibilityMaxMeters: Double? = nil, current: CurrentStrength? = nil, nitroxRecommended: Bool? = nil, hazards: [String] = [], entryNotes: String? = nil, parkRules: String? = nil, gettingThere: String? = nil, diveShops: [SiteShop] = [], spots: [SiteSpot] = [], sources: [String] = []) {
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
        self.spots = spots
        self.sources = sources
    }

    private enum CodingKeys: String, CodingKey {
        case summary, commonlySeen, access, bestMonths, yearRound, level, specialties
        case depthMinMeters, depthMaxMeters, waterTempMinC, waterTempMaxC, visibilityMinMeters, visibilityMaxMeters
        case current, nitroxRecommended, hazards, entryNotes, parkRules, gettingThere, diveShops, spots, sources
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
        spots = try c.decodeIfPresent([SiteSpot].self, forKey: .spots) ?? []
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

public extension UnitPreferences {
    /// Converts the metric measurements written in researched prose
    /// ("rim at about 10 m", "70 km offshore", "20–22 °C", "34 km²") to
    /// the user's units, so the text matches the Conditions rows. Site
    /// text is always written in metric; it is returned as is for a
    /// metric user. Ranges keep their separator ("30–35 m" -> "98–115 ft").
    func localizingMeasurements(in text: String) -> String {
        let regex = Self.measurementPattern
        let ns = text as NSString
        var result = ""
        var cursor = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let unit = ns.substring(with: match.range(at: 4))
            guard let low = Self.number(ns.substring(with: match.range(at: 1))) else { continue }
            let high = match.range(at: 3).location == NSNotFound ? nil : Self.number(ns.substring(with: match.range(at: 3)))
            guard let converted = convert(low: low, high: high,
                                          separator: match.range(at: 2).location == NSNotFound ? nil : ns.substring(with: match.range(at: 2)),
                                          unit: unit) else { continue }
            result += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            result += converted
            cursor = match.range.location + match.range.length
        }
        result += ns.substring(from: cursor)
        return result
    }

    private static let measurementPattern = try! NSRegularExpression(
        pattern: #"(\d[\d,]*(?:\.\d+)?)(?:\s?(–|-|to)\s?(\d[\d,]*(?:\.\d+)?))?\s?(km²|km|m|°C)(?![\p{L}\d²])"#)

    private static func number(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: ""))
    }

    /// nil when the user's unit for this measure is metric (keep the text).
    private func convert(low: Double, high: Double?, separator: String?, unit: String) -> String? {
        let value: (Double) -> String
        let symbol: String
        switch unit {
        case "m":
            guard depth == .imperial else { return nil }
            value = { Self.format(UnitConversion.feet(fromMeters: $0), roundTo: $0 >= 30 ? 10 : 1) }
            symbol = "ft"
        case "km":
            guard depth == .imperial else { return nil }
            value = { km in
                let miles = km / 1.609344
                return miles < 10 ? Self.format(miles, decimals: 1) : Self.format(miles, roundTo: 1)
            }
            symbol = "mi"
        case "km²":
            guard depth == .imperial else { return nil }
            value = { Self.format($0 / 2.589988110336, roundTo: 1) }
            symbol = "mi²"
        case "°C":
            guard temperature == .fahrenheit else { return nil }
            value = { Self.format(UnitConversion.fahrenheit(fromCelsius: $0), roundTo: 1) }
            symbol = "°F"
        default:
            return nil
        }
        if let high, let separator {
            let spaced = separator == "to" ? " to " : separator
            return "\(value(low))\(spaced)\(value(high)) \(symbol)"
        }
        return "\(value(low)) \(symbol)"
    }

    private static func format(_ value: Double, roundTo step: Double) -> String {
        let rounded = (value / step).rounded() * step
        return rounded.formatted(.number.precision(.fractionLength(0)))
    }

    private static func format(_ value: Double, decimals: Int) -> String {
        value.formatted(.number.precision(.fractionLength(0...decimals)))
    }
}
