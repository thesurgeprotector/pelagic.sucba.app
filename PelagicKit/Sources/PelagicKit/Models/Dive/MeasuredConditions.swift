import Foundation

/// Weather and sea readings for one hour at one place, looked up from a
/// weather model archive (Open-Meteo today) rather than measured by the
/// diver. Every value is metric, like the rest of the dive, and optional:
/// a source may have no data for that place or year.
///
/// These are model estimates on a grid several kilometers wide, not
/// observations at the site. Currents and tides near shore are the least
/// reliable; the app says so wherever it shows them.
public struct MeasuredConditions: Codable, Sendable, Equatable {
    /// The hour the values describe (UTC, on the hour).
    public var time: Date
    /// The point that was looked up (the dive's pin or its site's pin).
    public var coordinate: Coordinate
    /// Who supplied the values, e.g. "open-meteo". Shown as the credit.
    public var source: String
    /// When the lookup ran.
    public var fetchedAt: Date

    // Air
    public var airTemperatureCelsius: Double?
    /// WMO weather interpretation code (0 clear … 99 thunderstorm with hail).
    public var weatherCode: Int?
    public var cloudCoverPercent: Double?
    /// Rain (and other precipitation) in the hour, millimeters.
    public var precipitationMillimeters: Double?
    /// Wind at 10 m above the surface, m/s.
    public var windSpeedMetersPerSecond: Double?
    public var windGustMetersPerSecond: Double?
    /// Direction the wind blows from, degrees true.
    public var windDirectionDegrees: Double?

    // Sea
    public var seaSurfaceTemperatureCelsius: Double?
    /// Significant wave height (wind waves and swell together), meters.
    public var waveHeightMeters: Double?
    public var wavePeriodSeconds: Double?
    /// Direction the waves come from, degrees true.
    public var waveDirectionDegrees: Double?
    public var swellHeightMeters: Double?
    public var swellPeriodSeconds: Double?
    public var swellDirectionDegrees: Double?
    /// Surface current speed, m/s.
    public var currentSpeedMetersPerSecond: Double?
    /// Direction the current flows towards, degrees true.
    public var currentDirectionDegrees: Double?
    /// Sea level against global mean sea level, tides included, meters.
    /// Not a chart datum: compare it only with other hours at the same place.
    public var seaLevelMeters: Double?
    /// High, low, rising or falling, from the sea levels around the hour.
    public var tide: TideStage?
    /// Which version of the lookup filled these readings. Nil means the
    /// first version (before tides). Older readings are looked up again.
    public var lookupVersion: Int?

    /// 2: sea levels for the day before and after too, for the tide stage.
    public static let currentLookupVersion = 2

    /// Whether these readings come from the current lookup.
    public var isCurrentLookup: Bool { (lookupVersion ?? 1) >= Self.currentLookupVersion }

    public init(
        time: Date,
        coordinate: Coordinate,
        source: String,
        fetchedAt: Date = .now,
        airTemperatureCelsius: Double? = nil,
        weatherCode: Int? = nil,
        cloudCoverPercent: Double? = nil,
        precipitationMillimeters: Double? = nil,
        windSpeedMetersPerSecond: Double? = nil,
        windGustMetersPerSecond: Double? = nil,
        windDirectionDegrees: Double? = nil,
        seaSurfaceTemperatureCelsius: Double? = nil,
        waveHeightMeters: Double? = nil,
        wavePeriodSeconds: Double? = nil,
        waveDirectionDegrees: Double? = nil,
        swellHeightMeters: Double? = nil,
        swellPeriodSeconds: Double? = nil,
        swellDirectionDegrees: Double? = nil,
        currentSpeedMetersPerSecond: Double? = nil,
        currentDirectionDegrees: Double? = nil,
        seaLevelMeters: Double? = nil,
        tide: TideStage? = nil,
        lookupVersion: Int? = MeasuredConditions.currentLookupVersion
    ) {
        self.time = time
        self.coordinate = coordinate
        self.source = source
        self.fetchedAt = fetchedAt
        self.airTemperatureCelsius = airTemperatureCelsius
        self.weatherCode = weatherCode
        self.cloudCoverPercent = cloudCoverPercent
        self.precipitationMillimeters = precipitationMillimeters
        self.windSpeedMetersPerSecond = windSpeedMetersPerSecond
        self.windGustMetersPerSecond = windGustMetersPerSecond
        self.windDirectionDegrees = windDirectionDegrees
        self.seaSurfaceTemperatureCelsius = seaSurfaceTemperatureCelsius
        self.waveHeightMeters = waveHeightMeters
        self.wavePeriodSeconds = wavePeriodSeconds
        self.waveDirectionDegrees = waveDirectionDegrees
        self.swellHeightMeters = swellHeightMeters
        self.swellPeriodSeconds = swellPeriodSeconds
        self.swellDirectionDegrees = swellDirectionDegrees
        self.currentSpeedMetersPerSecond = currentSpeedMetersPerSecond
        self.currentDirectionDegrees = currentDirectionDegrees
        self.seaLevelMeters = seaLevelMeters
        self.tide = tide
        self.lookupVersion = lookupVersion
    }

    /// True when the lookup found nothing at all (e.g. a point no source covers).
    public var isEmpty: Bool {
        [airTemperatureCelsius, cloudCoverPercent, precipitationMillimeters, windSpeedMetersPerSecond, windGustMetersPerSecond,
         windDirectionDegrees, seaSurfaceTemperatureCelsius, waveHeightMeters, wavePeriodSeconds, waveDirectionDegrees,
         swellHeightMeters, swellPeriodSeconds, swellDirectionDegrees, currentSpeedMetersPerSecond, currentDirectionDegrees,
         seaLevelMeters].allSatisfy { $0 == nil } && weatherCode == nil
    }
}

/// The diver-facing conditions fields a lookup can fill in.
public enum ConditionsField: String, Codable, Sendable, CaseIterable, Hashable {
    case surfaceTemperature, airTemperature, current, waves, weather
}
