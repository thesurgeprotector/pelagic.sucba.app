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
