import Foundation

/// Converts stored metric values to the user's display units and back, so
/// form fields can show and accept the user's units while storage stays
/// metric. Symbols are unit abbreviations, not localized copy.
public extension UnitPreferences {
    // MARK: Depth and distance (visibility)

    var lengthSymbol: String { depth == .metric ? "m" : "ft" }
    func displayLength(_ meters: Double) -> Double {
        depth == .metric ? meters : UnitConversion.feet(fromMeters: meters)
    }
    func storedLength(_ display: Double) -> Double {
        depth == .metric ? display : UnitConversion.meters(fromFeet: display)
    }

    // MARK: Pressure

    var pressureSymbol: String { pressure == .bar ? "bar" : "psi" }
    /// A tank's rated (working) pressure for display: psi rounded to the
    /// nearest 100 (3000, 3300, 3400), bar to the nearest whole bar
    /// (Serge, 2026-12-10). The stored bar value is never rounded.
    func displayRatedPressure(_ bar: Double) -> Double {
        let value = displayPressure(bar)
        return pressure == .psi ? (value / 100).rounded() * 100 : value.rounded()
    }

    func displayPressure(_ bar: Double) -> Double {
        pressure == .bar ? bar : UnitConversion.psi(fromBar: bar)
    }
    func storedPressure(_ display: Double) -> Double {
        pressure == .bar ? display : UnitConversion.bar(fromPSI: display)
    }

    // MARK: Temperature

    var temperatureSymbol: String { temperature == .celsius ? "°C" : "°F" }
    func displayTemperature(_ celsius: Double) -> Double {
        temperature == .celsius ? celsius : UnitConversion.fahrenheit(fromCelsius: celsius)
    }
    func storedTemperature(_ display: Double) -> Double {
        temperature == .celsius ? display : UnitConversion.celsius(fromFahrenheit: display)
    }

    // MARK: Weight

    var weightSymbol: String { weight == .kilograms ? "kg" : "lb" }
    func displayWeight(_ kilograms: Double) -> Double {
        weight == .kilograms ? kilograms : UnitConversion.pounds(fromKilograms: kilograms)
    }
    func storedWeight(_ display: Double) -> Double {
        weight == .kilograms ? display : UnitConversion.kilograms(fromPounds: display)
    }

    // MARK: Gas volume (RMV)

    var volumeSymbol: String { volume == .liters ? "L" : "cu ft" }
    func displayVolume(_ liters: Double) -> Double {
        volume == .liters ? liters : UnitConversion.cubicFeet(fromLiters: liters)
    }
    func storedVolume(_ display: Double) -> Double {
        volume == .liters ? display : UnitConversion.liters(fromCubicFeet: display)
    }

    /// Starting units from the device region: imperial for regions that
    /// use US customary units, metric everywhere else.
    static func defaultFor(locale: Locale) -> UnitPreferences {
        locale.measurementSystem == .us ? .imperial : .metric
    }
}

public extension TankSpec {
    /// Free gas the tank holds when full, in surface liters (ideal gas).
    /// This is what imperial divers call the tank's size in cubic feet.
    var nominalGasVolumeLiters: Double? {
        guard let water = totalWaterCapacityLiters, let pressure = workingPressureBar else { return nil }
        return water * pressure / GasConsumption.surfacePressureBar
    }
}

/// The kinds of measurement a form field can hold.
public enum MeasureKind: Sendable, CaseIterable {
    case length, pressure, temperature, weight
}

public extension UnitPreferences {
    func symbol(for kind: MeasureKind) -> String {
        switch kind {
        case .length: lengthSymbol
        case .pressure: pressureSymbol
        case .temperature: temperatureSymbol
        case .weight: weightSymbol
        }
    }

    func display(_ stored: Double, as kind: MeasureKind) -> Double {
        switch kind {
        case .length: displayLength(stored)
        case .pressure: displayPressure(stored)
        case .temperature: displayTemperature(stored)
        case .weight: displayWeight(stored)
        }
    }

    func stored(_ display: Double, as kind: MeasureKind) -> Double {
        switch kind {
        case .length: storedLength(display)
        case .pressure: storedPressure(display)
        case .temperature: storedTemperature(display)
        case .weight: storedWeight(display)
        }
    }
}
