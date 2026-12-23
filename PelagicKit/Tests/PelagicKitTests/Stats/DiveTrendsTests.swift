import Foundation
import Testing
@testable import PelagicKit

/// Trends: is the diver getting better? (docs/feature-plan.md, "Trends").
/// Other platforms follow these tests.
struct DiveTrendsTests {
    static func dive(day: Int, sacStart: Double? = nil, weight: Double? = nil, samples: [DiveSample] = [], stop: Bool = false, depth: Double = 20) -> DiveLog {
        let date = Date(timeIntervalSince1970: 1_767_225_600 + Double(day) * 86_400)
        var dive = DiveLog(startTime: date, timeZoneIdentifier: "UTC",
                           details: DiveDetails(durationSeconds: 50 * 60, maxDepthMeters: depth, averageDepthMeters: min(10, depth / 2)))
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
        // 150 bar used early, 147 later: 2 % less, inside the steady band.
        let dives = (0..<6).map { Self.dive(day: $0, sacStart: $0 < 3 ? 200 : 197) }
        let trend = try #require(DiveTrends.trend(.sac, dives: dives))
        #expect(trend.change < 0)
        #expect(!trend.isImprovement)
    }

    @Test func weightIsNotATrend() {
        // Lead follows the suit and gear, not skill (Serge, 2026-12-18).
        let dives = (0..<6).map { Self.dive(day: $0, weight: Double(10 - $0)) }
        #expect(!DiveTrends.trends(for: dives).map(\.metric.rawValue).contains("weight"))
    }

    @Test func shallowDivesDontCountForSafetyStops() throws {
        // Four shallow dives without stops, then four deeper ones with stops.
        let shallow = (0..<4).map { Self.dive(day: $0, depth: 8) }
        let deep = (4..<8).map { Self.dive(day: $0, stop: true, depth: 18) }
        let trend = try #require(DiveTrends.trend(.safetyStops, dives: shallow + deep))
        #expect(trend.points.count == 4)
        #expect(trend.early == 1 && trend.recent == 1)
        #expect(!DiveTrends.needsSafetyStop(shallow[0]))
        #expect(DiveTrends.needsSafetyStop(deep[0]))
        // Too few deep dives: no trend at all.
        #expect(DiveTrends.trend(.safetyStops, dives: shallow) == nil)
    }

    @Test func smoothedLineFollowsTheTrendNotEveryDive() {
        // A zig-zag around a falling line: the smooth line falls steadily.
        let points = (0..<20).map { i in
            StatPoint(date: Date(timeIntervalSince1970: Double(i) * 86_400), value: 20 - Double(i) * 0.5 + (i.isMultiple(of: 2) ? 2 : -2), diveID: nil)
        }
        let smooth = DiveTrends.smoothed(points, count: 30)
        #expect(smooth.count == 30)
        #expect(smooth.first?.date == points.first?.date)
        #expect(smooth.last?.date == points.last?.date)
        // Never zig-zags: each step goes down.
        #expect(zip(smooth, smooth.dropFirst()).allSatisfy { a, b in b.value < a.value })
        #expect(DiveTrends.smoothed(Array(points.prefix(1))).count == 1)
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
        #expect(trend.early < 0.3)
        #expect(trend.recent > 0.7)
        #expect(trend.isImprovement)
        #expect(trend.points.map(\.value) == [0, 0, 1, 1, 1, 1])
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

    @Test func dailyAveragesGiveOnePointPerDiveDay() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let day = 1_767_225_600.0 // 2026-01-01 00:00 UTC
        let points = [(day + 9 * 3600, 20.0), (day + 13 * 3600, 30.0), (day + 86_400 + 10 * 3600, 25.0)]
            .map { StatPoint(date: Date(timeIntervalSince1970: $0.0), value: $0.1, diveID: UUID()) }
        let daily = DiveTrends.dailyAverages(points, calendar: utc)
        #expect(daily.map(\.value) == [25, 25])
        #expect(daily[0].date == Date(timeIntervalSince1970: day + 11 * 3600))
        #expect(daily[0].diveID == nil)
        #expect(daily[1].diveID == points[2].diveID)
    }

    @Test func trendLineSitsBetweenDailyPointsAndTheBroadCurve() {
        // A rising trend with day-to-day noise: 20 dive days, a week apart.
        let points = (0..<20).map { i in
            StatPoint(date: Date(timeIntervalSince1970: 1_767_225_600 + Double(i) * 7 * 86_400 + 36_000),
                      value: Double(i) + (i.isMultiple(of: 2) ? 3 : -3), diveID: nil)
        }
        func wiggle(_ line: [StatPoint]) -> Double {
            zip(line.dropFirst(), line).map { abs($0.value - $1.value) }.reduce(0, +)
        }
        func reach(_ line: [StatPoint]) -> Double { (line.last?.value ?? 0) - (line.first?.value ?? 0) }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let daily = DiveTrends.dailyAverages(points, calendar: utc)
        let middle = DiveTrends.trendLine(points, calendar: utc)
        let broad = DiveTrends.smoothed(points)
        // Calmer than the raw daily points…
        #expect(wiggle(middle) < wiggle(daily) / 2)
        // …but it follows the rise further than the broad curve does.
        #expect(reach(middle) > reach(broad))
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
