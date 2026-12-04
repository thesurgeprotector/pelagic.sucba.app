import Foundation

/// Converts stored metric values to the user's display units and back, so
/// form fields can show and accept the user's units while storage stays
/// metric. Symbols are unit abbreviations, not localized copy.
public extension UnitPreferences {
    // MARK: Depth and distance (visibility)

    var lengthSymbol: String { system == .metric ? "m" : "ft" }
    func displayLength(_ meters: Double) -> Double {
        system == .metric ? meters : UnitConversion.feet(fromMeters: meters)
    }
    func storedLength(_ display: Double) -> Double {
        system == .metric ? display : UnitConversion.meters(fromFeet: display)
    }

    // MARK: Pressure

    var pressureSymbol: String { pressure == .bar ? "bar" : "psi" }
    func displayPressure(_ bar: Double) -> Double {
        pressure == .bar ? bar : UnitConversion.psi(fromBar: bar)
    }
    func storedPressure(_ display: Double) -> Double {
        pressure == .bar ? display : UnitConversion.bar(fromPSI: display)
    }

    // MARK: Temperature

    var temperatureSymbol: String { system == .metric ? "°C" : "°F" }
    func displayTemperature(_ celsius: Double) -> Double {
        system == .metric ? celsius : UnitConversion.fahrenheit(fromCelsius: celsius)
    }
    func storedTemperature(_ display: Double) -> Double {
        system == .metric ? display : UnitConversion.celsius(fromFahrenheit: display)
    }

    // MARK: Weight

    var weightSymbol: String { system == .metric ? "kg" : "lb" }
    func displayWeight(_ kilograms: Double) -> Double {
        system == .metric ? kilograms : UnitConversion.pounds(fromKilograms: kilograms)
    }
    func storedWeight(_ display: Double) -> Double {
        system == .metric ? display : UnitConversion.kilograms(fromPounds: display)
    }

    // MARK: Gas volume (RMV)

    var volumeSymbol: String { system == .metric ? "L" : "cu ft" }
    func displayVolume(_ liters: Double) -> Double {
        system == .metric ? liters : UnitConversion.cubicFeet(fromLiters: liters)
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
