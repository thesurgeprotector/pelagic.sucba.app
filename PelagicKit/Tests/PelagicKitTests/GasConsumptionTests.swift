import Foundation
import Testing
@testable import PelagicKit

struct GasConsumptionTests {
    private func close(_ a: Double?, _ b: Double, tolerance: Double = 1e-6) -> Bool {
        guard let a else { return false }
        return abs(a - b) <= tolerance
    }

    @Test func ambientPressure() {
        #expect(close(GasConsumption.ambientPressureBar(atDepthMeters: 0), 1.013_25))
        // 1.01325 + 1025 × 9.80665 × 10 / 100000
        #expect(close(GasConsumption.ambientPressureBar(atDepthMeters: 10, water: .salt), 2.018_431_625))
        #expect(close(GasConsumption.ambientPressureBar(atDepthMeters: 10, water: .fresh), 1.993_915))
        // Negative depth (sensor noise) clamps to the surface.
        #expect(close(GasConsumption.ambientPressureBar(atDepthMeters: -1), 1.013_25))
    }

    @Test func sacAndRMVForSampleDive() throws {
        // 200 → 60 bar over 52 min at 14.8 m average, salt, 11.1 L tank.
        let result = try #require(GasConsumption.forDive(SampleDives.morningReef))
        #expect(close(result.sacBarPerMinute, 1.090_791_4, tolerance: 1e-6))
        #expect(close(result.rmvLitersPerMinute, 12.107_785, tolerance: 1e-5))
    }

    @Test func freshWaterSAC() {
        // 100 bar over 50 min at 10 m fresh: 2 / (1.993915 / 1.01325)
        #expect(close(GasConsumption.sac(startPressureBar: 200, endPressureBar: 100, durationSeconds: 3000, averageDepthMeters: 10, water: .fresh), 1.016_342_2, tolerance: 1e-6))
    }

    @Test func doublesCountBothCylinders() {
        let twin = TankSpec(waterCapacityLiters: 12, isDoubles: true)
        #expect(twin.totalWaterCapacityLiters == 24)
    }

    @Test func missingOrImpossibleInputsGiveNil() {
        #expect(GasConsumption.sac(startPressureBar: 50, endPressureBar: 60, durationSeconds: 600, averageDepthMeters: 10) == nil)
        #expect(GasConsumption.sac(startPressureBar: 200, endPressureBar: 60, durationSeconds: 0, averageDepthMeters: 10) == nil)
        #expect(GasConsumption.rmv(sacBarPerMinute: 1, waterCapacityLiters: 0) == nil)
        #expect(GasConsumption.forDive(SampleDives.blank) == nil)

        var noTankSize = SampleDives.morningReef
        noTankSize.gas.tanks[0].tank.waterCapacityLiters = nil
        let result = GasConsumption.forDive(noTankSize)
        #expect(result != nil)
        #expect(result?.rmvLitersPerMinute == nil)
    }
}
