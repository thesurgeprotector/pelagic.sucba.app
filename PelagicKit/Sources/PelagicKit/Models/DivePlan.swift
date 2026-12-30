import Foundation

/// A dive the diver means to do: where, when, how deep and long, and with
/// what. Kept apart from logged dives, so plans never count in the dive
/// number, stats or stamps. Metric and UTC; synced through `dive_plans`.
public struct DivePlan: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var location: DiveLocation
    /// Planned entry time (UTC).
    public var startTime: Date
    /// The place's zone once known, else the zone the plan was made in.
    public var timeZoneIdentifier: String?
    public var maxDepthMeters: Double?
    public var averageDepthMeters: Double?
    /// Typed by the diver. Nil: worked out by `DiveSchedule`.
    public var durationSeconds: TimeInterval?
    /// The main tank, its gas and the pressure it should start with.
    public var tank: TankUse
    /// A breathing rate the diver typed (L/min at the surface). Nil: use the logbook's.
    public var rmvLitersPerMinute: Double?
    public var water: WaterType
    /// How cautious the no-stop limits are.
    public var caution: DiveCaution
    /// The dives after the first, in order. The first dive is this plan's
    /// own depth, time, tank and `loggedDiveID`, as it was before a plan
    /// could hold several.
    public var moreDives: [PlannedDive]
    public var gear: DiveGear
    public var buddies: [String]
    public var notes: String
    /// Things to bring beyond the gear.
    public var extraItems: [String]
    /// `PackingItem.id`s ticked off.
    public var packed: Set<String>
    public var createdAt: Date
    /// The logged dive the first dive became.
    public var loggedDiveID: UUID?

    public init(id: UUID = UUID(), location: DiveLocation = DiveLocation(), startTime: Date, timeZoneIdentifier: String? = nil, maxDepthMeters: Double? = nil, averageDepthMeters: Double? = nil, durationSeconds: TimeInterval? = nil, tank: TankUse = TankUse(), rmvLitersPerMinute: Double? = nil, water: WaterType = .salt, caution: DiveCaution = .medium, moreDives: [PlannedDive] = [], gear: DiveGear = DiveGear(), buddies: [String] = [], notes: String = "", extraItems: [String] = [], packed: Set<String> = [], createdAt: Date = .now, loggedDiveID: UUID? = nil) {
        self.id = id
        self.location = location
        self.startTime = startTime
        self.timeZoneIdentifier = timeZoneIdentifier
        self.maxDepthMeters = maxDepthMeters
        self.averageDepthMeters = averageDepthMeters
        self.durationSeconds = durationSeconds
        self.tank = tank
        self.rmvLitersPerMinute = rmvLitersPerMinute
        self.water = water
        self.caution = caution
        self.moreDives = moreDives
        self.gear = gear
        self.buddies = buddies
        self.notes = notes
        self.extraItems = extraItems
        self.packed = packed
        self.createdAt = createdAt
        self.loggedDiveID = loggedDiveID
    }

    public var timeZone: TimeZone { timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current }

    /// The site, else the most specific place typed. Nil when neither is set.
    public var title: String? {
        let site = location.siteName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !site.isEmpty { return site }
        let place = location.placeDescription
        return place.isEmpty ? nil : place
    }

    public func coordinate(registry: DiveSiteRegistry) -> Coordinate? {
        location.coordinate ?? registry.site(for: location)?.coordinate
    }

    // MARK: Making and using plans

    /// A new plan at a place: tomorrow at 9:00, with the diver's usual tank,
    /// water, and the gear a new dive would start with.
    public static func new(at location: DiveLocation = DiveLocation(), history: [DiveLog], gear: DiveGear?, now: Date = .now, timeZone: TimeZone = .current) -> DivePlan {
        let zone = location.coordinate.flatMap { roughZone(at: $0, unlessNear: timeZone, now: now) } ?? timeZone
        let usual = DiveAutofill.suggestions(from: history)
        let setup = usual.tankSetup
        return DivePlan(
            location: location,
            startTime: defaultStart(now: now, timeZone: zone),
            timeZoneIdentifier: zone.identifier,
            tank: TankUse(tank: setup?.tank ?? TankSpec(), mix: setup?.mix ?? .air, startPressureBar: usual.startPressureBar ?? setup?.tank.workingPressureBar),
            water: usual.water ?? .salt,
            gear: gear ?? DiveGear(),
            createdAt: now
        )
    }

    /// Tomorrow at 9:00 on that zone's clock.
    public static func defaultStart(now: Date, timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }

    /// Whole hours from the longitude, until a forecast gives the real zone.
    /// Nil when that is within two hours of `zone`, which is then the better
    /// guess. Keeps "tomorrow" from being yesterday across the world.
    static func roughZone(at coordinate: Coordinate, unlessNear zone: TimeZone, now: Date) -> TimeZone? {
        let rough = SiteForecast(coordinate: coordinate, hours: []).timeZone
        return abs(rough.secondsFromGMT(for: now) - zone.secondsFromGMT(for: now)) <= 7_200 ? nil : rough
    }

    /// After the place changed: a start the diver hasn't touched becomes
    /// tomorrow at 9:00 there; one they chose keeps its clock time.
    public func movedToPlace(untouchedStart: Bool, now: Date = .now) -> DivePlan {
        guard let coordinate = location.coordinate, let zone = Self.roughZone(at: coordinate, unlessNear: timeZone, now: now) else { return self }
        var result = placed(in: zone) ?? self
        if untouchedStart { result.startTime = Self.defaultStart(now: now, timeZone: zone) }
        return result
    }

    /// The plan in its place's zone, keeping the clock time the diver chose
    /// (9:00 stays 9:00 there). Nil when nothing changes.
    public func placed(in zone: TimeZone) -> DivePlan? {
        guard timeZoneIdentifier != zone.identifier else { return nil }
        var result = self
        result.startTime = DiveTimeZone.sameClockTime(startTime, from: timeZone, to: zone)
        result.timeZoneIdentifier = zone.identifier
        return result
    }

    /// The dive to log afterwards: the first one, or a later one with its
    /// planned start. Place, time, gear, gas, buddies and notes come from the
    /// plan. Depth, dive time and end pressure stay empty: a plan isn't what
    /// happened.
    public func draftLog(of planned: PlannedDive? = nil, start: Date? = nil) -> DiveLog {
        var dive = DiveLog(startTime: start ?? startTime, timeZoneIdentifier: timeZoneIdentifier)
        dive.location = planned?.location ?? location
        dive.gear = gear
        dive.environment.water = water
        dive.people.buddies = buddies
        dive.notes.text = notes
        var used = planned?.tank ?? tank
        used.endPressureBar = nil
        if used.hasData { dive.gas.tanks = [used] }
        return dive
    }

    // MARK: Dives

    /// Every dive in order. The first has the plan's own id.
    public var dives: [PlannedDive] {
        [PlannedDive(id: id, surfaceIntervalSeconds: 0, maxDepthMeters: maxDepthMeters, averageDepthMeters: averageDepthMeters,
                     durationSeconds: durationSeconds, tank: tank, loggedDiveID: loggedDiveID)] + moreDives
    }

    /// Another dive an hour after the last, no deeper than it, with a fresh
    /// tank of the same gas.
    public mutating func addDive() {
        guard let last = dives.last else { return }
        moreDives.append(PlannedDive(maxDepthMeters: last.maxDepthMeters, averageDepthMeters: last.averageDepthMeters, tank: last.tank))
    }

    public mutating func setLogged(_ logID: UUID, for plannedID: UUID) {
        if plannedID == id { loggedDiveID = logID }
        if let index = moreDives.firstIndex(where: { $0.id == plannedID }) { moreDives[index].loggedDiveID = logID }
    }

    /// Every dive of the plan is in the log.
    public var isLogged: Bool { dives.allSatisfy { $0.loggedDiveID != nil } }

    /// A plan stays "coming up" until this long after its start, so it is
    /// still at hand on the boat.
    public static let upcomingGrace: TimeInterval = 12 * 3_600

    public func isUpcoming(now: Date = .now) -> Bool {
        !isLogged && startTime.addingTimeInterval(Self.upcomingGrace) > now
    }

    /// Soonest first.
    public static func upcoming(_ plans: [DivePlan], now: Date = .now) -> [DivePlan] {
        plans.filter { $0.isUpcoming(now: now) }.sorted { $0.startTime < $1.startTime }
    }

    /// Plans whose day has passed or that were logged, latest first.
    public static func past(_ plans: [DivePlan], now: Date = .now) -> [DivePlan] {
        plans.filter { !$0.isUpcoming(now: now) }.sorted { $0.startTime > $1.startTime }
    }

    // MARK: Coding

    private enum CodingKeys: String, CodingKey {
        case id, location, startTime, timeZoneIdentifier, maxDepthMeters, averageDepthMeters, durationSeconds, tank, rmvLitersPerMinute, water, caution, moreDives, gear, buddies, notes, extraItems, packed, createdAt, loggedDiveID
    }

    /// Missing keys read as empty, so rows from newer or older apps decode.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            location: try c.decodeIfPresent(DiveLocation.self, forKey: .location) ?? DiveLocation(),
            startTime: try c.decode(Date.self, forKey: .startTime),
            timeZoneIdentifier: try c.decodeIfPresent(String.self, forKey: .timeZoneIdentifier),
            maxDepthMeters: try c.decodeIfPresent(Double.self, forKey: .maxDepthMeters),
            averageDepthMeters: try c.decodeIfPresent(Double.self, forKey: .averageDepthMeters),
            durationSeconds: try c.decodeIfPresent(Double.self, forKey: .durationSeconds),
            tank: try c.decodeIfPresent(TankUse.self, forKey: .tank) ?? TankUse(),
            rmvLitersPerMinute: try c.decodeIfPresent(Double.self, forKey: .rmvLitersPerMinute),
            water: (try? c.decodeIfPresent(WaterType.self, forKey: .water)) ?? .salt,
            caution: (try? c.decodeIfPresent(DiveCaution.self, forKey: .caution)) ?? .medium,
            moreDives: try c.decodeIfPresent([PlannedDive].self, forKey: .moreDives) ?? [],
            gear: try c.decodeIfPresent(DiveGear.self, forKey: .gear) ?? DiveGear(),
            buddies: try c.decodeIfPresent([String].self, forKey: .buddies) ?? [],
            notes: try c.decodeIfPresent(String.self, forKey: .notes) ?? "",
            extraItems: try c.decodeIfPresent([String].self, forKey: .extraItems) ?? [],
            packed: try c.decodeIfPresent(Set<String>.self, forKey: .packed) ?? [],
            createdAt: try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .distantPast,
            loggedDiveID: try c.decodeIfPresent(UUID.self, forKey: .loggedDiveID)
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(location, forKey: .location)
        try c.encode(startTime, forKey: .startTime)
        try c.encodeIfPresent(timeZoneIdentifier, forKey: .timeZoneIdentifier)
        try c.encodeIfPresent(maxDepthMeters, forKey: .maxDepthMeters)
        try c.encodeIfPresent(averageDepthMeters, forKey: .averageDepthMeters)
        try c.encodeIfPresent(durationSeconds, forKey: .durationSeconds)
        try c.encode(tank, forKey: .tank)
        try c.encodeIfPresent(rmvLitersPerMinute, forKey: .rmvLitersPerMinute)
        try c.encode(water, forKey: .water)
        try c.encode(caution, forKey: .caution)
        try c.encode(moreDives, forKey: .moreDives)
        try c.encode(gear, forKey: .gear)
        try c.encode(buddies, forKey: .buddies)
        try c.encode(notes, forKey: .notes)
        try c.encode(extraItems, forKey: .extraItems)
        // Sorted so the stored JSON is stable.
        try c.encode(packed.sorted(), forKey: .packed)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(loggedDiveID, forKey: .loggedDiveID)
    }
}

/// One line of a plan's packing checklist.
public struct PackingItem: Sendable, Equatable, Identifiable {
    public enum Content: Sendable, Equatable {
        case suit(ExposureSuit)
        /// The dive's number, when the plan has several.
        case tank(TankUse, dive: Int?)
        case weight(kilograms: Double)
        case gear(GearKind, String)
        case extra(String)
    }

    /// Stable while the item stays the same, so ticks survive edits.
    public var id: String
    public var content: Content

    /// The checklist: the plan's gear in the order divers put it on, linked
    /// locker items the typed gear doesn't name, then the diver's extras.
    /// The same thing is listed once, ignoring case.
    public static func list(for plan: DivePlan, locker: [GearLockerItem] = []) -> [PackingItem] {
        var items: [PackingItem] = []
        var seen = Set<String>()
        func add(_ id: String, _ content: Content) {
            if seen.insert(id).inserted { items.append(PackingItem(id: id, content: content)) }
        }
        func addGear(_ kind: GearKind, _ name: String) {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { add("gear:" + trimmed.lowercased(), .gear(kind, trimmed)) }
        }
        let gear = plan.gear
        if let suit = gear.suit, suit.kind != .none { add("suit", .suit(suit)) }
        addGear(.bcd, gear.bcd)
        addGear(.regulator, gear.regulator)
        gear.computers.forEach { addGear(.computer, $0) }
        for (index, dive) in plan.dives.enumerated() where dive.tank.hasData {
            add(index == 0 ? "tank" : "tank:" + dive.id.uuidString, .tank(dive.tank, dive: plan.moreDives.isEmpty ? nil : index + 1))
        }
        if let weight = gear.weightKilograms, weight > 0 { add("weight", .weight(kilograms: weight)) }
        for item in locker where gear.lockerItemIDs.contains(item.id) {
            // The suit and tank lines above already stand for these.
            if item.kind == .suit, gear.suit != nil { continue }
            if item.kind == .tank, plan.dives.contains(where: \.tank.hasData) { continue }
            addGear(item.kind, item.name)
        }
        gear.cameras.forEach { addGear(.camera, $0) }
        gear.other.forEach { addGear(.other, $0) }
        for extra in plan.extraItems {
            let trimmed = extra.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { add("extra:" + trimmed.lowercased(), .extra(trimmed)) }
        }
        return items
    }
}

/// One dive of a plan.
public struct PlannedDive: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    /// Time at the surface since the dive before. Unused on the first dive.
    public var surfaceIntervalSeconds: TimeInterval
    /// Where, when it isn't the plan's own place.
    public var location: DiveLocation?
    public var maxDepthMeters: Double?
    public var averageDepthMeters: Double?
    /// Typed by the diver. Nil: worked out by `DiveSchedule`.
    public var durationSeconds: TimeInterval?
    public var tank: TankUse
    /// The logged dive this became.
    public var loggedDiveID: UUID?

    public static let usualSurfaceInterval: TimeInterval = 3_600

    public init(id: UUID = UUID(), surfaceIntervalSeconds: TimeInterval = usualSurfaceInterval, location: DiveLocation? = nil, maxDepthMeters: Double? = nil, averageDepthMeters: Double? = nil, durationSeconds: TimeInterval? = nil, tank: TankUse = TankUse(), loggedDiveID: UUID? = nil) {
        self.id = id
        self.surfaceIntervalSeconds = surfaceIntervalSeconds
        self.location = location
        self.maxDepthMeters = maxDepthMeters
        self.averageDepthMeters = averageDepthMeters
        self.durationSeconds = durationSeconds
        self.tank = tank
        self.loggedDiveID = loggedDiveID
    }

    private enum CodingKeys: String, CodingKey {
        case id, surfaceIntervalSeconds, location, maxDepthMeters, averageDepthMeters, durationSeconds, tank, loggedDiveID
    }

    /// Missing keys read as empty, like `DivePlan`.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            surfaceIntervalSeconds: try c.decodeIfPresent(Double.self, forKey: .surfaceIntervalSeconds) ?? Self.usualSurfaceInterval,
            location: try c.decodeIfPresent(DiveLocation.self, forKey: .location),
            maxDepthMeters: try c.decodeIfPresent(Double.self, forKey: .maxDepthMeters),
            averageDepthMeters: try c.decodeIfPresent(Double.self, forKey: .averageDepthMeters),
            durationSeconds: try c.decodeIfPresent(Double.self, forKey: .durationSeconds),
            tank: try c.decodeIfPresent(TankUse.self, forKey: .tank) ?? TankUse(),
            loggedDiveID: try c.decodeIfPresent(UUID.self, forKey: .loggedDiveID)
        )
    }

    // MARK: Gas

    /// What the gas plan still needs from the diver.
    public enum GasPlanNeed: String, Sendable, CaseIterable {
        case depth, tankSize, startPressure, breathingRate
    }

    public func gasPlan(durationSeconds: TimeInterval, rmvLitersPerMinute rmv: Double?, water: WaterType) -> GasPlan? {
        guard let depth = maxDepthMeters, let start = tank.startPressureBar, let size = tank.tank.totalWaterCapacityLiters, let rmv else { return nil }
        return GasPlan.make(GasPlan.Input(maxDepthMeters: depth, averageDepthMeters: averageDepthMeters, durationSeconds: durationSeconds, startPressureBar: start,
                                          waterCapacityLiters: size, rmvLitersPerMinute: rmv, water: water))
    }

    public func missingForGasPlan(rmvLitersPerMinute rmv: Double?) -> [GasPlanNeed] {
        func known(_ value: Double?) -> Bool { (value ?? 0) > 0 }
        return GasPlanNeed.allCases.filter { need in
            switch need {
            case .depth: !known(maxDepthMeters)
            case .tankSize: !known(tank.tank.totalWaterCapacityLiters)
            case .startPressure: !known(tank.startPressureBar)
            case .breathingRate: !known(rmv)
            }
        }
    }
}

extension RegistrySite {
    /// Fresh for sites marked so and cenotes, so the forecast there doesn't
    /// read the nearest sea.
    public var water: WaterType {
        types.contains(.freshWater) || types.contains(.cenote) ? .fresh : .salt
    }
}
