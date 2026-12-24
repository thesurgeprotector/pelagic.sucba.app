import Foundation
import Synchronization
import Testing
@testable import PelagicKit

/// Forecast requests and answers, warnings, and what is kept on the device.
struct ForecastTests {
    static let pin = Coordinate(latitude: 7.137, longitude: 134.221)

    static let weather = #"""
    {"utc_offset_seconds":32400,"timezone":"Pacific/Palau",
     "hourly":{"time":[1798066800,1798070400,1798074000],"temperature_2m":[27.7,27.8,27.2],"weather_code":[61,3,53],
       "precipitation":[1.9,0.0,0.6],"wind_speed_10m":[5.1,5.4,6.0]}}
    """#
    static let sea = #"""
    {"utc_offset_seconds":32400,"timezone":"Pacific/Palau",
     "hourly":{"time":[1798066800,1798070400,1798074000],"wave_height":[0.78,0.8,null],"ocean_current_velocity":[1.6,1.8,null]}}
    """#

    @Test func requestsAskForYesterdayToAWeekAheadInThePlacesDays() throws {
        let requests = OpenMeteo.forecastRequests(at: Self.pin, includeSea: true)
        for url in [requests.weather, try #require(requests.sea)] {
            let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            for (name, value) in ["past_days": "1", "forecast_days": "8", "timezone": "auto", "timeformat": "unixtime"] {
                #expect(items.contains(URLQueryItem(name: name, value: value)))
            }
        }
        #expect(requests.weather.host == "api.open-meteo.com")
        #expect(requests.sea?.host == "marine-api.open-meteo.com")
        #expect(OpenMeteo.forecastRequests(at: Self.pin, includeSea: false).sea == nil)
    }

    @Test func joinsAirAndSeaByHour() throws {
        let forecast = try OpenMeteo.forecast(weather: Data(Self.weather.utf8), sea: Data(Self.sea.utf8), coordinate: Self.pin)
        #expect(forecast.timeZoneIdentifier == "Pacific/Palau")
        #expect(forecast.includesSea)
        #expect(forecast.hours.map(\.waveHeightMeters) == [0.78, 0.8, nil])
        #expect(forecast.hours.map(\.windSpeedMetersPerSecond) == [5.1, 5.4, 6.0])
        #expect(abs((forecast.hours[1].currentSpeedMetersPerSecond ?? 0) - 0.5) < 1e-9)
        #expect(forecast.hour(nearest: Date(timeIntervalSince1970: 1_798_071_000))?.time == Date(timeIntervalSince1970: 1_798_070_400))
        #expect(forecast.hour(nearest: Date(timeIntervalSince1970: 1_798_090_000)) == nil)
    }

    @Test func serverErrorsAndEmptyAnswersThrow() {
        #expect(throws: ConditionsError.server("no")) {
            try OpenMeteo.forecast(weather: Data(#"{"error":true,"reason":"no"}"#.utf8), sea: nil, coordinate: Self.pin)
        }
        #expect(throws: ConditionsError.badResponse) {
            try OpenMeteo.forecast(weather: Data(#"{"hourly":{"time":[]}}"#.utf8), sea: nil, coordinate: Self.pin)
        }
    }

    @Test func withoutAZoneTheLongitudeDecides() {
        let forecast = SiteForecast(coordinate: Coordinate(latitude: 0, longitude: 134), hours: [])
        #expect(forecast.timeZone.secondsFromGMT() == 9 * 3_600)
    }

    // MARK: Warnings

    /// The shape of api.weather.gov/alerts/active, trimmed.
    static let alerts = #"""
    {"type":"FeatureCollection","features":[
     {"id":"x","properties":{"id":"a1","status":"Actual","messageType":"Alert","event":"Small Craft Advisory","headline":"Small Craft Advisory until 6 PM",
       "effective":"2026-12-24T03:00:00-10:00","onset":"2026-12-24T06:00:00-10:00","expires":"2026-12-24T12:00:00-10:00","ends":"2026-12-24T18:00:00-10:00"}},
     {"id":"x","properties":{"id":"a2","status":"Actual","messageType":"Alert","event":"High Surf Warning","headline":null,
       "effective":"2026-12-24T03:00:00-10:00","onset":null,"expires":"2026-12-24T12:00:00-10:00","ends":null}},
     {"id":"x","properties":{"id":"a3","status":"Test","messageType":"Alert","event":"Tsunami Warning"}},
     {"id":"x","properties":{"id":"a4","status":"Actual","messageType":"Cancel","event":"Gale Warning"}},
     {"id":"x","properties":{"id":"a5","status":"Actual","messageType":"Alert","event":"Heat Advisory"}}]}
    """#

    @Test func readsRealAlertsThatMatterOnTheWater() throws {
        let found = try NationalWeatherService.alerts(in: Data(Self.alerts.utf8))
        #expect(found.map(\.id) == ["a2", "a1"])
        #expect(found.map(\.level) == [.warning, .advisory])
        #expect(found[1].starts == SyncCoding.parse("2026-12-24T16:00:00Z"))
        #expect(found[1].ends == SyncCoding.parse("2026-12-25T04:00:00Z"))
        #expect(found[0].ends == SyncCoding.parse("2026-12-24T22:00:00Z"))
        #expect(throws: ConditionsError.badResponse) { try NationalWeatherService.alerts(in: Data("{}".utf8)) }
    }

    @Test(arguments: [("Special Marine Warning", true), ("Rip Current Statement", true), ("Dense Fog Advisory", true), ("Severe Thunderstorm Warning", true), ("Coastal Flood Statement", true), ("Storm Surge Warning", true),
                      ("Winter Storm Warning", false), ("Wind Chill Advisory", false), ("Flood Watch", false), ("Red Flag Warning", false)])
    func picksEventsByName(event: String, relevant: Bool) {
        #expect(NationalWeatherService.isRelevant(event) == relevant)
    }

    @Test func coastalFloodsShowWithoutCappingUnlessAWarning() {
        #expect(NationalWeatherService.level(of: "Coastal Flood Statement") == .watch)
        #expect(NationalWeatherService.level(of: "Coastal Flood Advisory") == .watch)
        #expect(NationalWeatherService.level(of: "Coastal Flood Warning") == .warning)
    }

    @Test func onlyUSPlacesAreCovered() {
        let service = NationalWeatherServiceProvider()
        #expect(service.covers(countryCode: "us") && service.covers(countryCode: "GU"))
        #expect(!service.covers(countryCode: "PH") && !service.covers(countryCode: nil))
    }

    // MARK: Service

    final class Source: ForecastProvider, MarineAlertsProvider {
        struct State { var calls = 0; var down = false; var alertsDown = false }
        let state = Mutex(State())

        func forecast(at coordinate: Coordinate, includeSea: Bool) async throws -> SiteForecast {
            try state.withLock { s in
                s.calls += 1
                if s.down { throw ConditionsError.badResponse }
            }
            return SiteForecast(coordinate: coordinate, includesSea: includeSea, hours: [])
        }
        func covers(countryCode: String?) -> Bool { countryCode == "US" }
        func alerts(at coordinate: Coordinate) async throws -> [MarineAlert] {
            if state.withLock({ $0.alertsDown }) { throw ConditionsError.badResponse }
            return [MarineAlert(id: "1", event: "Gale Warning", level: .warning)]
        }
        var calls: Int { state.withLock { $0.calls } }
    }

    @MainActor @Test func keepsAFreshForecastAndAsksAgainLater() async throws {
        let source = Source()
        let service = ForecastService(provider: source, alerts: source)
        let first = try await service.report(at: Self.pin, includeSea: true, countryCode: "US")
        #expect(first.warnings == .checked && first.alerts.count == 1 && !first.isSaved)
        _ = try await service.report(at: Self.pin, includeSea: true, countryCode: "US")
        #expect(source.calls == 1)
        _ = try await service.report(at: Self.pin, includeSea: true, countryCode: "US", now: .now.addingTimeInterval(1_801))
        #expect(source.calls == 2)
    }

    @MainActor @Test func offlineShowsTheSavedForecastAcrossLaunches() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Forecasts-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = Source()
        _ = try await ForecastService(provider: source, alerts: source, folder: folder).report(at: Self.pin, includeSea: true, countryCode: "US")

        source.state.withLock { $0.down = true }
        let relaunched = ForecastService(provider: source, alerts: source, folder: folder)
        let old = try await relaunched.report(at: Self.pin, includeSea: true, countryCode: "US")
        #expect(old.isSaved)
        #expect(old.warnings == .notChecked) // never call old warnings current
        await #expect(throws: ConditionsError.badResponse) {
            try await relaunched.report(at: Self.pin, includeSea: true, countryCode: "US", now: .now.addingTimeInterval(4 * 86_400))
        }
        await #expect(throws: ConditionsError.badResponse) {
            try await relaunched.report(at: Coordinate(latitude: 1, longitude: 1), includeSea: true, countryCode: "US")
        }
    }

    @MainActor @Test func aFailedWarningsCheckNeverReadsAsNoWarnings() async throws {
        let source = Source()
        source.state.withLock { $0.alertsDown = true }
        let service = ForecastService(provider: source, alerts: source)
        #expect(try await service.report(at: Self.pin, includeSea: true, countryCode: "US").warnings == .notChecked)
        #expect(try await service.report(at: Self.pin, includeSea: false, countryCode: "PH").warnings == .notCovered)
        // It is tried again at once, not after half an hour.
        source.state.withLock { $0.alertsDown = false }
        #expect(try await service.report(at: Self.pin, includeSea: true, countryCode: "US").warnings == .checked)
    }
}
