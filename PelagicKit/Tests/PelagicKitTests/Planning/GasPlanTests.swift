import Foundation
import Testing
@testable import PelagicKit

/// The gas plan. Expected values are worked out by hand from the rules in
/// `GasPlan`, in salt water (1 bar per 9.95 m).
struct GasPlanTests {
    func input(depth: Double = 18, average: Double? = nil, minutes: Double = 45, start: Double = 200, tank: Double = 12, rmv: Double = 15) -> GasPlan.Input {
        GasPlan.Input(maxDepthMeters: depth, averageDepthMeters: average, durationSeconds: minutes * 60, startPressureBar: start, waterCapacityLiters: tank, rmvLitersPerMinute: rmv)
    }

    @Test func countsGasAtTheMaximumDepthWithoutAnAverage() throws {
        // 18 m = 2.786 atm. 15 L/min × 2.786 × 45 min ÷ 12 L = 156.7 bar.
        let plan = try #require(GasPlan.make(input()))
        #expect(abs(plan.usedBar - 156.7) < 0.1)
        #expect(abs(plan.endPressureBar - 43.3) < 0.1)
        #expect(!plan.isEnough)
    }

    @Test func anAverageDepthUsesLess() throws {
        // 10 m = 1.992 atm: 112.1 bar.
        let plan = try #require(GasPlan.make(input(average: 10)))
        #expect(abs(plan.usedBar - 112.1) < 0.1)
        #expect(plan.isEnough)
        // The reserve still counts from the maximum depth.
        #expect(plan.reserveBar == GasPlan.make(input())?.reserveBar)
        // Deeper than the maximum is a slip.
        #expect(GasPlan.make(input(average: 40)) == GasPlan.make(input()))
    }

    @Test func theReserveBringsTwoDiversUp() throws {
        // 30 m, 15 L/min, 11.1 L: 1 min × 3.977 + 3.333 min × 2.488 + 3 min × 1.496 = 16.76 atm·min.
        // × 15 L/min × 2 (stress) × 2 (divers) = 1005 L = 90.6 bar.
        let plan = try #require(GasPlan.make(input(depth: 30, minutes: 20, tank: 11.1)))
        #expect(abs(plan.reserveBar - 90.6) < 0.2)
        let turn = try #require(plan.turnPressureBar)
        #expect(abs(turn - (200 - (200 - plan.reserveBar) / 2)) < 1e-9)
    }

    @Test func theReserveIsNeverUnder50Bar() throws {
        #expect(try #require(GasPlan.make(input(depth: 8, tank: 15))).reserveBar == 50)
    }

    @Test func theLongestDiveEndsOnTheReserve() throws {
        let first = try #require(GasPlan.make(input()))
        let longest = try #require(GasPlan.make(input(minutes: first.longestDurationSeconds / 60)))
        #expect(abs(longest.endPressureBar - longest.reserveBar) < 1e-6)
    }

    @Test func aTankBelowTheReserveHasNoTurnAndNoTime() throws {
        let plan = try #require(GasPlan.make(input(depth: 30, start: 60, tank: 11.1)))
        #expect(plan.turnPressureBar == nil)
        #expect(plan.longestDurationSeconds == 0)
        #expect(!plan.isEnough)
    }

    @Test func nothingWithoutEveryNumber() {
        #expect(GasPlan.make(input(depth: 0)) == nil)
        #expect(GasPlan.make(input(minutes: 0)) == nil)
        #expect(GasPlan.make(input(start: 0)) == nil)
        #expect(GasPlan.make(input(tank: 0)) == nil)
        #expect(GasPlan.make(input(rmv: 0)) == nil)
    }

    /// A dive that breathed at `rmv` L/min.
    func dive(rmv: Double, day: Int) -> DiveLog {
        var dive = DiveLog(startTime: Date(timeIntervalSince1970: Double(day) * 86_400))
        dive.details.durationSeconds = 3_000
        dive.details.averageDepthMeters = 0
        dive.gas.tanks = [TankUse(tank: TankSpec(waterCapacityLiters: 10), startPressureBar: 200, endPressureBar: 200 - rmv * 50 / 10)]
        return dive
    }

    @Test func theUsualRateIsTheMiddleOfTheLastTen() throws {
        #expect(GasPlan.usualRMV(in: [dive(rmv: 14, day: 1), dive(rmv: 16, day: 2)]) == nil)
        let odd = try #require(GasPlan.usualRMV(in: [dive(rmv: 14, day: 1), dive(rmv: 30, day: 2), dive(rmv: 16, day: 3)]))
        #expect(abs(odd - 16) < 1e-9)
        // Two old gas-hungry dives fall outside the last ten.
        let many = [dive(rmv: 30, day: 1), dive(rmv: 30, day: 2)] + (3...12).map { dive(rmv: $0 < 8 ? 14 : 16, day: $0) }
        #expect(abs(try #require(GasPlan.usualRMV(in: many)) - 15) < 1e-9)
    }

    @Test func aBreathingRateTypedInCubicFeetIsStoredInLiters() {
        #expect(abs(UnitPreferences.imperial.storedVolume(0.5) - 14.158) < 0.001)
        #expect(UnitPreferences.metric.storedVolume(15) == 15)
        #expect(abs(UnitPreferences.imperial.displayVolume(UnitPreferences.imperial.storedVolume(0.62)) - 0.62) < 1e-12)
    }

    @Test func oxygenLimits() throws {
        #expect(abs(try #require(GasPlan.maxOperatingDepthMeters(for: .nitrox(32))) - 33.75) < 1e-9)
        #expect(!GasPlan.isTooDeep(33.75, for: .nitrox(32)))
        #expect(GasPlan.isTooDeep(34, for: .nitrox(32)))
        #expect(!GasPlan.isTooDeep(40, for: .air))
    }
}
