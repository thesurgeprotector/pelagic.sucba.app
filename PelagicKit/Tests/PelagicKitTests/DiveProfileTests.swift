import Foundation
import Testing
@testable import PelagicKit

struct DiveProfileTests {
    private func close(_ a: Double?, _ b: Double, tolerance: Double = 1e-6) -> Bool {
        guard let a else { return false }
        return abs(a - b) <= tolerance
    }

    // MARK: Measured

    @Test func measuredProfileStartsAtZeroAndSorts() throws {
        let samples = [
            DiveSample(timeSeconds: 120, depthMeters: 10),
            DiveSample(timeSeconds: 60, depthMeters: 5, temperatureCelsius: 24),
            DiveSample(timeSeconds: 180, depthMeters: -0.2),
        ]
        let profile = try #require(DiveProfile.measured(samples))
        #expect(profile.points.map(\.timeSeconds) == [0, 60, 120])
        // Negative depth (sensor noise at the surface) clamps to 0.
        #expect(profile.points.last?.depthMeters == 0)
        #expect(profile.isEstimated == false)
    }

    @Test func duplicateTimestampsKeepTheLaterSample() throws {
        let samples = [
            DiveSample(timeSeconds: 0, depthMeters: 0),
            DiveSample(timeSeconds: 10, depthMeters: 3),
            DiveSample(timeSeconds: 10, depthMeters: 4),
        ]
        let profile = try #require(DiveProfile.measured(samples))
        #expect(profile.points.count == 2)
        #expect(profile.points[1].depthMeters == 4)
    }

    @Test func fewerThanTwoSamplesIsNoProfile() {
        #expect(DiveProfile.measured([]) == nil)
        #expect(DiveProfile.measured([DiveSample(timeSeconds: 0, depthMeters: 5)]) == nil)
    }

    @Test func ascentRatesArePositiveGoingUp() throws {
        let profile = try #require(DiveProfile.measured([
            DiveSample(timeSeconds: 0, depthMeters: 0),
            DiveSample(timeSeconds: 60, depthMeters: 18),   // 18 m/min down
            DiveSample(timeSeconds: 120, depthMeters: 9),   // 9 m/min up
        ]))
        #expect(profile.points[0].ascentRateMetersPerMinute == 0)
        #expect(close(profile.points[1].ascentRateMetersPerMinute, -18))
        #expect(close(profile.points[2].ascentRateMetersPerMinute, 9))
    }

    @Test func eventsBecomeMarkersAtTheirDepth() throws {
        let profile = try #require(DiveProfile.make(for: SampleDives.computerLogged))
        let gasSwitch = try #require(profile.markers.first { $0.event == .gasSwitch(tankIndex: 1) })
        #expect(gasSwitch.timeSeconds == 36 * 60)
        #expect(close(gasSwitch.depthMeters, 6))
        #expect(profile.markers.contains { $0.event == .bookmark })
    }

    // MARK: Reading

    @Test func summaryValues() throws {
        let profile = try #require(DiveProfile.make(for: SampleDives.computerLogged))
        #expect(profile.durationSeconds == 48 * 60)
        #expect(close(profile.maxDepthMeters, 32))
        #expect(profile.deepestPoint?.timeSeconds == 150)
        #expect(profile.temperatureRange == 21...27)
        #expect(profile.tanksWithPressure == [0, 1])
    }

    @Test func fastAscentIsFoundAndMerged() throws {
        let profile = try #require(DiveProfile.make(for: SampleDives.computerLogged))
        // 12 m → 4 m between 34:00 and 34:36 is about 13 m/min.
        let fast = profile.fastAscents(limitMetersPerMinute: 10)
        #expect(fast.count == 1)
        let stretch = try #require(fast.first)
        #expect(stretch.startSeconds >= 33 * 60 && stretch.endSeconds <= 35 * 60)
        #expect(stretch.peakRateMetersPerMinute > 10 && stretch.peakRateMetersPerMinute < 15)
        // A higher limit finds nothing.
        #expect(profile.fastAscents(limitMetersPerMinute: 18).isEmpty)
        #expect(profile.maxAscentRate() > 10)
    }

    @Test func oneNoisySampleIsNotAFastAscent() throws {
        // A 1 s blip of 1 m reads as 60 m/min sample to sample, but over a
        // 30 s window it is far below the limit.
        var samples = (0...12).map { DiveSample(timeSeconds: Double($0) * 10, depthMeters: 15) }
        samples.insert(DiveSample(timeSeconds: 61, depthMeters: 14), at: 7)
        let profile = try #require(DiveProfile.measured(samples))
        #expect(profile.fastAscents(limitMetersPerMinute: 10).isEmpty)
    }

    @Test func interpolatesBetweenSamples() throws {
        let profile = try #require(DiveProfile.measured([
            DiveSample(timeSeconds: 0, depthMeters: 10, temperatureCelsius: 20, tankPressuresBar: [0: 200]),
            DiveSample(timeSeconds: 100, depthMeters: 20, temperatureCelsius: 18, tankPressuresBar: [0: 180]),
        ]))
        let middle = try #require(profile.point(at: 25))
        #expect(close(middle.depthMeters, 12.5))
        #expect(close(middle.temperatureCelsius, 19.5))
        #expect(close(middle.tankPressuresBar[0], 195))
        // Clamps outside the dive.
        #expect(profile.point(at: -5)?.depthMeters == 10)
        #expect(profile.point(at: 500)?.depthMeters == 20)
    }

    @Test func downsamplingKeepsTheDeepestPointAndEnds() throws {
        let samples = (0...3600).map { t in
            DiveSample(timeSeconds: Double(t), depthMeters: t == 1234 ? 40 : 10 + sin(Double(t) / 50))
        }
        let profile = try #require(DiveProfile.measured(samples))
        let small = profile.downsampled(maxPoints: 300)
        #expect(small.count <= 300)
        #expect(small.first?.timeSeconds == 0)
        #expect(small.last?.timeSeconds == 3600)
        #expect(small.contains { $0.timeSeconds == 1234 && $0.depthMeters == 40 })
        // Already small: unchanged.
        #expect(profile.downsampled(maxPoints: 10_000) == profile.points)
    }

    // MARK: Estimated

    @Test func manualDiveGetsEstimatedShape() throws {
        let dive = DiveLog(startTime: .now, details: DiveDetails(durationSeconds: 45 * 60, maxDepthMeters: 18, safetyStop: SafetyStop(depthMeters: 5, durationSeconds: 180)))
        let profile = try #require(DiveProfile.make(for: dive))
        #expect(profile.isEstimated)
        #expect(profile.points.first?.depthMeters == 0)
        #expect(profile.points.last?.depthMeters == 0)
        #expect(profile.durationSeconds == 45 * 60)
        #expect(close(profile.maxDepthMeters, 18))
        // The safety stop shows as a flat stretch of 3 minutes at 5 m.
        let atStop = profile.points.filter { $0.depthMeters == 5 }
        #expect(atStop.count == 2)
        #expect(close(atStop[1].timeSeconds - atStop[0].timeSeconds, 180))
        // Times only go forward.
        #expect(zip(profile.points, profile.points.dropFirst()).allSatisfy { $0.timeSeconds < $1.timeSeconds })
    }

    @Test func estimateNeedsDepthAndDuration() {
        #expect(DiveProfile.make(for: SampleDives.blank) == nil)
        let depthOnly = DiveLog(startTime: .now, details: DiveDetails(maxDepthMeters: 12))
        #expect(DiveProfile.make(for: depthOnly) == nil)
    }

    @Test func veryShortDiveStillFitsItsDuration() throws {
        // 4 minutes to 20 m with a 3 minute stop: the stop and ascent are squeezed.
        let dive = DiveLog(startTime: .now, details: DiveDetails(durationSeconds: 240, maxDepthMeters: 20, safetyStop: SafetyStop(depthMeters: 5, durationSeconds: 180)))
        let profile = try #require(DiveProfile.make(for: dive))
        #expect(profile.durationSeconds == 240)
        #expect(zip(profile.points, profile.points.dropFirst()).allSatisfy { $0.timeSeconds < $1.timeSeconds })
    }

    @Test func estimateHoldsTheBottomUntilTheLoggedBottomTime() throws {
        let dive = DiveLog(startTime: .now, details: DiveDetails(durationSeconds: 50 * 60, bottomTimeSeconds: 40 * 60, maxDepthMeters: 20, safetyStop: SafetyStop(depthMeters: 5, durationSeconds: 180)))
        let profile = try #require(DiveProfile.make(for: dive))
        let atBottom = profile.points.filter { $0.depthMeters == 20 }
        #expect(close(atBottom.last?.timeSeconds, 40 * 60, tolerance: 1e-6))
        // The rest (10 min) is a slow ascent plus the 3 min stop.
        let atStop = profile.points.filter { $0.depthMeters == 5 }
        #expect(close(atStop[1].timeSeconds - atStop[0].timeSeconds, 180))
        #expect(profile.durationSeconds == 50 * 60)
    }

    @Test func estimateAssumesAStopOnDeeperDives() throws {
        let deep = DiveLog(startTime: .now, details: DiveDetails(durationSeconds: 45 * 60, maxDepthMeters: 12))
        let profile = try #require(DiveProfile.make(for: deep))
        let atStop = profile.points.filter { $0.depthMeters == 5 }
        #expect(atStop.count == 2)
        #expect(close(atStop[1].timeSeconds - atStop[0].timeSeconds, 180))
        // Shallow dive: no stop assumed.
        let shallow = DiveLog(startTime: .now, details: DiveDetails(durationSeconds: 40 * 60, maxDepthMeters: 6))
        #expect(try #require(DiveProfile.make(for: shallow)).points.filter { $0.depthMeters == 5 }.isEmpty)
    }

    @Test func estimatedCurvesStayGentle() throws {
        // No leg of the estimate is faster than 10 m/min up or 6 m/min
        // down (descent averages 4.5 m/min), and the
        // descent and ascent are curves, not single straight segments.
        let dive = DiveLog(startTime: .now, details: DiveDetails(durationSeconds: 45 * 60, maxDepthMeters: 30, safetyStop: SafetyStop(depthMeters: 5, durationSeconds: 180)))
        let profile = try #require(DiveProfile.make(for: dive))
        #expect(profile.points.map(\.ascentRateMetersPerMinute).max()! <= 10)
        #expect(profile.points.map(\.ascentRateMetersPerMinute).min()! >= -6)
        let descending = profile.points.filter { $0.depthMeters > 0 && $0.depthMeters < 30 && $0.ascentRateMetersPerMinute < 0 }
        #expect(descending.count >= 5)
    }

    @Test func easingKeepsEndsAndIsMonotonic() {
        #expect(DiveProfile.ease(0) == 0)
        #expect(DiveProfile.ease(1) == 1)
        let values = stride(from: 0.0, through: 1.0, by: 0.05).map(DiveProfile.ease)
        #expect(zip(values, values.dropFirst()).allSatisfy { $0 < $1 })
    }

    @Test func samplesWinOverEstimate() throws {
        let profile = try #require(DiveProfile.make(for: SampleDives.morningReef))
        #expect(profile.isEstimated == false)
    }

    // MARK: Overlays and RMV

    @Test func rmvFromPressureDropAndTankSize() throws {
        // 12 L tank, 10 m in salt water (about 2 atm), 2 bar a minute.
        var samples: [DiveSample] = []
        for minute in 0...6 {
            samples.append(DiveSample(timeSeconds: Double(minute * 60), depthMeters: 10, tankPressuresBar: [0: 200 - Double(minute) * 2]))
        }
        var tank = TankSpec()
        tank.waterCapacityLiters = 12
        let profile = try #require(DiveProfile.measured(samples, tanks: [TankUse(tank: tank)], water: .salt))
        let atmospheres = GasConsumption.ambientPressureBar(atDepthMeters: 10, water: .salt) / GasConsumption.surfacePressureBar
        #expect(profile.points[0].rmvLitersPerMinute == nil) // no window yet
        #expect(close(profile.points[6].rmvLitersPerMinute, 2 * 12 / atmospheres, tolerance: 1e-9))
        #expect(profile.has(.rmv))
    }

    @Test func noRMVWithoutTankSize() throws {
        let samples = (0...4).map { DiveSample(timeSeconds: Double($0 * 60), depthMeters: 10, tankPressuresBar: [0: 200 - Double($0) * 2]) }
        let profile = try #require(DiveProfile.measured(samples, tanks: [TankUse()]))
        #expect(!profile.has(.rmv))
        #expect(profile.has(.pressure))
    }

    @Test func breathingTankFollowsGasSwitches() throws {
        let samples = [
            DiveSample(timeSeconds: 0, depthMeters: 0, tankPressuresBar: [0: 200, 1: 200]),
            DiveSample(timeSeconds: 600, depthMeters: 30, tankPressuresBar: [0: 120, 1: 200]),
            DiveSample(timeSeconds: 900, depthMeters: 21, tankPressuresBar: [0: 110, 1: 200], events: [.gasSwitch(tankIndex: 1)]),
            DiveSample(timeSeconds: 1200, depthMeters: 6, tankPressuresBar: [0: 110, 1: 150]),
        ]
        let profile = try #require(DiveProfile.measured(samples))
        #expect(profile.breathingTank(at: 0) == 0)
        #expect(profile.breathingTank(at: 899) == 0)
        #expect(profile.breathingTank(at: 900) == 1)
        #expect(profile.breathingTank(at: 1200) == 1)
    }

    @Test func overlayValuesAndPresence() throws {
        let samples = [
            DiveSample(timeSeconds: 0, depthMeters: 0, heartRateBPM: 80, ppo2Bar: 0.21, ndlSeconds: 5940),
            DiveSample(timeSeconds: 60, depthMeters: 20, heartRateBPM: 100, ppo2Bar: 0.63, ndlSeconds: 1200),
        ]
        let profile = try #require(DiveProfile.measured(samples))
        #expect(profile.has(.heartRate))
        #expect(profile.has(.ppo2))
        #expect(profile.has(.ndl))
        #expect(!profile.has(.deco))
        #expect(!profile.has(.temperature))
        #expect(!profile.has(.pressure))
        // Interpolated halfway.
        let middle = try #require(profile.point(at: 30))
        #expect(close(middle.value(of: .heartRate), 90))
        #expect(close(middle.value(of: .ppo2), 0.42))
        #expect(close(middle.value(of: .ndl), 3570))
    }

    @Test func decoOverlayNeedsAStop() throws {
        let samples = [
            DiveSample(timeSeconds: 0, depthMeters: 40, decoStopDepthMeters: 0),
            DiveSample(timeSeconds: 60, depthMeters: 40, decoStopDepthMeters: 6, decoStopSeconds: 60),
        ]
        let profile = try #require(DiveProfile.measured(samples))
        #expect(profile.has(.deco))
        #expect(profile.points[1].value(of: .deco) == 6)
    }
}
