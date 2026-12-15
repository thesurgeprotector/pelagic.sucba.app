import Foundation
import Testing
@testable import PelagicKit

/// Trends: is the diver getting better? (docs/feature-plan.md, "Trends").
/// Other platforms follow these tests.
struct DiveTrendsTests {
    static func dive(day: Int, sacStart: Double? = nil, weight: Double? = nil, samples: [DiveSample] = [], stop: Bool = false) -> DiveLog {
        let date = Date(timeIntervalSince1970: 1_767_225_600 + Double(day) * 86_400)
        var dive = DiveLog(startTime: date, timeZoneIdentifier: "UTC",
                           details: DiveDetails(durationSeconds: 50 * 60, maxDepthMeters: 20, averageDepthMeters: 10))
        if let sacStart {
            dive.gas = DiveGas(tanks: [TankUse(tank: TankSpec(waterCapacityLiters: 11.1), startPressureBar: sacStart, endPressureBar: 50)])
        }
        dive.gear.weightKilograms = weight
        dive.samples = samples
        if stop { dive.details.safetyStop = SafetyStop(depthMeters: 5, durationSeconds: 180) }
        return dive
    }

    /// 20 minutes at `depth`, a sample every 10 s, swinging ± `swing` m
    /// with a 60 s period.
    static func wobbly(depth: Double = 15, swing: Double) -> [DiveSample] {
        (0...120).map { i in
            let t = Double(i) * 10
            return DiveSample(timeSeconds: t, depthMeters: depth + swing * sin(t / 60 * 2 * .pi))
        }
    }

    @Test func airConsumptionDroppingIsAnImprovement() throws {
        // More gas used early (200 bar start) than later (150 bar start).
        let dives = [200, 195, 190, 170, 160, 150].enumerated().map { Self.dive(day: $0.offset, sacStart: Double($0.element)) }
        let trend = try #require(DiveTrends.trend(.sac, dives: dives.shuffled()))
        #expect(trend.points.count == 6)
        #expect(trend.points.map(\.date) == dives.map(\.startTime))
        #expect(trend.recent < trend.early)
        #expect(trend.change < 0)
        #expect(trend.isImprovement)
        let rmv = try #require(DiveTrends.trend(.rmv, dives: dives))
        #expect(rmv.isImprovement)
    }

    @Test func tooFewDivesGivesNoTrend() {
        let dives = (0..<3).map { Self.dive(day: $0, sacStart: 200) }
        #expect(DiveTrends.trend(.sac, dives: dives) == nil)
        #expect(DiveTrends.trends(for: []).isEmpty)
    }

    @Test func smallChangeIsNotAnImprovement() throws {
        let dives = (0..<6).map { Self.dive(day: $0, weight: $0 < 3 ? 8 : 7.9) }
        let trend = try #require(DiveTrends.trend(.weight, dives: dives))
        #expect(trend.change < 0)
        #expect(!trend.isImprovement)
    }

    @Test func steadyDepthHasLessWobble() throws {
        let steady = try #require(DiveTrends.depthWobble(Self.wobbly(swing: 0.2)))
        let yoyo = try #require(DiveTrends.depthWobble(Self.wobbly(swing: 2)))
        #expect(steady < yoyo)
        #expect(steady < 0.3)
        // A flat line wobbles not at all.
        #expect(DiveTrends.depthWobble(Self.wobbly(swing: 0)) == 0)
    }

    @Test func slowLevelChangeBarelyCountsAsWobble() throws {
        // Moving from 20 m to 10 m over 20 minutes is a plan, not yo-yoing.
        let ramp = (0...120).map { DiveSample(timeSeconds: Double($0) * 10, depthMeters: 20 - Double($0) / 12) }
        let wobble = try #require(DiveTrends.depthWobble(ramp))
        #expect(wobble < 0.3)
    }

    @Test func wobbleNeedsFiveMinutesAtDepth() {
        let short = (0...20).map { DiveSample(timeSeconds: Double($0) * 10, depthMeters: 12) }
        #expect(DiveTrends.depthWobble(short) == nil)
        #expect(DiveTrends.depthWobble([]) == nil)
    }

    @Test func buoyancyTrendImprovesAsSwingShrinks() throws {
        let dives = [2.0, 1.8, 1.5, 1.0, 0.6, 0.4].enumerated().map { Self.dive(day: $0.offset, samples: Self.wobbly(swing: $0.element)) }
        let trend = try #require(DiveTrends.trend(.buoyancy, dives: dives))
        #expect(trend.isImprovement)
    }

    @Test func safetyStopShareRises() throws {
        let made = [false, false, true, true, true, true]
        let dives = made.enumerated().map { Self.dive(day: $0.offset, stop: $0.element) }
        let trend = try #require(DiveTrends.trend(.safetyStops, dives: dives))
        #expect(trend.early == 0)
        #expect(trend.recent == 1)
        #expect(trend.isImprovement)
        #expect(trend.points.last?.value == 4.0 / 6.0)
    }

    @Test func safetyStopSeenInTheProfile() {
        var samples = (0...20).map { DiveSample(timeSeconds: Double($0) * 60, depthMeters: 18) }
        samples += (0...4).map { DiveSample(timeSeconds: 1260 + Double($0) * 60, depthMeters: 5) }
        samples.append(DiveSample(timeSeconds: 1560, depthMeters: 0))
        #expect(DiveTrends.hasSafetyStop(Self.dive(day: 0, samples: samples)))
        let direct = (0...20).map { DiveSample(timeSeconds: Double($0) * 60, depthMeters: 18) } + [DiveSample(timeSeconds: 1300, depthMeters: 0)]
        #expect(!DiveTrends.hasSafetyStop(Self.dive(day: 0, samples: direct)))
    }

    @Test func rollingAverageSmooths() {
        let points = [1.0, 3, 5, 7].enumerated().map { StatPoint(date: Date(timeIntervalSince1970: Double($0.offset)), value: $0.element, diveID: nil) }
        #expect(DiveTrends.rolling(points, window: 2).map(\.value) == [1, 2, 4, 6])
    }

    @Test func diveWithoutDataIsSkipped() {
        let dives = (0..<6).map { Self.dive(day: $0) }
        #expect(DiveTrends.trend(.sac, dives: dives) == nil)
        #expect(DiveTrends.trend(.buoyancy, dives: dives) == nil)
        #expect(DiveTrends.trend(.ascentRate, dives: dives) == nil)
        // Safety stops always have a value per dive.
        #expect(DiveTrends.trend(.safetyStops, dives: dives)?.isImprovement == false)
    }
}
