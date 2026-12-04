import Foundation
import Testing
@testable import PelagicKit

struct UnitConversionTests {
    private func close(_ a: Double, _ b: Double, tolerance: Double = 1e-9) -> Bool {
        abs(a - b) <= tolerance
    }

    @Test func depthRoundTrips() {
        #expect(close(UnitConversion.feet(fromMeters: 0.3048), 1))
        #expect(close(UnitConversion.feet(fromMeters: 30), 98.425_196_850_393_7))
        #expect(close(UnitConversion.meters(fromFeet: UnitConversion.feet(fromMeters: 18.5)), 18.5))
    }

    @Test func pressureRoundTrips() {
        #expect(close(UnitConversion.psi(fromBar: 200), 2900.754, tolerance: 0.001))
        #expect(close(UnitConversion.bar(fromPSI: 3000), 206.843, tolerance: 0.001))
        #expect(close(UnitConversion.bar(fromPSI: UnitConversion.psi(fromBar: 232)), 232))
    }

    @Test(arguments: [(0.0, 32.0), (100.0, 212.0), (-40.0, -40.0), (26.0, 78.8)])
    func temperature(celsius: Double, fahrenheit: Double) {
        #expect(close(UnitConversion.fahrenheit(fromCelsius: celsius), fahrenheit))
        #expect(close(UnitConversion.celsius(fromFahrenheit: fahrenheit), celsius))
    }

    @Test func volumeAndWeight() {
        #expect(close(UnitConversion.liters(fromCubicFeet: 1), 28.316_846_592))
        #expect(close(UnitConversion.cubicFeet(fromLiters: UnitConversion.liters(fromCubicFeet: 80)), 80))
        #expect(close(UnitConversion.kilograms(fromPounds: 1), 0.453_592_37))
        #expect(close(UnitConversion.pounds(fromKilograms: UnitConversion.kilograms(fromPounds: 12)), 12))
    }
}

struct DisplayUnitsTests {
    private func close(_ a: Double, _ b: Double, tolerance: Double = 1e-9) -> Bool { abs(a - b) <= tolerance }

    @Test func metricPassesThrough() {
        let units = UnitPreferences.metric
        #expect(units.displayLength(18) == 18)
        #expect(units.storedPressure(200) == 200)
        #expect(units.displayTemperature(26) == 26)
        #expect(units.displayWeight(4) == 4)
        #expect(units.lengthSymbol == "m")
        #expect(units.pressureSymbol == "bar")
    }

    @Test func imperialRoundTrips() {
        let units = UnitPreferences.imperial
        #expect(close(units.displayLength(30.48), 100))
        #expect(close(units.storedLength(units.displayLength(18.3)), 18.3))
        #expect(close(units.storedPressure(units.displayPressure(207)), 207))
        #expect(close(units.displayTemperature(26), 78.8))
        #expect(close(units.storedWeight(units.displayWeight(4)), 4))
        #expect(units.lengthSymbol == "ft")
        #expect(units.pressureSymbol == "psi")
    }

    @Test func mixedPressureUnit() {
        let units = UnitPreferences(system: .metric, pressure: .psi)
        #expect(units.lengthSymbol == "m")
        #expect(units.pressureSymbol == "psi")
    }

    @Test func defaultFollowsRegion() {
        #expect(UnitPreferences.defaultFor(locale: Locale(identifier: "en_US")) == .imperial)
        #expect(UnitPreferences.defaultFor(locale: Locale(identifier: "en_AU")) == .metric)
        #expect(UnitPreferences.defaultFor(locale: Locale(identifier: "fr_FR")) == .metric)
    }

    @Test func nominalGasVolume() {
        // 11.1 L × 207 bar / 1.01325 ≈ 2267.65 L ≈ 80.1 cu ft
        let tank = TankSpec(waterCapacityLiters: 11.1, workingPressureBar: 207)
        #expect(close(tank.nominalGasVolumeLiters ?? 0, 2267.653_59, tolerance: 0.001))
        #expect(TankSpec(waterCapacityLiters: 12).nominalGasVolumeLiters == nil)
    }
}
