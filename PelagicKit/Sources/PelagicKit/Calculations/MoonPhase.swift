import Foundation

/// The moon's phase at a moment, worked out on the device (no network).
/// Uses the low-precision formulas from Meeus, *Astronomical Algorithms*
/// (ch. 48): the lit fraction is good to well under 1 %, which is far more
/// than a dive log needs. The phase is the same everywhere on Earth.
public struct MoonPhase: Sendable, Equatable {
    public enum Name: String, Sendable, CaseIterable {
        case new, waxingCrescent, firstQuarter, waxingGibbous, full, waningGibbous, lastQuarter, waningCrescent
    }

    /// Lit part of the disc, 0 (new) to 1 (full).
    public var illumination: Double
    /// Getting fuller (new to full).
    public var waxing: Bool
    /// Position in the cycle in degrees: 0 new, 90 first quarter, 180 full,
    /// 270 last quarter.
    public var angle: Double
    public var name: Name

    /// Average length of a lunar month (new moon to new moon), days.
    public static let synodicMonthDays = 29.530_588_853
    /// The four main phases are named within this many degrees of their
    /// exact moment (about a day either side).
    public static let mainPhaseDegrees = 360 / synodicMonthDays

    /// Days since the last new moon.
    public var ageDays: Double { angle / 360 * Self.synodicMonthDays }

    public static func at(_ date: Date) -> MoonPhase {
        let jd = date.timeIntervalSince1970 / 86_400 + 2_440_587.5
        let t = (jd - 2_451_545) / 36_525
        let d = 297.850_192_1 + 445_267.111_403_4 * t - 0.001_881_9 * t * t + pow(t, 3) / 545_868 - pow(t, 4) / 113_065_000
        let m = 357.529_109_2 + 35_999.050_290_9 * t - 0.000_153_6 * t * t + pow(t, 3) / 24_490_000
        let mp = 134.963_396_4 + 477_198.867_505_5 * t + 0.008_741_4 * t * t + pow(t, 3) / 69_699 - pow(t, 4) / 14_712_000
        let i = 180 - d
            - 6.289 * sin(rad(mp)) + 2.100 * sin(rad(m)) - 1.274 * sin(rad(2 * d - mp))
            - 0.658 * sin(rad(2 * d)) - 0.214 * sin(rad(2 * mp)) - 0.110 * sin(rad(d))
        let illumination = (1 + cos(rad(i))) / 2
        let elongation = d.truncatingRemainder(dividingBy: 360) + (d < 0 ? 360 : 0)
        let waxing = elongation < 180
        // The true phase angle from the lit fraction; the mean elongation
        // only says which half of the cycle we are in.
        let psi = acos(min(1, max(-1, 1 - 2 * illumination))) * 180 / .pi
        let angle = waxing ? psi : 360 - psi
        return MoonPhase(illumination: illumination, waxing: waxing, angle: angle, name: name(angle: angle))
    }

    static func name(angle: Double) -> Name {
        let w = mainPhaseDegrees
        switch angle {
        case ..<w: return .new
        case ..<(90 - w): return .waxingCrescent
        case ...(90 + w): return .firstQuarter
        case ..<(180 - w): return .waxingGibbous
        case ...(180 + w): return .full
        case ..<(270 - w): return .waningGibbous
        case ...(270 + w): return .lastQuarter
        case ..<(360 - w): return .waningCrescent
        default: return .new
        }
    }

    private static func rad(_ d: Double) -> Double { d * .pi / 180 }
}
