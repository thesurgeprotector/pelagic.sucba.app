import Foundation

/// One logged dive as a plain value: the shape manual entry, file import,
/// dive computer sync and Supabase sync all agree on.
///
/// Every stored value is metric (meters, bar, °C, liters, kilograms, seconds,
/// UTC). Every field except `id` and `startTime` is optional, so a dive can be
/// saved with nothing but a date and filled in later.
///
/// Fields are grouped the way the log form groups them, one struct per
/// collapsible section.
public struct DiveLog: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    /// Entry time (UTC). The only required field.
    public var startTime: Date
    /// A number the user typed for this dive. `nil` means "count it
    /// automatically"; see `DiveNumbering`.
    public var manualNumber: Int?
    /// Optional custom title. When empty the app shows the site name.
    public var title: String
    /// Time zone the dive happened in (IANA id, e.g. "Asia/Manila"), so a
    /// dive keeps its local time when viewed at home. Nil: unknown, show in
    /// the device's zone.
    public var timeZoneIdentifier: String?

    public var details: DiveDetails
    public var gas: DiveGas
    public var environment: DiveEnvironment
    public var gear: DiveGear
    public var location: DiveLocation
    public var people: DivePeople
    public var notes: DiveNotes
    /// Technical diving extras (Pro). Trimix mixes, doubles, stage and deco
    /// tanks (`gas.tanks` after the first) and deco stops (`details`) are
    /// part of the core model; this holds what only tech dives have.
    public var tech: DiveTech

    /// Where the dive came from, and dive computer data if any.
    public var source: DiveSource
    /// Depth/temperature/pressure samples over time (empty for most manual dives).
    public var samples: [DiveSample]
    /// Photos attached to the dive (Pro). Image files live in `PhotoStore`.
    public var photos: [DivePhoto]
    /// Species seen (free). Linked to the species list by `speciesID` when picked from it.
    public var species: [SpeciesSighting]

    public init(
        id: UUID = UUID(),
        startTime: Date,
        manualNumber: Int? = nil,
        title: String = "",
        timeZoneIdentifier: String? = nil,
        details: DiveDetails = .init(),
        gas: DiveGas = .init(),
        environment: DiveEnvironment = .init(),
        gear: DiveGear = .init(),
        location: DiveLocation = .init(),
        people: DivePeople = .init(),
        notes: DiveNotes = .init(),
        tech: DiveTech = .init(),
        source: DiveSource = .manual,
        samples: [DiveSample] = [],
        photos: [DivePhoto] = [],
        species: [SpeciesSighting] = []
    ) {
        self.id = id
        self.startTime = startTime
        self.manualNumber = manualNumber
        self.title = title
        self.timeZoneIdentifier = timeZoneIdentifier
        self.details = details
        self.gas = gas
        self.environment = environment
        self.gear = gear
        self.location = location
        self.people = people
        self.notes = notes
        self.tech = tech
        self.source = source
        self.samples = samples
        self.photos = photos
        self.species = species
    }

    private enum CodingKeys: String, CodingKey {
        case id, startTime, manualNumber, title, timeZoneIdentifier, details, gas, environment, gear, location, people, notes, tech, source, samples, photos, species
    }

    /// Decodes leniently: any section missing from older or partial JSON
    /// (other apps, older app versions) falls back to empty.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            startTime: try c.decode(Date.self, forKey: .startTime),
            manualNumber: try c.decodeIfPresent(Int.self, forKey: .manualNumber),
            title: try c.decodeIfPresent(String.self, forKey: .title) ?? "",
            timeZoneIdentifier: try c.decodeIfPresent(String.self, forKey: .timeZoneIdentifier),
            details: try c.decodeIfPresent(DiveDetails.self, forKey: .details) ?? .init(),
            gas: try c.decodeIfPresent(DiveGas.self, forKey: .gas) ?? .init(),
            environment: try c.decodeIfPresent(DiveEnvironment.self, forKey: .environment) ?? .init(),
            gear: try c.decodeIfPresent(DiveGear.self, forKey: .gear) ?? .init(),
            location: try c.decodeIfPresent(DiveLocation.self, forKey: .location) ?? .init(),
            people: try c.decodeIfPresent(DivePeople.self, forKey: .people) ?? .init(),
            notes: try c.decodeIfPresent(DiveNotes.self, forKey: .notes) ?? .init(),
            tech: try c.decodeIfPresent(DiveTech.self, forKey: .tech) ?? .init(),
            source: try c.decodeIfPresent(DiveSource.self, forKey: .source) ?? .manual,
            samples: try c.decodeIfPresent([DiveSample].self, forKey: .samples) ?? [],
            photos: try c.decodeIfPresent([DivePhoto].self, forKey: .photos) ?? [],
            species: try c.decodeIfPresent([SpeciesSighting].self, forKey: .species) ?? []
        )
    }

    /// The zone to show this dive's times in.
    public var timeZone: TimeZone {
        timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current
    }

    /// Exit time, when the duration is known.
    public var endTime: Date? {
        details.durationSeconds.map { startTime.addingTimeInterval($0) }
    }

    /// The title to show: the custom title, else the site name, else `nil`
    /// (the app then shows a localized fallback such as "Dive 12").
    public var displayTitle: String? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let site = location.siteName.trimmingCharacters(in: .whitespacesAndNewlines)
        return site.isEmpty ? nil : site
    }

    /// One line for lists: the site (unless it is already the title), the
    /// most specific place, and the country, e.g. "Blue Corner · Koror, Palau".
    public var listLocation: String? {
        let site = location.siteName.trimmingCharacters(in: .whitespacesAndNewlines)
        let showSite = !site.isEmpty && site.caseInsensitiveCompare(displayTitle ?? "") != .orderedSame
        let place = [location.region, location.city ?? "", location.stateOrRegion ?? ""]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        let country = location.resolvedCountry()?.name ?? location.country?.trimmingCharacters(in: .whitespacesAndNewlines)
        let area = [place, country].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        let parts = [showSite ? site : "", area].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

// MARK: - Dive Details

public struct DiveDetails: Codable, Sendable, Equatable {
    /// Total time underwater, entry to exit.
    public var durationSeconds: TimeInterval?
    /// Time until the start of the final ascent, if the diver tracks it.
    public var bottomTimeSeconds: TimeInterval?
    public var maxDepthMeters: Double?
    public var averageDepthMeters: Double?
    public var diveTypes: Set<DiveType>
    public var safetyStop: SafetyStop?
    public var decoStops: [DecoStop]
    /// Repetitive dive surface interval if the user typed one. Normally
    /// worked out from the previous dive instead (`SurfaceInterval`).
    public var surfaceIntervalOverrideSeconds: TimeInterval?
    /// The course a training dive counts toward.
    public var course: TrainingCourse?

    public init(
        durationSeconds: TimeInterval? = nil,
        bottomTimeSeconds: TimeInterval? = nil,
        maxDepthMeters: Double? = nil,
        averageDepthMeters: Double? = nil,
        diveTypes: Set<DiveType> = [],
        safetyStop: SafetyStop? = nil,
        decoStops: [DecoStop] = [],
        surfaceIntervalOverrideSeconds: TimeInterval? = nil,
        course: TrainingCourse? = nil
    ) {
        self.durationSeconds = durationSeconds
        self.bottomTimeSeconds = bottomTimeSeconds
        self.maxDepthMeters = maxDepthMeters
        self.averageDepthMeters = averageDepthMeters
        self.diveTypes = diveTypes
        self.safetyStop = safetyStop
        self.decoStops = decoStops
        self.surfaceIntervalOverrideSeconds = surfaceIntervalOverrideSeconds
        self.course = course
    }
}

public enum DiveType: String, Codable, Sendable, CaseIterable, Hashable {
    case boat, shore, night, drift, wreck, deep, cave, cavern, reef, wall,
         muck, ice, altitude, training, photo, freedive, pool,
         // Tagged from sunrise and sunset (SunTags); the diver can tick them too.
         dawn, dusk
}

public struct SafetyStop: Codable, Sendable, Equatable, Hashable {
    public var depthMeters: Double
    public var durationSeconds: TimeInterval
    public init(depthMeters: Double, durationSeconds: TimeInterval) {
        self.depthMeters = depthMeters
        self.durationSeconds = durationSeconds
    }

    /// The usual stop in the diver's units: 3 minutes at 5 m, or at 15 ft
    /// (4.572 m) for imperial divers, so it reads as a round number.
    public static func standard(for units: UnitPreferences) -> SafetyStop {
        let depth = units.depth == .metric ? 5 : UnitConversion.meters(fromFeet: 15)
        return SafetyStop(depthMeters: depth, durationSeconds: 180)
    }
}

public struct DecoStop: Codable, Sendable, Equatable, Hashable {
    public var depthMeters: Double
    public var durationSeconds: TimeInterval
    public init(depthMeters: Double, durationSeconds: TimeInterval) {
        self.depthMeters = depthMeters
        self.durationSeconds = durationSeconds
    }
}

// MARK: - Gas & Consumption

public struct DiveGas: Codable, Sendable, Equatable {
    /// One entry per tank breathed on this dive. Most dives have one.
    public var tanks: [TankUse]
    public init(tanks: [TankUse] = []) { self.tanks = tanks }

    /// Tanks worth showing, with their index in `tanks` (which the profile
    /// chart's colors and samples use): every tank that has a pressure, a
    /// size or a gas other than air. Empty slots that a dive computer export
    /// lists for tanks it never saw are left out. A dive whose only tanks
    /// are empty keeps its first one, so the card still shows the gas.
    public var tanksWithData: [(index: Int, tank: TankUse)] {
        let shown = tanks.enumerated().filter { $0.element.hasData }.map { (index: $0.offset, tank: $0.element) }
        if shown.isEmpty, let first = tanks.first { return [(0, first)] }
        return shown
    }

    /// The first tank, which manual entry edits.
    public var primary: TankUse? {
        get { tanks.first }
        set {
            if let newValue {
                if tanks.isEmpty { tanks = [newValue] } else { tanks[0] = newValue }
            } else if !tanks.isEmpty {
                tanks.removeFirst()
            }
        }
    }
}

public struct TankUse: Codable, Sendable, Equatable, Hashable {
    public var tank: TankSpec
    public var mix: GasMix
    public var startPressureBar: Double?
    public var endPressureBar: Double?

    public init(tank: TankSpec = .init(), mix: GasMix = .air, startPressureBar: Double? = nil, endPressureBar: Double? = nil) {
        self.tank = tank
        self.mix = mix
        self.startPressureBar = startPressureBar
        self.endPressureBar = endPressureBar
    }

    /// False for an empty slot: no pressures, no size and plain air.
    public var hasData: Bool {
        (startPressureBar ?? 0) > 0 || (endPressureBar ?? 0) > 0
            || tank.waterCapacityLiters != nil || tank.presetID != nil || mix != .air
    }

    /// The parts of a tank that repeat from dive to dive (for autofill):
    /// everything except the pressures you actually breathed.
    public var setup: TankSetup { TankSetup(tank: tank, mix: mix) }
}

/// Tank and gas without pressures. Used for "most common" suggestions.
public struct TankSetup: Codable, Sendable, Equatable, Hashable {
    public var tank: TankSpec
    public var mix: GasMix
    public init(tank: TankSpec, mix: GasMix) {
        self.tank = tank
        self.mix = mix
    }
}

public struct TankSpec: Codable, Sendable, Equatable, Hashable {
    /// Water capacity in liters (e.g. 12 L, or 11.1 L for an "AL80").
    public var waterCapacityLiters: Double?
    /// Rated working pressure in bar (e.g. 200, 207, 232, 300).
    public var workingPressureBar: Double?
    public var material: TankMaterial?
    /// Twinset / doubles: two identical cylinders breathed as one.
    public var isDoubles: Bool
    /// `TankPreset.id` when picked from the list, nil for a typed size.
    public var presetID: String?

    public init(waterCapacityLiters: Double? = nil, workingPressureBar: Double? = nil, material: TankMaterial? = nil, isDoubles: Bool = false, presetID: String? = nil) {
        self.waterCapacityLiters = waterCapacityLiters
        self.workingPressureBar = workingPressureBar
        self.material = material
        self.isDoubles = isDoubles
        self.presetID = presetID
    }

    /// Total water capacity, counting both cylinders of a twinset.
    public var totalWaterCapacityLiters: Double? {
        waterCapacityLiters.map { isDoubles ? $0 * 2 : $0 }
    }
}

public enum TankMaterial: String, Codable, Sendable, CaseIterable, Hashable {
    case aluminum, steel, carbon
}

/// Breathing gas as fractions (0...1). Nitrogen is the remainder.
public struct GasMix: Codable, Sendable, Equatable, Hashable {
    public var oxygen: Double
    public var helium: Double

    public init(oxygen: Double, helium: Double = 0) {
        self.oxygen = oxygen
        self.helium = helium
    }

    public static let air = GasMix(oxygen: 0.21)
    public static func nitrox(_ percentO2: Double) -> GasMix { GasMix(oxygen: percentO2 / 100) }

    public var nitrogen: Double { max(0, 1 - oxygen - helium) }

    public enum Kind: String, Sendable { case air, nitrox, trimix, heliox, oxygen }

    public var kind: Kind {
        if helium > 0.0005 { return nitrogen < 0.0005 ? .heliox : .trimix }
        if abs(oxygen - 0.21) < 0.005 { return .air }
        if oxygen > 0.995 { return .oxygen }
        return .nitrox
    }
}

public extension GasMix {
    /// Recreational gas: air or nitrox, no helium.
    var isRecreational: Bool { helium < 0.0005 }
}

// MARK: - Tech Diving

public struct DiveTech: Codable, Sendable, Equatable {
    /// Tech-only equipment (stage rigging, reels, spare masks, scooter…).
    public var equipment: [String]
    /// Gradient factors in percent, e.g. 30/70.
    public var gradientFactorLow: Int?
    public var gradientFactorHigh: Int?

    public init(equipment: [String] = [], gradientFactorLow: Int? = nil, gradientFactorHigh: Int? = nil) {
        self.equipment = equipment
        self.gradientFactorLow = gradientFactorLow
        self.gradientFactorHigh = gradientFactorHigh
    }
}

// MARK: - Environment

public struct DiveEnvironment: Codable, Sendable, Equatable {
    public var water: WaterType?
    public var surfaceTemperatureCelsius: Double?
    public var bottomTemperatureCelsius: Double?
    public var airTemperatureCelsius: Double?
    public var visibilityMeters: Double?
    public var current: Strength?
    public var surge: Strength?
    public var waves: Strength?
    public var weather: Weather?
    /// Weather and sea readings looked up for the dive's place and hour
    /// (Pro, see `ConditionsAutofill`). Nil until looked up.
    public var measured: MeasuredConditions?
    /// Fields above that the lookup filled in, not the diver. A lookup only
    /// ever writes empty fields or these; changing one by hand drops it
    /// from this set, so the diver's value is never overwritten.
    public var autoFilled: Set<ConditionsField>

    public init(
        water: WaterType? = nil,
        surfaceTemperatureCelsius: Double? = nil,
        bottomTemperatureCelsius: Double? = nil,
        airTemperatureCelsius: Double? = nil,
        visibilityMeters: Double? = nil,
        current: Strength? = nil,
        surge: Strength? = nil,
        waves: Strength? = nil,
        weather: Weather? = nil,
        measured: MeasuredConditions? = nil,
        autoFilled: Set<ConditionsField> = []
    ) {
        self.water = water
        self.surfaceTemperatureCelsius = surfaceTemperatureCelsius
        self.bottomTemperatureCelsius = bottomTemperatureCelsius
        self.airTemperatureCelsius = airTemperatureCelsius
        self.visibilityMeters = visibilityMeters
        self.current = current
        self.surge = surge
        self.waves = waves
        self.weather = weather
        self.measured = measured
        self.autoFilled = autoFilled
    }

    private enum CodingKeys: String, CodingKey {
        case water, surfaceTemperatureCelsius, bottomTemperatureCelsius, airTemperatureCelsius, visibilityMeters, current, surge, waves, weather, measured, autoFilled
    }

    /// Lenient: dives saved before conditions lookups have no `autoFilled`.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            water: try c.decodeIfPresent(WaterType.self, forKey: .water),
            surfaceTemperatureCelsius: try c.decodeIfPresent(Double.self, forKey: .surfaceTemperatureCelsius),
            bottomTemperatureCelsius: try c.decodeIfPresent(Double.self, forKey: .bottomTemperatureCelsius),
            airTemperatureCelsius: try c.decodeIfPresent(Double.self, forKey: .airTemperatureCelsius),
            visibilityMeters: try c.decodeIfPresent(Double.self, forKey: .visibilityMeters),
            current: try c.decodeIfPresent(Strength.self, forKey: .current),
            surge: try c.decodeIfPresent(Strength.self, forKey: .surge),
            waves: try c.decodeIfPresent(Strength.self, forKey: .waves),
            weather: try c.decodeIfPresent(Weather.self, forKey: .weather),
            measured: try c.decodeIfPresent(MeasuredConditions.self, forKey: .measured),
            autoFilled: try c.decodeIfPresent(Set<ConditionsField>.self, forKey: .autoFilled) ?? []
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(water, forKey: .water)
        try c.encodeIfPresent(surfaceTemperatureCelsius, forKey: .surfaceTemperatureCelsius)
        try c.encodeIfPresent(bottomTemperatureCelsius, forKey: .bottomTemperatureCelsius)
        try c.encodeIfPresent(airTemperatureCelsius, forKey: .airTemperatureCelsius)
        try c.encodeIfPresent(visibilityMeters, forKey: .visibilityMeters)
        try c.encodeIfPresent(current, forKey: .current)
        try c.encodeIfPresent(surge, forKey: .surge)
        try c.encodeIfPresent(waves, forKey: .waves)
        try c.encodeIfPresent(weather, forKey: .weather)
        try c.encodeIfPresent(measured, forKey: .measured)
        // Sorted so the stored JSON is stable.
        if !autoFilled.isEmpty { try c.encode(autoFilled.sorted { $0.rawValue < $1.rawValue }, forKey: .autoFilled) }
    }
}

public enum WaterType: String, Codable, Sendable, CaseIterable, Hashable {
    case salt, fresh, brackish

    /// Density in kg/m³ used for depth/pressure maths. Salt 1025 and fresh
    /// 1000 are the common dive computer conventions (EN13319 uses 1020).
    public var densityKgPerCubicMeter: Double {
        switch self {
        case .salt: 1025
        case .fresh: 1000
        case .brackish: 1012.5
        }
    }
}

public enum Strength: String, Codable, Sendable, CaseIterable, Hashable {
    case none, light, moderate, strong
}

public enum Weather: String, Codable, Sendable, CaseIterable, Hashable {
    case sunny, partlyCloudy, overcast, rain, windy, storm
}

// MARK: - Gear

/// Gear worn on this dive, typed by hand. Free for everyone. Pro's gear
/// locker links locker items by id on top of this for usage tracking.
public struct DiveGear: Codable, Sendable, Equatable {
    public var weightKilograms: Double?
    public var suit: ExposureSuit?
    public var bcd: String
    public var regulator: String
    /// Every computer worn on the dive (main first). Many divers wear a backup.
    public var computers: [String]
    /// Cameras, housings and lights for photo or video.
    public var cameras: [String]
    public var other: [String]
    /// Gear locker item ids (Pro). Empty for free users.
    public var lockerItemIDs: [UUID]

    public init(
        weightKilograms: Double? = nil,
        suit: ExposureSuit? = nil,
        bcd: String = "",
        regulator: String = "",
        computer: String = "",
        computers: [String] = [],
        cameras: [String] = [],
        other: [String] = [],
        lockerItemIDs: [UUID] = []
    ) {
        self.weightKilograms = weightKilograms
        self.suit = suit
        self.bcd = bcd
        self.regulator = regulator
        self.computers = computer.isEmpty ? computers : [computer] + computers.filter { $0 != computer }
        self.cameras = cameras
        self.other = other
        self.lockerItemIDs = lockerItemIDs
    }

    /// The main computer ("" when none). Setting it replaces the main one
    /// and keeps any backups.
    public var computer: String {
        get { computers.first ?? "" }
        set {
            let rest = computers.dropFirst()
            computers = newValue.isEmpty ? Array(rest) : [newValue] + rest
        }
    }

    private enum CodingKeys: String, CodingKey {
        case weightKilograms, suit, bcd, regulator, computers, computer, cameras, other, lockerItemIDs
    }

    /// Lenient: older payloads stored a single `computer`.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weightKilograms = try c.decodeIfPresent(Double.self, forKey: .weightKilograms)
        suit = try c.decodeIfPresent(ExposureSuit.self, forKey: .suit)
        bcd = try c.decodeIfPresent(String.self, forKey: .bcd) ?? ""
        regulator = try c.decodeIfPresent(String.self, forKey: .regulator) ?? ""
        if let list = try c.decodeIfPresent([String].self, forKey: .computers) {
            computers = list
        } else {
            let single = try c.decodeIfPresent(String.self, forKey: .computer) ?? ""
            computers = single.isEmpty ? [] : [single]
        }
        cameras = try c.decodeIfPresent([String].self, forKey: .cameras) ?? []
        other = try c.decodeIfPresent([String].self, forKey: .other) ?? []
        lockerItemIDs = try c.decodeIfPresent([UUID].self, forKey: .lockerItemIDs) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(weightKilograms, forKey: .weightKilograms)
        try c.encodeIfPresent(suit, forKey: .suit)
        try c.encode(bcd, forKey: .bcd)
        try c.encode(regulator, forKey: .regulator)
        try c.encode(computers, forKey: .computers)
        try c.encode(cameras, forKey: .cameras)
        try c.encode(other, forKey: .other)
        try c.encode(lockerItemIDs, forKey: .lockerItemIDs)
    }
}

public struct ExposureSuit: Codable, Sendable, Equatable, Hashable {
    public var kind: Kind
    /// Neoprene thickness in millimeters (wetsuits, semi-drys).
    public var thicknessMillimeters: Double?

    public init(kind: Kind, thicknessMillimeters: Double? = nil) {
        self.kind = kind
        self.thicknessMillimeters = thicknessMillimeters
    }

    public enum Kind: String, Codable, Sendable, CaseIterable, Hashable {
        case none, rashGuard, shorty, wetsuit, semiDry, drysuit
    }
}

// MARK: - Location

public struct DiveLocation: Codable, Sendable, Equatable {
    /// Free-text site name. The site registry links `siteID` on top.
    public var siteName: String
    public var siteID: UUID?
    public var coordinate: Coordinate?
    /// Country name as typed or imported, e.g. "Thailand".
    public var country: String?
    /// State, province or region, e.g. "Baja California".
    public var stateOrRegion: String?
    /// City or town, e.g. "San Diego".
    public var city: String?
    /// Anything more specific: island, bay, reef system.
    public var region: String
    /// ISO 3166-1 alpha-2 country code, e.g. "PH", when known.
    public var countryCode: String?
    /// Dive shop, liveaboard or boat.
    public var operatorName: String

    public init(siteName: String = "", siteID: UUID? = nil, coordinate: Coordinate? = nil, country: String? = nil, stateOrRegion: String? = nil, city: String? = nil, region: String = "", countryCode: String? = nil, operatorName: String = "") {
        self.siteName = siteName
        self.siteID = siteID
        self.coordinate = coordinate
        self.country = country
        self.stateOrRegion = stateOrRegion
        self.city = city
        self.region = region
        self.countryCode = countryCode
        self.operatorName = operatorName
    }

    public var isEmpty: Bool {
        siteName.isEmpty && siteID == nil && coordinate == nil && region.isEmpty && countryCode == nil && operatorName.isEmpty
            && (country ?? "").isEmpty && (stateOrRegion ?? "").isEmpty && (city ?? "").isEmpty
    }

    /// "Area, City, State, Country", skipping blanks.
    public var placeDescription: String {
        [region, city ?? "", stateOrRegion ?? "", country ?? ""]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    /// The same site with the dive-specific part (operator) left out.
    public var site: DiveLocation {
        var copy = self
        copy.operatorName = ""
        return copy
    }
}

/// WGS84 coordinate. Kept free of CoreLocation so it ports to Android/web.
public struct Coordinate: Codable, Sendable, Equatable, Hashable {
    public var latitude: Double
    public var longitude: Double
    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

// MARK: - People

public struct DivePeople: Codable, Sendable, Equatable {
    /// Buddy names as typed. Friend tagging (user ids) comes with social.
    public var buddies: [String]
    /// Guide or instructor.
    public var guide: String
    /// The guide's dive center or company.
    public var guideCenter: String?
    /// The agency the instructor number belongs to.
    public var guideAgency: TrainingAgency?
    /// The agency's instructor or professional number, as typed.
    public var guideNumber: String?
    /// Guide or instructor (Serge, 2026-12-23). Nil on older dives, shown
    /// as a guide.
    public var guideRole: GuideRole?
    /// The certification in the diver's profile this instructor taught,
    /// by `Certification.id`. Only for instructors.
    public var certificationID: UUID?

    public enum GuideRole: String, Codable, Sendable, CaseIterable {
        case guide, instructor
    }

    public init(buddies: [String] = [], guide: String = "", guideCenter: String? = nil, guideAgency: TrainingAgency? = nil, guideNumber: String? = nil, guideRole: GuideRole? = nil, certificationID: UUID? = nil) {
        self.buddies = buddies
        self.guide = guide
        self.guideCenter = guideCenter
        self.guideAgency = guideAgency
        self.guideNumber = guideNumber
        self.guideRole = guideRole
        self.certificationID = certificationID
    }

    /// The certification this dive's instructor taught, if it is still
    /// in `certifications` and the guide is an instructor.
    public func certification(in certifications: [Certification]) -> Certification? {
        guard guideRole == .instructor, let certificationID else { return nil }
        return certifications.first { $0.id == certificationID }
    }
}

// MARK: - Notes

public struct DiveNotes: Codable, Sendable, Equatable {
    public var text: String
    /// 1 to 5 stars, or nil for unrated.
    public var rating: Int?
    public var tags: [String]

    public init(text: String = "", rating: Int? = nil, tags: [String] = []) {
        self.text = text
        self.rating = rating.map { min(5, max(1, $0)) }
        self.tags = tags
    }
}
