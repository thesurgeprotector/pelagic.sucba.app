import Foundation
import Testing
@testable import PelagicKit

/// Tide stage from hourly sea levels, and the other log automations:
/// gas used, numbering and surface interval switches, settings storage.
struct TideAndLogTests {
    static let start = Date(timeIntervalSince1970: TimeInterval(1_700_000_000 - 1_700_000_000 % 3600))
    /// A semidiurnal tide: high at `start` + 3 h, 12.42 h period, 1 m amplitude.
    static func series(hours: Int = 72, amplitude: Double = 1, highAt: Double = 3) -> [TideStage.Sample] {
        (0..<hours).map { h in
            let phase = 2 * Double.pi * (Double(h) - highAt) / 12.42
            return TideStage.Sample(time: start.addingTimeInterval(Double(h) * 3600), meters: amplitude * cos(phase))
        }
    }
    static func hour(_ h: Double) -> Date { start.addingTimeInterval(h * 3600) }

    // MARK: Tide

    @Test func findsHighsAndLowsToTheMinute() throws {
        let turns = TideStage.turns(in: Self.series())
        let first = try #require(turns.first)
        #expect(first.kind == .high)
        #expect(abs(first.time.timeIntervalSince(Self.hour(3))) < 5 * 60)
        let low = try #require(turns.dropFirst().first)
        #expect(low.kind == .low)
        #expect(abs(low.time.timeIntervalSince(Self.hour(3 + 6.21))) < 5 * 60)
    }

    @Test func stagesThroughTheCycle() throws {
        let s = Self.series()
        #expect(TideStage.at(Self.hour(3.5), samples: s)?.stage == .high)     // 30 min after high
        #expect(TideStage.at(Self.hour(2.5), samples: s)?.stage == .high)     // 30 min before high
        let falling = try #require(TideStage.at(Self.hour(6), samples: s))
        #expect(falling.stage == .falling)
        #expect(falling.previous?.kind == .high && falling.next?.kind == .low)
        #expect(TideStage.at(Self.hour(9.5), samples: s)?.stage == .low)
        #expect(TideStage.at(Self.hour(12), samples: s)?.stage == .rising)
    }

    @Test func flatShortOrOutOfRangeSeriesHaveNoTide() {
        #expect(TideStage.at(Self.hour(6), samples: Self.series(amplitude: 0.01)) == nil)
        #expect(TideStage.at(Self.hour(1), samples: Array(Self.series().prefix(2))) == nil)
        #expect(TideStage.at(Self.hour(100), samples: Self.series()) == nil)
    }

    @Test func noTurnInTheSeriesFollowsTheSlope() {
        // Six hours of a rising tide, no high or low inside.
        let rising = Array(Self.series(highAt: 6.11).prefix(7))
        #expect(TideStage.at(Self.hour(3), samples: rising)?.stage == .rising)
    }

    // MARK: Gas used

    @Test func gasUsedFromPressuresAndTank() throws {
        // AL80 (11.1 L), 200 → 60 bar: 140 bar × 11.1 L = 1554 L.
        let result = try #require(GasConsumption.forDive(SampleDives.morningReef))
        #expect(result.usedBar == 140)
        #expect(abs((result.usedLiters ?? 0) - 1554) < 0.01)
        #expect(GasConsumption.gasUsedLiters(startPressureBar: 50, endPressureBar: 60, waterCapacityLiters: 12) == nil)
        #expect(GasConsumption.gasUsedLiters(startPressureBar: 200, endPressureBar: 50, waterCapacityLiters: 0) == nil)
    }

    // MARK: Numbers and surface interval switches

    @Test func numberingOffKeepsOnlyTypedNumbers() {
        let a = DiveNumbering.Entry(id: UUID(), startTime: Date(timeIntervalSince1970: 0), manualNumber: nil)
        let b = DiveNumbering.Entry(id: UUID(), startTime: Date(timeIntervalSince1970: 100), manualNumber: 42)
        #expect(DiveNumbering.numbers(for: [a, b], automatic: false) == [b.id: 42])
        #expect(DiveNumbering.numbers(for: [a, b]) == [a.id: 1, b.id: 42])
    }

    @Test func surfaceIntervalOffKeepsOnlyATypedOne() {
        let first = SampleDives.morningReef
        var second = SampleDives.afternoonReef
        #expect(SurfaceInterval.seconds(for: second, in: [first, second]) != nil)
        #expect(SurfaceInterval.seconds(for: second, in: [first, second], automatic: false) == nil)
        second.details.surfaceIntervalOverrideSeconds = 3600
        #expect(SurfaceInterval.seconds(for: second, in: [first, second], automatic: false) == 3600)
    }

    @Test func longSurfaceIntervalsReadAsDays() {
        #expect(SurfaceInterval.display(90 * 60) == .duration(90 * 60))
        #expect(SurfaceInterval.display(36 * 3600) == .duration(36 * 3600))
        #expect(SurfaceInterval.display(36 * 3600 + 60) == .days(1))
        #expect(SurfaceInterval.display(3.5 * 86_400) == .days(3))
    }

    // MARK: Settings

    @Test func everySwitchStartsOnAndOldSettingsLoad() throws {
        let fresh = LogAutomationSettings()
        #expect(fresh.diveNumbers && fresh.surfaceInterval && fresh.gasConsumption && fresh.sunTags && fresh.moonPhase && fresh.tideStage && fresh.likelySpecies)
        // Saved by a version with fewer switches: the missing ones start on.
        let old = try JSONDecoder().decode(LogAutomationSettings.self, from: Data(#"{"moonPhase":false}"#.utf8))
        #expect(!old.moonPhase && old.tideStage && old.likelySpecies)
        let round = try JSONDecoder().decode(LogAutomationSettings.self, from: JSONEncoder().encode(old))
        #expect(round == old)
    }

    @MainActor @Test func preferencesKeepTheSwitches() {
        let defaults = UserDefaults(suiteName: "log-automation-\(UUID())")!
        let store = PreferencesStore(defaults: defaults)
        #expect(store.logAutomation == LogAutomationSettings())
        store.logAutomation.sunTags = false
        #expect(PreferencesStore(defaults: defaults).logAutomation.sunTags == false)
    }
}
