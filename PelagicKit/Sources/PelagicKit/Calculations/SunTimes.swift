import Foundation

/// Sunrise and sunset at a place, worked out on the device (no network),
/// with NOAA's solar calculator equations. Good to about a minute between
/// the polar circles; sunrise and sunset use the standard -0.833° altitude
/// (refraction and the sun's radius).
///
/// The day is the *solar* day at the place (local mean time from the
/// longitude), so the answer doesn't depend on the dive's time zone being
/// logged.
public enum SunTimes {
    public struct Day: Sendable, Equatable {
        /// Nil when the sun doesn't rise or set that day.
        public var sunrise: Date?
        public var sunset: Date?
        /// Sun up all day (midnight sun).
        public var alwaysUp: Bool
        /// Sun down all day (polar night).
        public var alwaysDown: Bool
    }

    /// Sunrise and sunset for the solar day containing `date` at `coordinate`.
    public static func day(containing date: Date, at coordinate: Coordinate) -> Day {
        let lon = coordinate.longitude
        let dayIndex = ((date.timeIntervalSince1970 + lon * 240) / 86_400).rounded(.down)
        let rise = event(dayIndex: dayIndex, coordinate: coordinate, sign: -1)
        let set = event(dayIndex: dayIndex, coordinate: coordinate, sign: 1)
        switch (rise, set) {
        case (.time(let r), .time(let s)):
            return Day(sunrise: r, sunset: s, alwaysUp: false, alwaysDown: false)
        case (.up, _), (_, .up):
            return Day(sunrise: nil, sunset: nil, alwaysUp: true, alwaysDown: false)
        default:
            return Day(sunrise: nil, sunset: nil, alwaysUp: false, alwaysDown: true)
        }
    }

    // MARK: Private

    private enum Event { case time(Date), up, down }

    private static func event(dayIndex: Double, coordinate: Coordinate, sign: Double) -> Event {
        let lat = coordinate.latitude, lon = coordinate.longitude
        let dayStart = dayIndex * 86_400
        var estimate = dayStart + 43_200 - lon * 240
        // Recompute the sun's position at the estimate a few times.
        for _ in 0..<3 {
            let (declination, equationOfTime) = sunPosition(at: estimate)
            let cosHourAngle = cos(rad(90.833)) / (cos(rad(lat)) * cos(declination)) - tan(rad(lat)) * tan(declination)
            if cosHourAngle > 1 { return .down }
            if cosHourAngle < -1 { return .up }
            let hourAngle = deg(acos(cosHourAngle))
            let noon = dayStart + (720 - 4 * lon - equationOfTime) * 60
            estimate = noon + sign * hourAngle * 4 * 60
        }
        return .time(Date(timeIntervalSince1970: estimate.rounded()))
    }

    /// Declination (radians) and equation of time (minutes).
    static func sunPosition(at t: TimeInterval) -> (declination: Double, equationOfTime: Double) {
        let jd = t / 86_400 + 2_440_587.5
        let jc = (jd - 2_451_545) / 36_525
        let l0 = (280.46646 + jc * (36000.76983 + jc * 0.0003032)).truncatingRemainder(dividingBy: 360)
        let m = 357.52911 + jc * (35999.05029 - 0.0001537 * jc)
        let e = 0.016708634 - jc * (0.000042037 + 0.0000001267 * jc)
        let c = sin(rad(m)) * (1.914602 - jc * (0.004817 + 0.000014 * jc))
            + sin(rad(2 * m)) * (0.019993 - 0.000101 * jc)
            + sin(rad(3 * m)) * 0.000289
        let omega = 125.04 - 1934.136 * jc
        let apparentLongitude = l0 + c - 0.00569 - 0.00478 * sin(rad(omega))
        let meanObliquity = 23 + (26 + (21.448 - jc * (46.815 + jc * (0.00059 - jc * 0.001813))) / 60) / 60
        let obliquity = meanObliquity + 0.00256 * cos(rad(omega))
        let declination = asin(sin(rad(obliquity)) * sin(rad(apparentLongitude)))
        let y = pow(tan(rad(obliquity / 2)), 2)
        let eot = 4 * deg(
            y * sin(2 * rad(l0)) - 2 * e * sin(rad(m)) + 4 * e * y * sin(rad(m)) * cos(2 * rad(l0))
                - 0.5 * y * y * sin(4 * rad(l0)) - 1.25 * e * e * sin(2 * rad(m))
        )
        return (declination, eot)
    }

    static func rad(_ d: Double) -> Double { d * .pi / 180 }
    static func deg(_ r: Double) -> Double { r * 180 / .pi }
}

/// When in the day a dive started, from sunrise and sunset at its place
/// (the app's own rule, Serge 2026-12-14):
///
/// * Dawn: entry from 1 hour before to 1 hour after sunrise.
/// * Dusk: entry in the hour before sunset.
/// * Night: entry after sunset, or more than 1 hour before sunrise, or a
///   day the sun doesn't rise.
/// * Day: everything else.
public enum DaylightPeriod: String, Sendable, Equatable, CaseIterable {
    case day, dawn, dusk, night

    public static let window: TimeInterval = 3_600

    public static func at(_ entry: Date, coordinate: Coordinate) -> DaylightPeriod {
        let day = SunTimes.day(containing: entry, at: coordinate)
        if day.alwaysDown { return .night }
        guard let sunrise = day.sunrise, let sunset = day.sunset else { return .day }
        if entry < sunrise.addingTimeInterval(-window) { return .night }
        if entry <= sunrise.addingTimeInterval(window) { return .dawn }
        if entry >= sunset { return .night }
        if entry >= sunset.addingTimeInterval(-window) { return .dusk }
        return .day
    }

    /// The dive type this period tags the dive with; nil for daytime.
    public var diveType: DiveType? {
        switch self {
        case .day: nil
        case .dawn: .dawn
        case .dusk: .dusk
        case .night: .night
        }
    }
}

/// Tags a dive as a night, dawn or dusk dive from the sun at its place.
///
/// Rules (the spec other platforms follow):
/// - The place is the dive's pin, else its registry site's pin. No place,
///   no tag.
/// - A new dive (`previous` nil) gets the tag added; nothing is removed.
/// - An edited dive whose period didn't change is left alone, so a tag the
///   diver removed stays removed.
/// - When an edit moves the dive to another period (new time or place),
///   the old period's tag is swapped for the new one.
public enum SunTags {
    public static func period(for dive: DiveLog, registry: DiveSiteRegistry = .bundled) -> DaylightPeriod? {
        guard let coordinate = ConditionsAutofill.coordinate(for: dive, registry: registry) else { return nil }
        return DaylightPeriod.at(dive.startTime, coordinate: coordinate)
    }

    public static func applying(to dive: DiveLog, previous: DiveLog?, registry: DiveSiteRegistry = .bundled) -> DiveLog {
        guard let period = period(for: dive, registry: registry) else { return dive }
        var result = dive
        if let previous {
            let old = Self.period(for: previous, registry: registry)
            guard old != period else { return dive }
            if let oldType = old?.diveType { result.details.diveTypes.remove(oldType) }
        }
        if let type = period.diveType { result.details.diveTypes.insert(type) }
        return result
    }
}
