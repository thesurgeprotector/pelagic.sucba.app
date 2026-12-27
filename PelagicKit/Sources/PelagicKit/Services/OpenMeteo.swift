import Foundation

/// Looks up weather and sea readings for one place and hour. The app talks
/// to this protocol only, so the data source can change without touching
/// the app (Serge approved Open-Meteo "for now", 2026-12-14).
public protocol ConditionsProvider: Sendable {
    /// Readings for `hour` (UTC, on the hour). `includeSea` is false for
    /// freshwater dives. Throws on network or server errors.
    func conditions(at coordinate: Coordinate, hour: Date, includeSea: Bool) async throws -> MeasuredConditions
}

public enum ConditionsError: Error, Sendable, Equatable {
    /// The server answered with an error, e.g. a date out of range.
    case server(String)
    case badResponse
}

/// Builds Open-Meteo requests and reads the answers. Pure, so other
/// platforms can follow the same rules and tests need no network.
///
/// Open-Meteo (https://open-meteo.com) serves ECMWF, Copernicus and NOAA
/// model data under CC BY 4.0: every screen that shows it credits
/// "Weather data by Open-Meteo.com". The free API is for non-commercial
/// use; a paid launch needs their commercial plan and an API key.
///
/// What it covers (checked against the live API, 2026-12-14):
/// - Air (archive API): 1940 to a few days ago; the forecast API covers
///   the last few months with no delay.
/// - Sea, best model: waves, swell, sea temperature, current and sea level
///   from about 2022.
/// - Sea before that: waves only, from the ERA5-Ocean reanalysis (1940 on).
public enum OpenMeteo {
    public static let source = "open-meteo"
    public static let attribution = "Weather data by Open-Meteo.com"
    public static let homepage = URL(string: "https://open-meteo.com/")!

    static let archiveURL = URL(string: "https://archive-api.open-meteo.com/v1/archive")!
    static let forecastURL = URL(string: "https://api.open-meteo.com/v1/forecast")!
    static let marineURL = URL(string: "https://marine-api.open-meteo.com/v1/marine")!

    /// Dives newer than this use the forecast API, which has no archive delay.
    public static let recentWindow: TimeInterval = 60 * 86_400

    static let weatherVariables = ["temperature_2m", "weather_code", "cloud_cover", "precipitation", "wind_speed_10m", "wind_gusts_10m", "wind_direction_10m"]
    static let seaVariables = ["wave_height", "wave_period", "wave_direction", "swell_wave_height", "swell_wave_period", "swell_wave_direction", "sea_surface_temperature", "ocean_current_velocity", "ocean_current_direction", "sea_level_height_msl"]

    /// The ERA5-Ocean reanalysis: waves back to 1940, used when the best
    /// model has nothing for the hour.
    public static let reanalysisSeaModel = "era5_ocean"

    // MARK: Requests

    public static func weatherRequest(at c: Coordinate, hour: Date, now: Date = .now, apiKey: String? = nil) -> URL {
        let base = now.timeIntervalSince(hour) < recentWindow ? forecastURL : archiveURL
        return url(base, c, hour, variables: weatherVariables, extra: [.init(name: "wind_speed_unit", value: "ms")], apiKey: apiKey)
    }

    /// Covers the day before to the day after, so the tide's highs and lows
    /// around the dive are in the answer.
    public static func seaRequest(at c: Coordinate, hour: Date, model: String? = nil, apiKey: String? = nil) -> URL {
        var extra: [URLQueryItem] = [.init(name: "cell_selection", value: "sea")]
        if let model { extra.append(.init(name: "models", value: model)) }
        return url(marineURL, c, hour, variables: seaVariables, extra: extra, apiKey: apiKey, daysAround: 1)
    }

    /// The forecast ahead, from yesterday (for recent rain and the tide) to a
    /// week from today, in the place's own days. Checked against the docs
    /// 2026-12-24: weather reaches 16 days, the sea 8.
    public static func forecastRequests(at c: Coordinate, includeSea: Bool, apiKey: String? = nil) -> (weather: URL, sea: URL?) {
        func request(_ base: URL, _ variables: [String], _ extra: [URLQueryItem]) -> URL {
            url(base, c, variables: variables, range: [
                .init(name: "past_days", value: "1"),
                .init(name: "forecast_days", value: String(PlanOutlook.forecastDays)),
                .init(name: "timezone", value: "auto"),
            ], extra: extra, apiKey: apiKey)
        }
        return (
            request(forecastURL, weatherVariables, [.init(name: "wind_speed_unit", value: "ms")]),
            includeSea ? request(marineURL, seaVariables, [.init(name: "cell_selection", value: "sea")]) : nil
        )
    }

    // MARK: Answers

    /// Every hour of a weather answer with the sea's values for that hour.
    /// Hours the source has nothing for are left out. Times stay UTC with
    /// `timeformat=unixtime`, whatever `timezone` was asked for.
    public static func forecast(weather: Data, sea: Data?, coordinate: Coordinate, fetchedAt: Date = .now) throws -> SiteForecast {
        let air = try hours(in: weather)
        let water = try sea.map(hours(in:)) ?? [:]
        let none = Hour(values: [:])
        let all = Set(air.keys).union(water.keys).sorted().map { time in
            conditions(weather: air[time] ?? none, sea: water[time] ?? none, coordinate: coordinate, hour: time, fetchedAt: fetchedAt)
        }.filter { !$0.isEmpty }
        guard !all.isEmpty else { throw ConditionsError.badResponse }
        let zone = (try? JSONSerialization.jsonObject(with: weather) as? [String: Any])?["timezone"] as? String
        return SiteForecast(coordinate: coordinate, fetchedAt: fetchedAt, timeZoneIdentifier: zone.flatMap { TimeZone(identifier: $0) == nil ? nil : $0 }, includesSea: sea != nil, hours: all)
    }

    /// Every hour of an answer, by time.
    static func hours(in data: Data) throws -> [Date: Hour] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ConditionsError.badResponse }
        if json["error"] as? Bool == true { throw ConditionsError.server(json["reason"] as? String ?? "") }
        guard let hourly = json["hourly"] as? [String: Any], let times = hourly["time"] as? [NSNumber] else { throw ConditionsError.badResponse }
        var result = times.map { _ in Hour(values: [:]) }
        for (name, column) in hourly where name != "time" {
            guard let column = column as? [Any] else { continue }
            for (index, value) in column.enumerated() where index < result.count {
                if let number = value as? NSNumber { result[index].values[name] = number.doubleValue }
            }
        }
        return Dictionary(zip(times.map { Date(timeIntervalSince1970: $0.doubleValue) }, result)) { first, _ in first }
    }

    /// One hour of values, by variable name, read from an hourly answer.
    public struct Hour: Sendable, Equatable {
        public var values: [String: Double]
        public subscript(_ name: String) -> Double? { values[name] }
        public var isEmpty: Bool { values.isEmpty }
    }

    /// Reads the values for `hour` from an answer requested with
    /// `timeformat=unixtime`. Missing values (null) are left out.
    public static func hour(_ hour: Date, in data: Data) throws -> Hour {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ConditionsError.badResponse }
        if json["error"] as? Bool == true { throw ConditionsError.server(json["reason"] as? String ?? "") }
        guard let hourly = json["hourly"] as? [String: Any], let times = hourly["time"] as? [NSNumber] else { throw ConditionsError.badResponse }
        let target = Int(hour.timeIntervalSince1970)
        guard let index = times.firstIndex(where: { $0.intValue == target }) else { return Hour(values: [:]) }
        var values: [String: Double] = [:]
        for (name, column) in hourly where name != "time" {
            guard let column = column as? [Any], index < column.count, let number = column[index] as? NSNumber else { continue }
            values[name] = number.doubleValue
        }
        return Hour(values: values)
    }

    /// Every hour's value of one variable, oldest first. Missing values
    /// (null) are left out.
    public static func series(_ name: String, in data: Data) throws -> [TideStage.Sample] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ConditionsError.badResponse }
        if json["error"] as? Bool == true { throw ConditionsError.server(json["reason"] as? String ?? "") }
        guard let hourly = json["hourly"] as? [String: Any], let times = hourly["time"] as? [NSNumber] else { throw ConditionsError.badResponse }
        guard let column = hourly[name] as? [Any] else { return [] }
        return zip(times, column).compactMap { time, value in
            guard let number = value as? NSNumber else { return nil }
            return TideStage.Sample(time: Date(timeIntervalSince1970: time.doubleValue), meters: number.doubleValue)
        }
    }

    /// Combines an air answer and a sea answer into stored readings. Ocean
    /// current comes in km/h and is stored in m/s.
    public static func conditions(weather: Hour, sea: Hour, coordinate: Coordinate, hour: Date, tide: TideStage? = nil, fetchedAt: Date = .now) -> MeasuredConditions {
        MeasuredConditions(
            time: hour,
            coordinate: coordinate,
            source: source,
            fetchedAt: fetchedAt,
            airTemperatureCelsius: weather["temperature_2m"],
            weatherCode: weather["weather_code"].map { Int($0) },
            cloudCoverPercent: weather["cloud_cover"],
            precipitationMillimeters: weather["precipitation"],
            windSpeedMetersPerSecond: weather["wind_speed_10m"],
            windGustMetersPerSecond: weather["wind_gusts_10m"],
            windDirectionDegrees: weather["wind_direction_10m"],
            seaSurfaceTemperatureCelsius: sea["sea_surface_temperature"],
            waveHeightMeters: sea["wave_height"],
            wavePeriodSeconds: sea["wave_period"],
            waveDirectionDegrees: sea["wave_direction"],
            swellHeightMeters: sea["swell_wave_height"],
            swellPeriodSeconds: sea["swell_wave_period"],
            swellDirectionDegrees: sea["swell_wave_direction"],
            currentSpeedMetersPerSecond: sea["ocean_current_velocity"].map { $0 / 3.6 },
            currentDirectionDegrees: sea["ocean_current_direction"],
            seaLevelMeters: sea["sea_level_height_msl"],
            tide: tide
        )
    }

    // MARK: Private

    private static func url(_ base: URL, _ c: Coordinate, _ hour: Date, variables: [String], extra: [URLQueryItem], apiKey: String?, daysAround: Int = 0) -> URL {
        let around = TimeInterval(daysAround * 86_400)
        return url(base, c, variables: variables, range: [
            .init(name: "start_date", value: Self.day(hour.addingTimeInterval(-around))),
            .init(name: "end_date", value: Self.day(hour.addingTimeInterval(around))),
        ], extra: extra, apiKey: apiKey)
    }

    private static func url(_ base: URL, _ c: Coordinate, variables: [String], range: [URLQueryItem], extra: [URLQueryItem], apiKey: String?) -> URL {
        var items: [URLQueryItem] = [
            .init(name: "latitude", value: String(format: "%.4f", c.latitude)),
            .init(name: "longitude", value: String(format: "%.4f", c.longitude)),
            .init(name: "hourly", value: variables.joined(separator: ",")),
        ] + range + [.init(name: "timeformat", value: "unixtime")] + extra
        if let apiKey, !apiKey.isEmpty { items.append(.init(name: "apikey", value: apiKey)) }
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        components.queryItems = items
        return components.url!
    }

    /// "yyyy-MM-dd" in UTC.
    static func day(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

/// The live Open-Meteo lookup. `fetch` is injectable so tests run offline.
public struct OpenMeteoProvider: ConditionsProvider {
    public typealias Fetch = @Sendable (URL) async throws -> Data
    let fetch: Fetch
    let apiKey: String?

    public init(apiKey: String? = nil, fetch: Fetch? = nil) {
        self.apiKey = apiKey
        self.fetch = fetch ?? { url in
            let (data, _) = try await URLSession.shared.data(from: url)
            return data
        }
    }

    public func conditions(at coordinate: Coordinate, hour: Date, includeSea: Bool) async throws -> MeasuredConditions {
        async let weatherData = fetch(OpenMeteo.weatherRequest(at: coordinate, hour: hour, apiKey: apiKey))
        var sea = OpenMeteo.Hour(values: [:])
        var tide: TideStage?
        if includeSea {
            let seaData = try await fetch(OpenMeteo.seaRequest(at: coordinate, hour: hour, apiKey: apiKey))
            sea = try OpenMeteo.hour(hour, in: seaData)
            tide = TideStage.at(hour, samples: try OpenMeteo.series("sea_level_height_msl", in: seaData))
            if sea["wave_height"] == nil {
                // Older dives: the best model starts around 2022; ERA5-Ocean has waves back to 1940.
                let older = try OpenMeteo.hour(hour, in: try await fetch(OpenMeteo.seaRequest(at: coordinate, hour: hour, model: OpenMeteo.reanalysisSeaModel, apiKey: apiKey)))
                sea.values.merge(older.values) { current, _ in current }
            }
        }
        let weather = try OpenMeteo.hour(hour, in: try await weatherData)
        return OpenMeteo.conditions(weather: weather, sea: sea, coordinate: coordinate, hour: hour, tide: tide)
    }
}

extension OpenMeteoProvider: ForecastProvider {
    public func forecast(at coordinate: Coordinate, includeSea: Bool) async throws -> SiteForecast {
        let requests = OpenMeteo.forecastRequests(at: coordinate, includeSea: includeSea, apiKey: apiKey)
        async let weather = fetch(requests.weather)
        var sea: Data?
        if let url = requests.sea { sea = try await fetch(url) }
        return try OpenMeteo.forecast(weather: try await weather, sea: sea, coordinate: coordinate)
    }
}
