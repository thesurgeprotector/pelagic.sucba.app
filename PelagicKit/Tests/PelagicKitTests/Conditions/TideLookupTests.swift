import Foundation
import Testing
@testable import PelagicKit

/// The tide stage that comes with the conditions lookup.
struct TideLookupTests {
    static let pin = OpenMeteoTests.pin
    static let hour = OpenMeteoTests.hour // 2023-03-10T01:00:00Z

    /// Sea answer for 9-11 March with a tide: high at 01:00 on the 10th.
    static var seaAnswer: String {
        let first = 1_678_320_000 // 2023-03-09T00:00:00Z
        let times = (0..<72).map { first + $0 * 3600 }
        let levels = times.map { t -> String in
            let hours = Double(t - 1_678_410_000) / 3600
            return String(format: "%.3f", 0.6 * cos(2 * Double.pi * hours / 12.42))
        }
        return #"{"hourly":{"time":[\#(times.map(String.init).joined(separator: ","))],"wave_height":[\#(Array(repeating: "0.8", count: 72).joined(separator: ","))],"sea_level_height_msl":[\#(levels.joined(separator: ","))]}}"#
    }

    @Test func seaRequestCoversTheDayBeforeAndAfter() throws {
        let url = OpenMeteo.seaRequest(at: Self.pin, hour: Self.hour)
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.first { $0.name == "start_date" }?.value == "2023-03-09")
        #expect(items.first { $0.name == "end_date" }?.value == "2023-03-11")
        // The air lookup stays one day.
        let weather = try #require(URLComponents(url: OpenMeteo.weatherRequest(at: Self.pin, hour: Self.hour, now: OpenMeteoTests.now), resolvingAgainstBaseURL: false)?.queryItems)
        #expect(weather.first { $0.name == "start_date" }?.value == "2023-03-10")
    }

    @Test func readsAWholeSeries() throws {
        let series = try OpenMeteo.series("sea_level_height_msl", in: Data(Self.seaAnswer.utf8))
        #expect(series.count == 72)
        #expect(series.first?.time == Date(timeIntervalSince1970: 1_678_320_000))
        #expect(try OpenMeteo.series("missing", in: Data(Self.seaAnswer.utf8)).isEmpty)
        // Nulls are left out.
        #expect(try OpenMeteo.series("wave_height", in: Data(OpenMeteoTests.emptySeaAnswer.utf8)).isEmpty)
    }

    @Test func providerAddsTheTideStage() async throws {
        let provider = OpenMeteoProvider { url in
            Data((url.host == "marine-api.open-meteo.com" ? Self.seaAnswer : OpenMeteoTests.weatherAnswer).utf8)
        }
        let m = try await provider.conditions(at: Self.pin, hour: Self.hour, includeSea: true)
        #expect(m.tide?.stage == .high)
        #expect(m.tide?.previous?.kind == .high)
        #expect(m.tide?.next?.kind == .low)
        #expect(m.lookupVersion == MeasuredConditions.currentLookupVersion)
    }

    @Test func readingsFromBeforeTidesAreLookedUpAgain() throws {
        let now = ISO8601DateFormatter().date(from: "2026-12-14T00:00:00Z")!
        var dive = ConditionsAutofillTests.dive()
        var readings = ConditionsAutofillTests.readings()
        dive.environment.measured = readings
        #expect(ConditionsAutofill.skip(dive, coordinate: Self.pin, now: now) == .upToDate)
        readings.lookupVersion = nil
        dive.environment.measured = readings
        #expect(ConditionsAutofill.skip(dive, coordinate: Self.pin, now: now) == nil)
    }

    @Test func oldSavedReadingsDecodeAsTheFirstLookup() throws {
        let json = #"{"time":0,"coordinate":{"latitude":1,"longitude":2},"source":"open-meteo","fetchedAt":0}"#
        let decoded = try JSONDecoder().decode(MeasuredConditions.self, from: Data(json.utf8))
        #expect(decoded.lookupVersion == nil && decoded.tide == nil && !decoded.isCurrentLookup)
    }
}
