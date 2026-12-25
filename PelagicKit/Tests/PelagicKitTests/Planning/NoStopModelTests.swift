import Foundation
import Testing
@testable import PelagicKit

/// Expected minutes were worked out separately, by stepping the tissues
/// second by second instead of with the closed formula.
struct NoStopModelTests {
    static let rested = TissueState.rested
    static func limits(_ mix: GasMix, _ caution: DiveCaution, _ depths: [Double], after state: TissueState = rested) -> [Int?] {
        depths.map { state.noStopMinutes(atDepthMeters: $0, mix: mix, caution: caution) }
    }

    @Test func airLimitsForARestedDiver() {
        let depths: [Double] = [12, 18, 24, 30, 40]
        #expect(Self.limits(.air, .low, depths) == [157, 54, 25, 14, 8])
        #expect(Self.limits(.air, .medium, depths) == [123, 43, 20, 12, 6])
        #expect(Self.limits(.air, .high, depths) == [94, 33, 15, 9, 5])
    }

    /// dive-tables.com's published ZH-L16C table for a surfacing factor of
    /// 85% and air (read 2026-12-25). It counts 10 m as 1 bar.
    @Test func matchesAPublishedTable() throws {
        for (depth, minutes) in [(18.0, 43), (20, 32), (25, 18), (30, 12), (40, 6)] {
            let ours = try #require(Self.rested.noStopMinutes(atDepthMeters: depth, mix: .air, caution: .medium))
            #expect(abs(ours - minutes) <= 1, "\(depth) m")
        }
    }

    /// US Navy Diving Manual revision 7, no-stop limits on air (feet, minutes).
    @Test func mediumIsNeverLongerThanTheNavysLimits() throws {
        for (feet, minutes) in [(40.0, 163), (50, 92), (60, 63), (70, 48), (80, 39), (90, 33), (100, 25), (110, 20), (120, 15), (130, 12)] {
            let ours = try #require(Self.rested.noStopMinutes(atDepthMeters: UnitConversion.meters(fromFeet: feet), mix: .air, caution: .medium))
            #expect(ours <= minutes, "\(feet) ft")
        }
    }

    @Test func nitroxGivesMoreTime() {
        #expect(Self.limits(.nitrox(32), .medium, [18, 24, 30]) == [77, 35, 19])
        #expect(Self.limits(.nitrox(32), .high, [18, 24, 30]) == [63, 27, 15])
    }

    @Test func shallowDivesHaveNoPracticalLimit() {
        #expect(Self.limits(.air, .medium, [5]) == [nil])
    }

    @Test func aBreakGivesTimeBack() {
        let first = Self.rested.after(minutes: 40, atDepthMeters: 18, mix: .air)
        let expected: [(Double, [Int?])] = [(0, [41, 3, 1]), (30, [86, 30, 18]), (60, [102, 39, 20]), (120, [117, 42, 20]), (240, [122, 43, 20])]
        for (minutes, limits) in expected {
            #expect(Self.limits(.air, .medium, [12, 18, 24], after: first.afterSurface(minutes: minutes)) == limits, "\(minutes) min")
        }
    }

    @Test func aTissueOverItsLimitLeavesNoTime() {
        let over = Self.rested.after(minutes: 60, atDepthMeters: 30, mix: .air)
        #expect(!over.canSurface(.low))
        #expect(over.noStopMinutes(atDepthMeters: 10, mix: .air, caution: .medium) == 0)
        #expect(over.noStopMinutes(DiveShape(maxDepthMeters: 10), mix: .air, caution: .medium) == 0)
    }

    // MARK: Shape

    @Test func theShapeKeepsTheAverage() {
        for (deep, average) in [(30.0, 18.0), (18, 11), (30, 9), (30, 4), (40, 14)] {
            let levels = DiveShape(maxDepthMeters: deep, averageDepthMeters: average).levels
            #expect(abs(levels.reduce(0) { $0 + $1.depthMeters * $1.share } - average) < 1e-9)
            #expect(abs(levels.reduce(0) { $0 + $1.share } - 1) < 1e-9)
            #expect(levels[0].depthMeters == deep && levels[1].depthMeters > 0 && levels.allSatisfy { $0.share > 0 })
        }
        #expect(DiveShape(maxDepthMeters: 20).levels == [.init(depthMeters: 20, share: 1)])
        #expect(DiveShape(maxDepthMeters: 20, averageDepthMeters: 25).levels.count == 1) // a typing slip
    }

    @Test func aShallowerAverageAllowsALongerDive() {
        func limit(_ deep: Double, _ average: Double?, _ mix: GasMix = .air) -> Int? {
            Self.rested.noStopMinutes(DiveShape(maxDepthMeters: deep, averageDepthMeters: average), mix: mix, caution: .medium)
        }
        #expect(limit(30, nil) == 12)
        #expect(limit(30, 18) == 36)
        #expect(limit(30, 18, .nitrox(32)) == 57)
        #expect(limit(30, 9) == 68)
        #expect(limit(18, 11) == 129)
    }

    // MARK: Oxygen

    @Test func oxygenPressureAndEquivalentAirDepth() {
        #expect(abs(NitroxMath.ppO2(atDepthMeters: 30, mix: .nitrox(32)) - 1.28) < 1e-9)
        #expect(abs(NitroxMath.ppO2(atDepthMeters: 0, mix: .air) - 0.21) < 1e-9)
        #expect(abs(NitroxMath.equivalentAirDepthMeters(atDepthMeters: 30, mix: .nitrox(32)) - 24.43) < 0.01)
        #expect(abs(NitroxMath.equivalentAirDepthMeters(atDepthMeters: 30, mix: .air) - 30) < 1e-9)
    }

    // MARK: Chart

    @Test func theChartHasEveryMeterOrEveryFiveFeet() throws {
        let metric = try #require(NoStopChart.make(for: .air, caution: .medium, in: .metric))
        #expect(metric.rows.map(\.depthMeters) == (9...40).map(Double.init))
        #expect(metric.gasLimitMeters == nil)
        #expect(metric.rows.first { $0.depthMeters == 30 }?.minutes == 12)
        let feet = try #require(NoStopChart.make(for: .air, caution: .medium, in: .imperial)).rows.map { UnitConversion.feet(fromMeters: $0.depthMeters).rounded() }
        #expect(feet == stride(from: 30.0, through: 130, by: 5).map { $0 })
    }

    @Test func theChartStopsAtTheGasLimitAndCountsEarlierDives() throws {
        let after = Self.rested.after(minutes: 40, atDepthMeters: 18, mix: .air).afterSurface(minutes: 30)
        let chart = try #require(NoStopChart.make(for: .nitrox(36), after: after, caution: .medium, in: .metric))
        #expect(chart.rows.last?.depthMeters == 28) // 28.9 m at 1.4
        #expect(abs(try #require(chart.gasLimitMeters) - 28.89) < 0.01)
        let row = try #require(chart.rows.first { $0.depthMeters == 20 })
        #expect(try #require(row.minutes) < (try #require(row.restedMinutes)))
        #expect(NoStopChart.make(for: GasMix(oxygen: 0.21, helium: 0.35), caution: .medium, in: .metric) == nil)
    }
}
