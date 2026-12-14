import Foundation
import Testing
@testable import PelagicKit

/// Open-Meteo requests and answers. The sample answers below have the same
/// shape as the live API's (checked 2026-12-14), trimmed to three hours.
struct OpenMeteoTests {
    static let pin = Coordinate(latitude: 7.137, longitude: 134.221)
    static let hour = Date(timeIntervalSince1970: 1_678_410_000) // 2023-03-10T01:00:00Z
    static let now = ISO8601DateFormatter().date(from: "2026-12-14T00:00:00Z")!

    static let weatherAnswer = #"""
    {"latitude":7.1353254,"longitude":134.20119,"utc_offset_seconds":0,"timezone":"GMT",
     "hourly_units":{"time":"unixtime","temperature_2m":"°C","weather_code":"wmo code","cloud_cover":"%","precipitation":"mm","wind_speed_10m":"m/s","wind_gusts_10m":"m/s","wind_direction_10m":"°"},
     "hourly":{"time":[1678406400,1678410000,1678413600],
       "temperature_2m":[27.7,27.8,27.2],"weather_code":[61,3,53],"cloud_cover":[74,98,98],"precipitation":[1.9,0.0,0.6],
       "wind_speed_10m":[5.1,5.4,6.0],"wind_gusts_10m":[8.0,8.9,9.4],"wind_direction_10m":[55,58,60]}}
    """#

    static let seaAnswer = #"""
    {"latitude":7.125,"longitude":134.208,"utc_offset_seconds":0,"timezone":"GMT",
     "hourly_units":{"time":"unixtime","wave_height":"m","ocean_current_velocity":"km/h"},
     "hourly":{"time":[1678406400,1678410000,1678413600],
       "wave_height":[0.78,0.8,0.82],"wave_period":[7.1,7.2,7.2],"wave_direction":[70,72,74],
       "swell_wave_height":[0.64,0.66,0.66],"swell_wave_period":[9.0,9.1,9.1],"swell_wave_direction":[90,92,92],
       "sea_surface_temperature":[29.0,29.0,29.1],"ocean_current_velocity":[1.6,1.8,1.7],"ocean_current_direction":[250,255,260],
       "sea_level_height_msl":[0.1,0.12,0.15]}}
    """#

    /// Before about 2022 the best model has no sea data: every value is null.
    static let emptySeaAnswer = #"""
    {"hourly":{"time":[1678406400,1678410000,1678413600],"wave_height":[null,null,null],"sea_surface_temperature":[null,null,null]}}
    """#

    static let reanalysisAnswer = #"""
    {"hourly":{"time":[1678406400,1678410000,1678413600],"wave_height":[1.3,1.36,1.4],"wave_period":[7.5,7.6,7.6],"sea_surface_temperature":[null,null,null]}}
    """#

    // MARK: Requests

    @Test func weatherRequestUsesTheArchiveForOlderDives() throws {
        let url = OpenMeteo.weatherRequest(at: Self.pin, hour: Self.hour, now: Self.now)
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        #expect(url.host == "archive-api.open-meteo.com")
        #expect(value("latitude") == "7.1370")
        #expect(value("longitude") == "134.2210")
        #expect(value("start_date") == "2023-03-10")
        #expect(value("end_date") == "2023-03-10")
        #expect(value("timeformat") == "unixtime")
        #expect(value("wind_speed_unit") == "ms")
        #expect(value("hourly")?.contains("weather_code") == true)
        #expect(value("apikey") == nil)
    }

    @Test func weatherRequestUsesTheForecastApiForRecentDives() {
        let recent = Self.now.addingTimeInterval(-3 * 86_400)
        #expect(OpenMeteo.weatherRequest(at: Self.pin, hour: recent, now: Self.now).host == "api.open-meteo.com")
    }

    @Test func seaRequestPicksTheSeaCellAndOptionalModel() throws {
        let url = OpenMeteo.seaRequest(at: Self.pin, hour: Self.hour, model: OpenMeteo.reanalysisSeaModel, apiKey: "k")
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(url.host == "marine-api.open-meteo.com")
        #expect(items.contains(URLQueryItem(name: "cell_selection", value: "sea")))
        #expect(items.contains(URLQueryItem(name: "models", value: "era5_ocean")))
        #expect(items.contains(URLQueryItem(name: "apikey", value: "k")))
    }

    @Test func dayIsTheUtcDate() {
        // 23:30 UTC is still the 9th in UTC, whatever the device's zone.
        #expect(OpenMeteo.day(Date(timeIntervalSince1970: 1_678_404_600)) == "2023-03-09")
    }

    // MARK: Answers

    @Test func readsTheRequestedHour() throws {
        let hour = try OpenMeteo.hour(Self.hour, in: Data(Self.weatherAnswer.utf8))
        #expect(hour["temperature_2m"] == 27.8)
        #expect(hour["weather_code"] == 3)
        #expect(hour["wind_speed_10m"] == 5.4)
    }

    @Test func nullsAndMissingHoursReadAsNoValue() throws {
        #expect(try OpenMeteo.hour(Self.hour, in: Data(Self.emptySeaAnswer.utf8)).isEmpty)
        #expect(try OpenMeteo.hour(Date(timeIntervalSince1970: 0), in: Data(Self.weatherAnswer.utf8)).isEmpty)
    }

    @Test func serverErrorsThrow() {
        let answer = #"{"error":true,"reason":"Parameter 'start_date' is out of allowed range"}"#
        #expect(throws: ConditionsError.server("Parameter 'start_date' is out of allowed range")) {
            try OpenMeteo.hour(Self.hour, in: Data(answer.utf8))
        }
        #expect(throws: ConditionsError.badResponse) { try OpenMeteo.hour(Self.hour, in: Data("nope".utf8)) }
    }

    @Test func combinesAirAndSeaIntoMetricReadings() throws {
        let weather = try OpenMeteo.hour(Self.hour, in: Data(Self.weatherAnswer.utf8))
        let sea = try OpenMeteo.hour(Self.hour, in: Data(Self.seaAnswer.utf8))
        let m = OpenMeteo.conditions(weather: weather, sea: sea, coordinate: Self.pin, hour: Self.hour, fetchedAt: Self.now)
        #expect(m.source == "open-meteo")
        #expect(m.time == Self.hour)
        #expect(m.airTemperatureCelsius == 27.8)
        #expect(m.weatherCode == 3)
        #expect(m.precipitationMillimeters == 0)
        #expect(m.windGustMetersPerSecond == 8.9)
        #expect(m.seaSurfaceTemperatureCelsius == 29.0)
        #expect(m.waveHeightMeters == 0.8)
        #expect(m.swellPeriodSeconds == 9.1)
        #expect(m.seaLevelMeters == 0.12)
        // 1.8 km/h stored as m/s.
        #expect(abs((m.currentSpeedMetersPerSecond ?? 0) - 0.5) < 1e-9)
        #expect(m.currentDirectionDegrees == 255)
    }

    // MARK: Provider

    @Test func providerFallsBackToReanalysisWavesForOlderDives() async throws {
        let recorder = Recorder()
        let provider = OpenMeteoProvider { url in
            await recorder.add(url)
            if url.host == "marine-api.open-meteo.com" {
                let isReanalysis = url.query?.contains("models=era5_ocean") == true
                return Data((isReanalysis ? Self.reanalysisAnswer : Self.emptySeaAnswer).utf8)
            }
            return Data(Self.weatherAnswer.utf8)
        }
        let m = try await provider.conditions(at: Self.pin, hour: Self.hour, includeSea: true)
        #expect(m.waveHeightMeters == 1.36)
        #expect(m.seaSurfaceTemperatureCelsius == nil)
        #expect(m.airTemperatureCelsius == 27.8)
        #expect(await recorder.urls.count == 3)
    }

    @Test func providerSkipsTheSeaForFreshwater() async throws {
        let recorder = Recorder()
        let provider = OpenMeteoProvider { url in
            await recorder.add(url)
            return Data(Self.weatherAnswer.utf8)
        }
        let m = try await provider.conditions(at: Self.pin, hour: Self.hour, includeSea: false)
        #expect(m.waveHeightMeters == nil)
        #expect(await recorder.urls.map(\.host) == ["archive-api.open-meteo.com"])
    }

    @Test func providerPassesNetworkErrorsOn() async {
        let provider = OpenMeteoProvider { _ in throw URLError(.notConnectedToInternet) }
        await #expect(throws: URLError.self) {
            try await provider.conditions(at: Self.pin, hour: Self.hour, includeSea: true)
        }
    }
}

actor Recorder {
    var urls: [URL] = []
    func add(_ url: URL) { urls.append(url) }
}
