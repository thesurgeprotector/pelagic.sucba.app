import Foundation

/// Whether a tank holds enough gas for a planned dive, from the diver's own
/// breathing rate. Gas only: no-stop limits are in `TissueState`, and
/// `DiveSchedule` puts the two together.
///
/// Rules (the spec other platforms follow):
/// - Gas is counted at the planned average depth, or at the maximum depth
///   when no average is given (the cautious choice), for the whole dive time.
/// - The reserve gets two divers breathing from this tank from the maximum
///   depth to the surface: one minute to sort things out at depth, up at
///   9 m/min, and 3 minutes at 5 m on dives deeper than 10 m, both
///   breathing at twice the usual rate. Never less than 50 bar.
/// - The turn pressure leaves the reserve untouched and splits the rest in
///   two: half out, half back.
/// - Ideal gas, like `GasConsumption`.
public struct GasPlan: Sendable, Equatable {
    public struct Input: Sendable, Equatable {
        public var maxDepthMeters: Double
        public var averageDepthMeters: Double?
        public var durationSeconds: TimeInterval
        public var startPressureBar: Double
        /// All cylinders breathed as one (`TankSpec.totalWaterCapacityLiters`).
        public var waterCapacityLiters: Double
        /// Liters per minute at the surface.
        public var rmvLitersPerMinute: Double
        public var water: WaterType

        public init(maxDepthMeters: Double, averageDepthMeters: Double? = nil, durationSeconds: TimeInterval, startPressureBar: Double, waterCapacityLiters: Double, rmvLitersPerMinute: Double, water: WaterType = .salt) {
            self.maxDepthMeters = maxDepthMeters
            self.averageDepthMeters = averageDepthMeters
            self.durationSeconds = durationSeconds
            self.startPressureBar = startPressureBar
            self.waterCapacityLiters = waterCapacityLiters
            self.rmvLitersPerMinute = rmvLitersPerMinute
            self.water = water
        }
    }

    /// Expected pressure used by the dive.
    public var usedBar: Double
    /// Expected pressure at the end. Below zero when the tank runs out.
    public var endPressureBar: Double
    /// Pressure to keep for getting two divers up.
    public var reserveBar: Double
    /// Turn around here on an out-and-back dive. Nil when the tank starts at
    /// or below the reserve.
    public var turnPressureBar: Double?
    /// How long the gas lasts before the reserve, at this depth.
    public var longestDurationSeconds: TimeInterval

    public var isEnough: Bool { endPressureBar >= reserveBar }

    public static let minimumReserveBar = 50.0
    public static let ascentMetersPerMinute = 9.0
    public static let stopDepthMeters = 5.0
    public static let stopMinutes = 3.0
    public static let stopNeededBelowMeters = 10.0
    public static let minutesAtDepth = 1.0
    public static let stressFactor = 2.0
    public static let diversSharing = 2.0

    public static func make(_ input: Input) -> GasPlan? {
        guard input.maxDepthMeters > 0, input.durationSeconds > 0, input.startPressureBar > 0,
              input.waterCapacityLiters > 0, input.rmvLitersPerMinute > 0 else { return nil }
        // An average deeper than the maximum is a typing slip: use the maximum.
        let depth = min(input.averageDepthMeters.flatMap { $0 > 0 ? $0 : nil } ?? input.maxDepthMeters, input.maxDepthMeters)
        let barPerMinute = input.rmvLitersPerMinute * atmospheres(depth, input.water) / input.waterCapacityLiters
        let used = barPerMinute * input.durationSeconds / 60
        let reserve = max(minimumReserveBar, reserveLiters(maxDepthMeters: input.maxDepthMeters, rmvLitersPerMinute: input.rmvLitersPerMinute, water: input.water) / input.waterCapacityLiters)
        let usable = input.startPressureBar - reserve
        return GasPlan(
            usedBar: used,
            endPressureBar: input.startPressureBar - used,
            reserveBar: reserve,
            turnPressureBar: usable > 0 ? input.startPressureBar - usable / 2 : nil,
            longestDurationSeconds: max(0, usable / barPerMinute * 60)
        )
    }

    /// Surface liters to bring two divers up from `maxDepthMeters`.
    static func reserveLiters(maxDepthMeters depth: Double, rmvLitersPerMinute rmv: Double, water: WaterType) -> Double {
        // Minutes × atmospheres for one diver breathing normally.
        var load = minutesAtDepth * atmospheres(depth, water)
        // Speed is constant, so the average pressure is at the middle depth.
        load += depth / ascentMetersPerMinute * atmospheres(depth / 2, water)
        if depth > stopNeededBelowMeters { load += stopMinutes * atmospheres(stopDepthMeters, water) }
        return load * rmv * stressFactor * diversSharing
    }

    static func atmospheres(_ depth: Double, _ water: WaterType) -> Double {
        GasConsumption.ambientPressureBar(atDepthMeters: depth, water: water) / GasConsumption.surfacePressureBar
    }

    // MARK: The diver's usual rate

    /// Dives needed before the logbook's rate is used, and how many of the
    /// latest are looked at.
    public static let usualRateMinimumDives = 3
    public static let usualRateRecentDives = 10

    /// The middle RMV (L/min) of the last ten dives that have one, or nil
    /// with fewer than three.
    public static func usualRMV(in dives: [DiveLog]) -> Double? {
        let rates = dives.sorted { $0.startTime > $1.startTime }.lazy
            .compactMap { GasConsumption.forDive($0)?.rmvLitersPerMinute }
            .prefix(usualRateRecentDives).sorted()
        guard rates.count >= usualRateMinimumDives else { return nil }
        let middle = rates.count / 2
        return rates.count.isMultiple(of: 2) ? (rates[middle - 1] + rates[middle]) / 2 : rates[middle]
    }

    // MARK: Oxygen

    /// The deepest the mix may go at a ppO2 of 1.4 bar, and whether a depth
    /// is past it.
    public static func maxOperatingDepthMeters(for mix: GasMix) -> Double? {
        TankGas.maxOperatingDepthMeters(oxygenPercent: mix.oxygen * 100)
    }

    /// A depth is compared after rounding to 0.1 m, so a limit typed back in
    /// feet doesn't warn.
    public static func isTooDeep(_ depthMeters: Double, for mix: GasMix) -> Bool {
        guard let limit = maxOperatingDepthMeters(for: mix) else { return false }
        return (depthMeters * 10).rounded() > (limit * 10).rounded()
    }
}
