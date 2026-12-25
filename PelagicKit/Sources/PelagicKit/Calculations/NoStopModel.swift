import Foundation

/// How long a diver can stay at a depth without a required decompression
/// stop, on air or nitrox, after earlier dives. A planning aid: the dive
/// computer worn on the dive has the final say.
///
/// The model is Bühlmann's ZH-L16C with gradient factors (Serge chose it,
/// 2026-12-25): the published formulas and nitrogen constants in our own
/// code. Sources and checks: docs/divability-and-planning.md.
///
/// Rules (the spec other platforms follow):
/// - 16 tissues take up and give off nitrogen exponentially, each with its
///   own half-time. Inspired nitrogen = (ambient − 0.0627 bar of water
///   vapor) × the gas's nitrogen share.
/// - A dive is no-stop while every tissue is within its surfacing limit:
///   surface + caution × (a + surface ÷ b − surface), in bar.
/// - Sea level only (1.01325 bar at the surface). Not for altitude.
/// - Descent counts as time at depth, and nothing is gained on the way up,
///   both on the cautious side.
/// - Nitrogen only: no helium, no decompression stops.
public struct TissueState: Sendable, Equatable {
    /// Nitrogen half-time (minutes), a (bar) and b of each tissue, ZH-L16C.
    public static let constants: [(halfTime: Double, a: Double, b: Double)] = [
        (5, 1.1696, 0.5578), (8, 1.0, 0.6514), (12.5, 0.8618, 0.7222), (18.5, 0.7562, 0.7825),
        (27, 0.62, 0.8126), (38.3, 0.5043, 0.8434), (54.3, 0.441, 0.8693), (77, 0.4, 0.8910),
        (109, 0.375, 0.9092), (146, 0.35, 0.9222), (187, 0.3295, 0.9319), (239, 0.3065, 0.9403),
        (305, 0.2835, 0.9477), (390, 0.261, 0.9544), (498, 0.248, 0.9602), (635, 0.2327, 0.9653),
    ]
    public static let waterVaporBar = 0.0627
    static let surfaceBar = GasConsumption.surfacePressureBar

    /// Nitrogen pressure in each tissue, bar.
    public private(set) var nitrogenBar: [Double]

    /// A diver who hasn't dived for days: every tissue even with the air.
    public static let rested = TissueState(nitrogenBar: constants.map { _ in inspired(at: surfaceBar, mix: .air) })

    static func inspired(at ambientBar: Double, mix: GasMix) -> Double {
        (ambientBar - waterVaporBar) * mix.nitrogen
    }

    /// After breathing `mix` at a depth for a while.
    public func after(minutes: Double, atDepthMeters depth: Double, mix: GasMix, water: WaterType = .salt) -> TissueState {
        let inspired = Self.inspired(at: GasConsumption.ambientPressureBar(atDepthMeters: depth, water: water), mix: mix)
        return TissueState(nitrogenBar: zip(nitrogenBar, Self.constants).map { now, tissue in
            inspired + (now - inspired) * exp(-log(2) * max(0, minutes) / tissue.halfTime)
        })
    }

    /// After breathing air at the surface for a while.
    public func afterSurface(minutes: Double) -> TissueState { after(minutes: minutes, atDepthMeters: 0, mix: .air) }

    static func limit(_ index: Int, _ caution: DiveCaution) -> Double {
        let tissue = constants[index]
        return surfaceBar + caution.gradientFactor * (tissue.a + surfaceBar / tissue.b - surfaceBar)
    }

    /// Whether the diver could go straight up now without a required stop.
    public func canSurface(_ caution: DiveCaution) -> Bool {
        nitrogenBar.indices.allSatisfy { nitrogenBar[$0] <= Self.limit($0, caution) + 1e-9 }
    }

    /// Longest time counted. Past this a depth has no practical limit.
    public static let longestMinutes = 300

    /// The no-stop limit at one depth in whole minutes, rounded down. Nil
    /// when it is `longestMinutes` or more; 0 when there is none left.
    public func noStopMinutes(atDepthMeters depth: Double, mix: GasMix, water: WaterType = .salt, caution: DiveCaution) -> Int? {
        let inspired = Self.inspired(at: GasConsumption.ambientPressureBar(atDepthMeters: depth, water: water), mix: mix)
        var shortest = Double(Self.longestMinutes)
        for (index, tissue) in Self.constants.enumerated() {
            let now = nitrogenBar[index], limit = Self.limit(index, caution)
            if now >= limit { return 0 }
            if inspired <= limit { continue }
            shortest = min(shortest, -tissue.halfTime / log(2) * log((inspired - limit) / (inspired - now)))
        }
        return shortest >= Double(Self.longestMinutes) ? nil : Int(shortest + 1e-9)
    }

    /// The longest no-stop dive with this shape, in whole minutes, going up
    /// straight from any moment of it. Nil and 0 as in `noStopMinutes`.
    public func noStopMinutes(_ shape: DiveShape, mix: GasMix, water: WaterType = .salt, caution: DiveCaution) -> Int? {
        for minutes in 1..<Self.longestMinutes where !isNoStop(shape, minutes: Double(minutes), mix: mix, water: water, caution: caution) {
            return minutes - 1
        }
        return nil
    }

    /// Tissues only peak at the end of a level, so those are the moments checked.
    public func isNoStop(_ shape: DiveShape, minutes: Double, mix: GasMix, water: WaterType = .salt, caution: DiveCaution) -> Bool {
        var state = self
        guard state.canSurface(caution) else { return false }
        for level in shape.levels {
            state = state.after(minutes: minutes * level.share, atDepthMeters: level.depthMeters, mix: mix, water: water)
            if !state.canSurface(caution) { return false }
        }
        return true
    }

    /// After a whole dive of this shape.
    public func after(_ shape: DiveShape, minutes: Double, mix: GasMix, water: WaterType = .salt) -> TissueState {
        shape.levels.reduce(self) { $0.after(minutes: minutes * $1.share, atDepthMeters: $1.depthMeters, mix: mix, water: water) }
    }
}

/// How cautious the no-stop limits are: the surfacing gradient factor, as in
/// the three recreational settings of Shearwater's computers (45/95, 40/85
/// and 35/75). The first number only matters for decompression stops.
public enum DiveCaution: String, Codable, Sendable, CaseIterable {
    case low, medium, high

    public var gradientFactor: Double {
        switch self {
        case .low: 0.95
        case .medium: 0.85
        case .high: 0.75
        }
    }
}

/// The dive a maximum and an average depth stand for: the first third at the
/// maximum, then shallower for the rest, at the depth that gives the
/// average. Deepest first, as divers are taught. A real dive that stays deep
/// longer has a shorter limit, which is why the limit at the maximum depth
/// is always shown too.
public struct DiveShape: Sendable, Equatable {
    public struct Level: Sendable, Equatable {
        public var depthMeters: Double
        /// Part of the dive time, 0 to 1.
        public var share: Double
    }

    public var levels: [Level]

    public static let deepShare = 1.0 / 3
    public static let shallowestMeters = 5.0

    /// Without an average, or with one at or past the maximum, the whole
    /// dive is at the maximum depth. An average too shallow for a third of
    /// the dive at the maximum keeps the rest at 5 m (or half the average,
    /// when that is shallower) and shortens the deep part.
    public init(maxDepthMeters deep: Double, averageDepthMeters: Double? = nil) {
        guard let average = averageDepthMeters, average > 0, average < deep else {
            levels = [Level(depthMeters: deep, share: 1)]
            return
        }
        var share = Self.deepShare
        var rest = (average - share * deep) / (1 - share)
        let shallowest = min(Self.shallowestMeters, average / 2)
        if rest < shallowest {
            rest = shallowest
            share = (average - rest) / (deep - rest)
        }
        levels = [Level(depthMeters: deep, share: share), Level(depthMeters: rest, share: 1 - share)]
    }
}

/// Oxygen and nitrogen at depth, with the 10 m of sea water = 1 bar rule
/// nitrox courses teach (like `TankGas.maxOperatingDepthMeters`).
public enum NitroxMath {
    public static func ppO2(atDepthMeters depth: Double, mix: GasMix) -> Double { (depth / 10 + 1) * mix.oxygen }

    /// The depth where air has the same nitrogen pressure. Never above the surface.
    public static func equivalentAirDepthMeters(atDepthMeters depth: Double, mix: GasMix) -> Double {
        max(0, (depth + 10) * mix.nitrogen / GasMix.air.nitrogen - 10)
    }
}

/// The no-stop limit at each depth, for a chart: every meter, or every 5 ft.
public struct NoStopChart: Sendable, Equatable {
    public struct Row: Sendable, Equatable, Identifiable {
        public var depthMeters: Double
        /// Nil: `TissueState.longestMinutes` or more.
        public var minutes: Int?
        /// The same for a rested diver, to show what earlier dives cost.
        public var restedMinutes: Int?
        public var ppO2: Double
        public var id: Double { depthMeters }
    }

    public var rows: [Row]
    /// The depth the gas stops at, when that is shallower than the chart.
    public var gasLimitMeters: Double?

    /// The deepest recreational dive: 40 m or 130 ft.
    public static let deepestMeters = 40, deepestFeet = 130
    public static let shallowestMeters = 9, shallowestFeet = 30

    public static func depths(in system: UnitPreferences.DistanceSystem) -> [Double] {
        switch system {
        case .metric: (shallowestMeters...deepestMeters).map(Double.init)
        case .imperial: stride(from: shallowestFeet, through: deepestFeet, by: 5).map { UnitConversion.meters(fromFeet: Double($0)) }
        }
    }

    /// Rows stop at the gas's maximum depth. Nil for a mix with helium.
    public static func make(for mix: GasMix, after tissues: TissueState = .rested, water: WaterType = .salt, caution: DiveCaution, in system: UnitPreferences.DistanceSystem) -> NoStopChart? {
        guard mix.isRecreational else { return nil }
        let depths = depths(in: system)
        let usable = depths.filter { !GasPlan.isTooDeep($0, for: mix) }
        return NoStopChart(
            rows: usable.map { depth in
                Row(depthMeters: depth,
                    minutes: tissues.noStopMinutes(atDepthMeters: depth, mix: mix, water: water, caution: caution),
                    restedMinutes: TissueState.rested.noStopMinutes(atDepthMeters: depth, mix: mix, water: water, caution: caution),
                    ppO2: NitroxMath.ppO2(atDepthMeters: depth, mix: mix))
            },
            gasLimitMeters: usable.count < depths.count ? GasPlan.maxOperatingDepthMeters(for: mix) : nil
        )
    }
}
