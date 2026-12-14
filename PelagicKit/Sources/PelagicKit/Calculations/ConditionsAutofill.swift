import Foundation

/// Rules for filling a dive's conditions from a weather lookup. Pure, so
/// every platform fills dives the same way and tests need no network.
///
/// The rules (Serge, 2026-12-14):
/// - Look up the dive's own pin, else its registry site's pin.
/// - Use the hour at the middle of the dive (the entry hour when the
///   duration is unknown).
/// - Fill only empty fields, or fields an earlier lookup filled. A value
///   the diver typed or changed is never overwritten.
/// - Keep the raw readings in `DiveEnvironment.measured` so the dive page
///   can show waves, swell, wind and current in numbers.
public enum ConditionsAutofill {
    /// The oldest date the weather archive covers.
    public static let earliestDate = Date(timeIntervalSince1970: -946_771_200) // 1940-01-01T00:00:00Z
    /// A pin that moved further than this counts as a new place.
    public static let samePlaceMeters = 1_000.0

    // MARK: Where and when

    /// The hour to look up: mid-dive, rounded to the nearest UTC hour.
    public static func targetHour(for dive: DiveLog) -> Date {
        let middle = dive.startTime.addingTimeInterval((dive.details.durationSeconds ?? 0) / 2)
        let hour = (middle.timeIntervalSince1970 / 3600).rounded() * 3600
        return Date(timeIntervalSince1970: hour)
    }

    /// The point to look up: the dive's pin, else its registry site's pin.
    public static func coordinate(for dive: DiveLog, registry: DiveSiteRegistry) -> Coordinate? {
        if let pin = dive.location.coordinate, isValid(pin) { return pin }
        return registry.site(for: dive.location)?.coordinate
    }

    /// Why a dive can't be looked up, or nil when it can.
    public enum Skip: Sendable, Equatable {
        /// No pin and no linked site with a pin.
        case noLocation
        /// The hour hasn't happened yet.
        case inFuture
        /// Before the archive starts (1940).
        case tooOld
        /// Already looked up for this place and hour by the current lookup.
        case upToDate
    }

    public static func skip(_ dive: DiveLog, coordinate: Coordinate?, now: Date = .now) -> Skip? {
        guard let coordinate else { return .noLocation }
        let hour = targetHour(for: dive)
        if hour > now { return .inFuture }
        if hour < earliestDate { return .tooOld }
        if let measured = dive.environment.measured,
           measured.isCurrentLookup,
           measured.time == hour,
           DiveSites.distanceMeters(measured.coordinate, coordinate) <= samePlaceMeters {
            return .upToDate
        }
        return nil
    }

    /// Whether to skip the sea lookup: a freshwater dive would otherwise get
    /// readings from the nearest sea, which is wrong for a lake or quarry.
    public static func wantsSea(_ dive: DiveLog) -> Bool {
        dive.environment.water != .fresh
    }

    // MARK: Filling

    /// The environment with the readings stored and the fields filled. Empty
    /// fields and earlier auto-filled fields take the new values; anything
    /// the diver set stays.
    public static func apply(_ measured: MeasuredConditions, to environment: DiveEnvironment) -> DiveEnvironment {
        var env = environment
        env.measured = measured
        for field in ConditionsField.allCases {
            let mayWrite = env.autoFilled.contains(field) || isEmpty(field, in: env)
            guard mayWrite else { continue }
            let changed = set(field, from: measured, in: &env)
            if changed { env.autoFilled.insert(field) } else { env.autoFilled.remove(field) }
        }
        return env
    }

    /// Drops the auto mark from any field whose value no longer matches the
    /// readings, because the diver changed it. Run on every save.
    public static func reconciled(_ environment: DiveEnvironment) -> DiveEnvironment {
        guard !environment.autoFilled.isEmpty else { return environment }
        var env = environment
        guard let measured = env.measured else {
            env.autoFilled = []
            return env
        }
        for field in env.autoFilled where !matches(field, env, measured) {
            env.autoFilled.remove(field)
        }
        return env
    }

    /// The environment without the lookup: readings gone, auto-filled
    /// fields emptied, the diver's own values kept. Used when copying a
    /// dive's conditions to another dive.
    public static func withoutLookup(_ environment: DiveEnvironment) -> DiveEnvironment {
        var env = environment
        for field in env.autoFilled {
            switch field {
            case .surfaceTemperature: env.surfaceTemperatureCelsius = nil
            case .airTemperature: env.airTemperatureCelsius = nil
            case .current: env.current = nil
            case .waves: env.waves = nil
            case .weather: env.weather = nil
            }
        }
        env.autoFilled = []
        env.measured = nil
        return env
    }

    // MARK: Readings to diver fields

    /// Sunny, cloudy, rain, windy or storm from a WMO weather code and the
    /// wind. Wind of 10.8 m/s or more (Beaufort 6, "strong breeze") reads
    /// as windy unless it is raining or stormy. Snow, sleet and fog read as
    /// overcast, as the log has no field for them.
    public static func weather(code: Int?, windSpeedMetersPerSecond wind: Double?) -> Weather? {
        guard let code else { return nil }
        let sky: Weather? = switch code {
        case 0, 1: .sunny
        case 2: .partlyCloudy
        case 3, 45, 48, 71...77, 85, 86: .overcast
        case 51...67, 80...82: .rain
        case 95...99: .storm
        default: nil
        }
        guard let sky else { return nil }
        if let wind, wind >= 10.8, sky != .rain, sky != .storm { return .windy }
        return sky
    }

    /// The app's own bands for the log's wave pill (not an official scale):
    /// under 0.3 m none, under 1 m light, under 2 m moderate, else strong.
    public static func waves(heightMeters: Double?) -> Strength? {
        guard let h = heightMeters else { return nil }
        switch h {
        case ..<0.3: return Strength.none
        case ..<1: return .light
        case ..<2: return .moderate
        default: return .strong
        }
    }

    /// The app's own bands for the log's current pill (not an official
    /// scale): under 0.1 m/s (0.2 kn) none, under 0.25 m/s (0.5 kn) light,
    /// under 0.5 m/s (1 kn) moderate, else strong.
    public static func current(speedMetersPerSecond s: Double?) -> Strength? {
        guard let s else { return nil }
        switch s {
        case ..<0.1: return Strength.none
        case ..<0.25: return .light
        case ..<0.5: return .moderate
        default: return .strong
        }
    }

    // MARK: Private

    private static func isValid(_ c: Coordinate) -> Bool {
        c.latitude.isFinite && c.longitude.isFinite && (-90...90).contains(c.latitude) && (-180...180).contains(c.longitude)
            && !(c.latitude == 0 && c.longitude == 0)
    }

    private static func isEmpty(_ field: ConditionsField, in env: DiveEnvironment) -> Bool {
        switch field {
        case .surfaceTemperature: env.surfaceTemperatureCelsius == nil
        case .airTemperature: env.airTemperatureCelsius == nil
        case .current: env.current == nil
        case .waves: env.waves == nil
        case .weather: env.weather == nil
        }
    }

    /// Writes the field from the readings. Returns whether a value was written.
    private static func set(_ field: ConditionsField, from m: MeasuredConditions, in env: inout DiveEnvironment) -> Bool {
        switch field {
        case .surfaceTemperature:
            env.surfaceTemperatureCelsius = m.seaSurfaceTemperatureCelsius.map(tenth)
            return env.surfaceTemperatureCelsius != nil
        case .airTemperature:
            env.airTemperatureCelsius = m.airTemperatureCelsius.map(tenth)
            return env.airTemperatureCelsius != nil
        case .current:
            env.current = current(speedMetersPerSecond: m.currentSpeedMetersPerSecond)
            return env.current != nil
        case .waves:
            env.waves = waves(heightMeters: m.waveHeightMeters)
            return env.waves != nil
        case .weather:
            env.weather = weather(code: m.weatherCode, windSpeedMetersPerSecond: m.windSpeedMetersPerSecond)
            return env.weather != nil
        }
    }

    private static func matches(_ field: ConditionsField, _ env: DiveEnvironment, _ m: MeasuredConditions) -> Bool {
        switch field {
        case .surfaceTemperature: close(env.surfaceTemperatureCelsius, m.seaSurfaceTemperatureCelsius.map(tenth))
        case .airTemperature: close(env.airTemperatureCelsius, m.airTemperatureCelsius.map(tenth))
        case .current: env.current != nil && env.current == current(speedMetersPerSecond: m.currentSpeedMetersPerSecond)
        case .waves: env.waves != nil && env.waves == waves(heightMeters: m.waveHeightMeters)
        case .weather: env.weather != nil && env.weather == weather(code: m.weatherCode, windSpeedMetersPerSecond: m.windSpeedMetersPerSecond)
        }
    }

    /// Temperatures typed in °F come back through a conversion, so allow a
    /// small difference before calling a value "changed by the diver".
    private static func close(_ a: Double?, _ b: Double?) -> Bool {
        guard let a, let b else { return false }
        return abs(a - b) < 0.06
    }

    private static func tenth(_ value: Double) -> Double { (value * 10).rounded() / 10 }
}
