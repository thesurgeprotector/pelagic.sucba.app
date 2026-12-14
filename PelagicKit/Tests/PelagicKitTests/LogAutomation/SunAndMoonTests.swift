import Foundation
import Testing
@testable import PelagicKit

/// Sunrise, sunset, night/dawn/dusk tags and the moon phase. Reference
/// times are well-known almanac values; the app allows 2 minutes.
struct SunAndMoonTests {
    static func utc(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }
    static func near(_ a: Date?, _ b: String, minutes: Double = 2) -> Bool {
        guard let a else { return false }
        return abs(a.timeIntervalSince(utc(b))) <= minutes * 60
    }

    static let greenwich = Coordinate(latitude: 51.4769, longitude: 0)
    static let catalina = Coordinate(latitude: 33.39, longitude: -118.42)
    static let tromso = Coordinate(latitude: 69.65, longitude: 18.96)

    // MARK: Sun

    @Test func greenwichMidsummer() {
        // 04:43 and 21:21 British Summer Time.
        let day = SunTimes.day(containing: Self.utc("2024-06-21T12:00:00Z"), at: Self.greenwich)
        #expect(Self.near(day.sunrise, "2024-06-21T03:43:00Z"))
        #expect(Self.near(day.sunset, "2024-06-21T20:21:00Z"))
    }

    @Test func equatorAtTheEquinox() {
        let day = SunTimes.day(containing: Self.utc("2024-03-20T12:00:00Z"), at: Coordinate(latitude: 0, longitude: 0))
        #expect(Self.near(day.sunrise, "2024-03-20T06:04:00Z"))
        #expect(Self.near(day.sunset, "2024-03-20T18:11:00Z"))
    }

    @Test func dayIsTheSolarDayAtThePlace() {
        // 01:00 UTC is 17:00 the evening before in California: that day's sun.
        let day = SunTimes.day(containing: Self.utc("2024-12-16T01:00:00Z"), at: Self.catalina)
        #expect(Self.near(day.sunrise, "2024-12-15T14:51:00Z"))
        #expect(Self.near(day.sunset, "2024-12-16T00:48:00Z"))
    }

    @Test func polarNightAndMidnightSun() {
        let winter = SunTimes.day(containing: Self.utc("2024-12-21T12:00:00Z"), at: Self.tromso)
        #expect(winter.alwaysDown && winter.sunrise == nil && winter.sunset == nil)
        let summer = SunTimes.day(containing: Self.utc("2024-06-21T12:00:00Z"), at: Self.tromso)
        #expect(summer.alwaysUp && summer.sunrise == nil)
    }

    // MARK: Day, dawn, dusk, night

    @Test func periodsAroundSunriseAndSunset() {
        // Catalina, 15 Dec 2024: sunrise ~14:51 UTC, sunset ~00:48 UTC on the 16th.
        // Night after sunset up to 3 h before sunrise; then early morning until sunrise; then day.
        func at(_ s: String) -> DaylightPeriod { DaylightPeriod.at(Self.utc(s), coordinate: Self.catalina) }
        #expect(at("2024-12-15T11:00:00Z") == .night)   // 3 h 51 before sunrise
        #expect(at("2024-12-15T12:00:00Z") == .dawn)    // 2 h 51 before
        #expect(at("2024-12-15T14:30:00Z") == .dawn)    // 21 min before
        #expect(at("2024-12-15T15:00:00Z") == .day)     // just after sunrise
        #expect(at("2024-12-15T18:00:00Z") == .day)
        #expect(at("2024-12-16T00:10:00Z") == .day)     // 38 min before sunset
        #expect(at("2024-12-16T01:00:00Z") == .night)   // 12 min after sunset
        #expect(at("2024-12-16T02:00:00Z") == .night)
        #expect(DaylightPeriod.at(Self.utc("2024-12-21T12:00:00Z"), coordinate: Self.tromso) == .night)
        #expect(DaylightPeriod.at(Self.utc("2024-06-21T23:00:00Z"), coordinate: Self.tromso) == .day)
    }

    static func dive(_ s: String, types: Set<DiveType> = [], pin: Coordinate? = catalina) -> DiveLog {
        var dive = DiveLog(startTime: utc(s))
        dive.location.coordinate = pin
        dive.details.diveTypes = types
        return dive
    }

    @Test func newDivesGetTheirTag() {
        #expect(SunTags.applying(to: Self.dive("2024-12-16T02:00:00Z", types: [.shore]), previous: nil).details.diveTypes == [.shore, .night])
        #expect(SunTags.applying(to: Self.dive("2024-12-15T14:30:00Z"), previous: nil).details.diveTypes == [.dawn])
        #expect(SunTags.applying(to: Self.dive("2024-12-16T00:10:00Z"), previous: nil).details.diveTypes == [])
        #expect(SunTags.applying(to: Self.dive("2024-12-15T18:00:00Z"), previous: nil).details.diveTypes == [])
        // No place, no tag.
        #expect(SunTags.applying(to: Self.dive("2024-12-16T02:00:00Z", pin: nil), previous: nil).details.diveTypes == [])
    }

    @Test func aRemovedTagStaysRemovedUntilTheTimeOrPlaceChanges() {
        let saved = Self.dive("2024-12-16T02:00:00Z", types: [.night])
        var edited = saved
        edited.details.diveTypes = [.reef]
        #expect(SunTags.applying(to: edited, previous: saved).details.diveTypes == [.reef])
        // Moved to the morning: the night tag goes, dawn comes.
        var moved = saved
        moved.startTime = Self.utc("2024-12-15T14:30:00Z")
        #expect(SunTags.applying(to: moved, previous: saved).details.diveTypes == [.dawn])
        // Moved to the middle of the day: no tag.
        moved.startTime = Self.utc("2024-12-15T19:00:00Z")
        #expect(SunTags.applying(to: moved, previous: saved).details.diveTypes == [])
    }

    // MARK: Moon

    @Test func moonAtKnownPhases() {
        // January 2024: new 11th 11:57, first quarter 18th 03:53, full 25th 17:54, last quarter 2 Feb 23:18 (UTC).
        let new = MoonPhase.at(Self.utc("2024-01-11T11:57:00Z"))
        #expect(new.name == .new && new.illumination < 0.01)
        let first = MoonPhase.at(Self.utc("2024-01-18T03:53:00Z"))
        #expect(first.name == .firstQuarter && first.waxing && abs(first.illumination - 0.5) < 0.02)
        let full = MoonPhase.at(Self.utc("2024-01-25T17:54:00Z"))
        #expect(full.name == .full && full.illumination > 0.99)
        let last = MoonPhase.at(Self.utc("2024-02-02T23:18:00Z"))
        #expect(last.name == .lastQuarter && !last.waxing && abs(last.illumination - 0.5) < 0.02)
    }

    @Test func moonBetweenPhases() {
        let crescent = MoonPhase.at(Self.utc("2024-01-14T12:00:00Z"))
        #expect(crescent.name == .waxingCrescent)
        #expect(abs(crescent.illumination - 0.124) < 0.01)
        #expect(abs(crescent.ageDays - 3.0) < 0.5)
        #expect(MoonPhase.at(Self.utc("2024-01-22T00:00:00Z")).name == .waxingGibbous)
        #expect(MoonPhase.at(Self.utc("2024-01-29T00:00:00Z")).name == .waningGibbous)
        #expect(MoonPhase.at(Self.utc("2024-02-06T00:00:00Z")).name == .waningCrescent)
    }

    // MARK: Dive page summary

    @Test func skyFollowsTheSwitches() throws {
        var dive = Self.dive("2024-12-16T02:00:00Z")
        let all = try #require(DiveSky.make(for: dive, settings: LogAutomationSettings()))
        #expect(all.period == .night && all.sun?.sunset != nil && all.moon != nil && all.tide == nil)
        #expect(all.missingTide == .notLookedUp)
        #expect(DiveSky.make(for: Self.dive("2021-12-16T02:00:00Z"), settings: LogAutomationSettings())?.missingTide == .tooOld)
        let off = LogAutomationSettings(sunTags: false, moonPhase: false, tideStage: false)
        #expect(DiveSky.make(for: dive, settings: off) == nil)
        // The tide comes from a lookup.
        var readings = MeasuredConditions(time: dive.startTime, coordinate: Self.catalina, source: "test")
        readings.tide = TideStage(stage: .rising)
        dive.environment.measured = readings
        #expect(DiveSky.make(for: dive, settings: off) == nil)
        #expect(DiveSky.make(for: dive, settings: LogAutomationSettings(sunTags: false, moonPhase: false))?.tide?.stage == .rising)
    }
}
