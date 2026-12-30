import Foundation
import Testing
@testable import PelagicKit

/// The divability score (docs/divability-and-planning.md). Other platforms
/// follow these numbers.
struct DivabilityTests {
    static let pin = Coordinate(latitude: 20.6, longitude: -156.5) // open water off Maui
    static let zone = "Pacific/Honolulu"

    /// A calm, clear hour unless told otherwise.
    static func hour(_ time: Date = date("2026-12-24T20:00:00Z"), wind: Double? = 3, gust: Double? = nil, waves: Double? = 0.4, wavePeriod: Double? = 4, swell: Double? = nil, swellPeriod: Double? = nil, current: Double? = 0.1, code: Int? = 1, rain: Double? = 0, seaLevel: Double? = nil) -> MeasuredConditions {
        MeasuredConditions(time: time, coordinate: pin, source: "test", fetchedAt: time, weatherCode: code, precipitationMillimeters: rain,
                           windSpeedMetersPerSecond: wind, windGustMetersPerSecond: gust, waveHeightMeters: waves, wavePeriodSeconds: wavePeriod,
                           swellHeightMeters: swell, swellPeriodSeconds: swellPeriod, currentSpeedMetersPerSecond: current, seaLevelMeters: seaLevel)
    }

    static func date(_ text: String) -> Date { SyncCoding.parse(text)! }

    // MARK: One hour

    @Test func aCalmHourScoresFullMarks() throws {
        let result = try #require(Divability.score(Self.hour(), includesSea: true, rainLastDay: 0))
        #expect(result.score == 100)
        #expect(result.parts.isEmpty)
        #expect(result.band == .great)
    }

    @Test func theWorstFactorCountsInFullAndOthersByAQuarter() throws {
        // Waves 1.5 m cost 40; wind 8 m/s costs 15 × ¼ = 3.75.
        let result = try #require(Divability.score(Self.hour(wind: 8, waves: 1.5, wavePeriod: nil), includesSea: true))
        #expect(result.score == 56)
        #expect(result.parts.map(\.factor) == [.waves, .wind])
        #expect(result.band == .fair)
    }

    @Test func oneBadFactorSinksTheScore() throws {
        #expect(try #require(Divability.score(Self.hour(waves: 3.5, wavePeriod: nil), includesSea: true)).score == 5)
        #expect(try #require(Divability.score(Self.hour(code: 95), includesSea: true)).score == 10)
        #expect(try #require(Divability.score(Self.hour(current: 1.5), includesSea: true)).score == 10)
    }

    @Test func bandsRunInStraightLines() {
        #expect(Divability.wavePenalty(height: 0.2) == 0)
        #expect(abs(Divability.wavePenalty(height: 1.25) - 30) < 1e-9)
        #expect(Divability.wavePenalty(height: 9) == 95)
        #expect(abs(Divability.windPenalty(speed: 6.5, gust: nil) - 7.5) < 1e-9)
        #expect(abs(Divability.windPenalty(speed: 5, gust: 14) - Divability.windPenalty(speed: 10, gust: nil)) < 1e-9)
        #expect(abs(Divability.currentPenalty(speed: 0.75) - 40) < 1e-9)
    }

    @Test func longSwellReachesDeeperThanShortWaves() throws {
        let short = try #require(Divability.surgeSpeed(height: 1, period: 5))
        let long = try #require(Divability.surgeSpeed(height: 1, period: 12))
        #expect(abs(short - 0.1256) < 0.001)
        #expect(abs(long - 0.1980) < 0.001)
        #expect(Divability.surgeSpeed(height: 1, period: 0) == nil)
        #expect(Divability.surgeSpeed(height: nil, period: 8) == nil)
    }

    @Test func noScoreWithoutWindOrSeaReadings() {
        #expect(Divability.score(Self.hour(wind: nil), includesSea: true) == nil)
        #expect(Divability.score(Self.hour(waves: nil), includesSea: true) == nil)
        // Fresh water needs no waves.
        #expect(Divability.score(Self.hour(waves: nil), includesSea: false)?.score == 100)
    }

    @Test func freshWaterIgnoresTheNearestSea() {
        #expect(Divability.score(Self.hour(waves: 4, current: 2), includesSea: false)?.score == 100)
    }

    @Test func officialAlertsCapTheScore() throws {
        let gale = MarineAlert(id: "1", event: "Gale Warning", level: .warning)
        let small = MarineAlert(id: "2", event: "Small Craft Advisory", level: .advisory)
        let watch = MarineAlert(id: "3", event: "Rip Current Statement", level: .watch)
        let warned = try #require(Divability.score(Self.hour(), includesSea: true, alerts: [small, gale]))
        #expect(warned.score == 15)
        #expect(warned.cappedBy == gale)
        #expect(Divability.score(Self.hour(), includesSea: true, alerts: [small])?.score == 50)
        #expect(Divability.score(Self.hour(), includesSea: true, alerts: [watch])?.score == 100)
        // Already worse than the cap: the forecast is the reason, not the alert.
        let rough = try #require(Divability.score(Self.hour(waves: 3, wavePeriod: nil), includesSea: true, alerts: [gale]))
        #expect(rough.score == 5)
        #expect(rough.cappedBy == nil)
    }

    @Test func bandEdges() {
        #expect([100, 80, 79, 60, 59, 40, 39, 20, 19, 0].map(Divability.Band.init(score:)) == [.great, .great, .good, .good, .fair, .fair, .poor, .poor, .bad, .bad])
    }

    // MARK: Days

    /// Hourly forecast from midnight in Honolulu (10:00 UTC) on Dec 24.
    static func forecast(hours: Int = 48, _ change: (Int, inout MeasuredConditions) -> Void = { _, _ in }) -> SiteForecast {
        let start = date("2026-12-24T10:00:00Z")
        return SiteForecast(coordinate: pin, fetchedAt: start, timeZoneIdentifier: zone, hours: (0..<hours).map { i in
            var h = hour(start.addingTimeInterval(Double(i) * 3_600))
            change(i, &h)
            return h
        })
    }

    @Test func daysFollowThePlacesClockAndOnlyDaylightCounts() {
        let days = DivabilityDay.days(in: Self.forecast(), now: Self.date("2026-12-24T10:00:00Z"))
        #expect(days.map(\.date) == [Self.date("2026-12-24T10:00:00Z"), Self.date("2026-12-25T10:00:00Z")])
        // Sunrise about 7:00, sunset about 17:50 in late December.
        #expect(days[0].hours.first?.conditions.time == Self.date("2026-12-24T17:00:00Z") || days[0].hours.first?.conditions.time == Self.date("2026-12-24T18:00:00Z"))
        #expect(days[0].hours.last?.conditions.time == Self.date("2026-12-25T03:00:00Z"))
    }

    @Test func theBestWindowIsTheBestThreeHoursInARow() throws {
        // Windy all day except 11:00 to 14:00.
        let forecast = Self.forecast(hours: 24) { i, h in if !(11...13).contains(i) { h.windSpeedMetersPerSecond = 12 } }
        let day = try #require(DivabilityDay.days(in: forecast, now: Self.date("2026-12-24T10:00:00Z")).first)
        let best = try #require(day.best)
        #expect(best.start == Self.date("2026-12-24T21:00:00Z"))
        #expect(best.end == Self.date("2026-12-25T00:00:00Z"))
        #expect(best.divability.score == 100)
        #expect(best.conditions.time == Self.date("2026-12-24T22:00:00Z"))
    }

    @Test func tiesGoToTheEarliestWindowAndHoursGoneAreLeftOut() throws {
        let now = Self.date("2026-12-24T23:30:00Z") // 13:30
        let day = try #require(DivabilityDay.days(in: Self.forecast(hours: 24), now: now).first)
        #expect(day.best?.start == Self.date("2026-12-24T23:00:00Z"))
    }

    @Test func lateInTheDayTheWindowShrinksThenGoes() throws {
        let late = try #require(DivabilityDay.days(in: Self.forecast(hours: 24), now: Self.date("2026-12-25T03:10:00Z")).first)
        #expect(late.best?.end == Self.date("2026-12-25T04:00:00Z"))
        let night = try #require(DivabilityDay.days(in: Self.forecast(hours: 24), now: Self.date("2026-12-25T06:00:00Z")).first)
        #expect(night.best == nil)
    }

    @Test func aWindowNeverSpansAGap() throws {
        var forecast = Self.forecast(hours: 24)
        // Only 9, 10 and 12, 13, 14 o'clock are known.
        forecast.hours = [9, 10, 12, 13, 14].map { forecast.hours[$0] }
        let day = try #require(DivabilityDay.days(in: forecast, now: Self.date("2026-12-24T10:00:00Z")).first)
        #expect(day.best?.start == Self.date("2026-12-24T22:00:00Z"))
    }

    @Test func rainFromTheDayBeforeCounts() {
        let forecast = Self.forecast { i, h in h.precipitationMillimeters = i < 24 ? 2 : 0 }
        #expect(forecast.rainMillimeters(in24HoursBefore: Self.date("2026-12-25T09:00:00Z")) == 48)
        #expect(forecast.rainMillimeters(in24HoursBefore: Self.date("2026-12-25T21:00:00Z")) == 24)
        #expect(forecast.rainMillimeters(in24HoursBefore: Self.date("2026-12-24T12:00:00Z")) == nil)
    }

    @Test func alertsOnlyCapTheHoursTheyCover() throws {
        let gale = MarineAlert(id: "1", event: "Gale Warning", level: .warning, starts: Self.date("2026-12-25T10:00:00Z"), ends: Self.date("2026-12-26T10:00:00Z"))
        let days = DivabilityDay.days(in: Self.forecast(), alerts: [gale], now: Self.date("2026-12-24T10:00:00Z"))
        #expect(days.map { $0.best?.divability.score } == [100, 15])
    }

    // MARK: Tides

    @Test func slackIsHalfAnHourEachSideOfATurn() throws {
        // A 12-hour tide: high at 03:00, 15:00, … after midnight.
        let forecast = Self.forecast(hours: 24) { i, h in h.seaLevelMeters = sin(Double(i) / 12 * 2 * .pi) }
        let slacks = Tides.slacks(in: forecast, from: Self.date("2026-12-24T10:00:00Z"), to: Self.date("2026-12-25T10:00:00Z"))
        #expect(slacks.map(\.turn.kind) == [.high, .low, .high, .low])
        let first = try #require(slacks.first)
        #expect(abs(first.turn.time.timeIntervalSince(Self.date("2026-12-24T13:00:00Z"))) < 60)
        #expect(first.end.timeIntervalSince(first.start) == 3_600)
        #expect(Tides.turns(in: Self.forecast { _, h in h.seaLevelMeters = 0.01 }).isEmpty)
    }
}
