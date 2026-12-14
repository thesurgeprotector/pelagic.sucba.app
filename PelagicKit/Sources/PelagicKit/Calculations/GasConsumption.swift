import Foundation

/// Surface air consumption.
///
/// - SAC: pressure used per minute, scaled to the surface (bar/min).
/// - RMV: gas volume breathed per minute at the surface (L/min) = SAC × tank
///   water capacity. RMV is the number that carries between tank sizes.
///
/// Ambient pressure uses the average depth, so both need `averageDepthMeters`.
/// Assumes ideal gas (fine for the < 232 bar recreational range; real-gas
/// correction can come later).
public enum GasConsumption {
    /// Standard atmosphere at sea level, bar.
    public static let surfacePressureBar = 1.013_25
    /// Standard gravity, m/s².
    public static let gravity = 9.806_65

    /// Absolute pressure in bar at a depth.
    public static func ambientPressureBar(atDepthMeters depth: Double, water: WaterType = .salt) -> Double {
        surfacePressureBar + water.densityKgPerCubicMeter * gravity * max(0, depth) / 100_000
    }

    /// SAC in bar/min, or nil when inputs are missing or impossible.
    public static func sac(startPressureBar: Double, endPressureBar: Double, durationSeconds: TimeInterval, averageDepthMeters: Double, water: WaterType = .salt) -> Double? {
        let used = startPressureBar - endPressureBar
        let minutes = durationSeconds / 60
        guard used > 0, minutes > 0, averageDepthMeters >= 0 else { return nil }
        let ata = ambientPressureBar(atDepthMeters: averageDepthMeters, water: water) / surfacePressureBar
        return used / minutes / ata
    }

    /// RMV in L/min.
    public static func rmv(sacBarPerMinute: Double, waterCapacityLiters: Double) -> Double? {
        guard waterCapacityLiters > 0 else { return nil }
        return sacBarPerMinute * waterCapacityLiters
    }

    public struct Result: Sendable, Equatable {
        public var sacBarPerMinute: Double
        /// Nil when the tank size is unknown.
        public var rmvLitersPerMinute: Double?
        /// Pressure used, start minus end, bar.
        public var usedBar: Double = 0
        /// Gas breathed at surface pressure, liters. Nil when the tank size is unknown.
        public var usedLiters: Double?
    }

    /// Gas breathed at surface pressure, liters: pressure used × water
    /// capacity (ideal gas, like SAC). Nil when anything is missing or the
    /// end pressure is higher than the start.
    public static func gasUsedLiters(startPressureBar: Double, endPressureBar: Double, waterCapacityLiters: Double) -> Double? {
        let used = startPressureBar - endPressureBar
        guard used >= 0, waterCapacityLiters > 0 else { return nil }
        return used * waterCapacityLiters
    }

    /// Consumption for a dive, from its first tank. Nil when anything needed
    /// is missing. Water type defaults to salt when not logged.
    public static func forDive(_ dive: DiveLog) -> Result? {
        guard let tank = dive.gas.primary,
              let start = tank.startPressureBar, let end = tank.endPressureBar,
              let duration = dive.details.durationSeconds,
              let avg = dive.details.averageDepthMeters,
              let sac = sac(startPressureBar: start, endPressureBar: end, durationSeconds: duration, averageDepthMeters: avg, water: dive.environment.water ?? .salt)
        else { return nil }
        let capacity = tank.tank.totalWaterCapacityLiters
        let rmv = capacity.flatMap { rmv(sacBarPerMinute: sac, waterCapacityLiters: $0) }
        let used = capacity.flatMap { gasUsedLiters(startPressureBar: start, endPressureBar: end, waterCapacityLiters: $0) }
        return Result(sacBarPerMinute: sac, rmvLitersPerMinute: rmv, usedBar: start - end, usedLiters: used)
    }
}
