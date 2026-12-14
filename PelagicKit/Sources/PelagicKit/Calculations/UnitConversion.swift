import Foundation

/// Conversions from stored metric values to display units, and back for
/// parsing user input. Never persist a converted value.
public enum UnitConversion {
    /// 1 international foot = 0.3048 m (exact).
    public static let metersPerFoot = 0.3048
    /// 1 psi = 0.0689475729 bar (6894.75729 Pa).
    public static let barPerPSI = 0.068_947_572_9
    /// 1 cubic foot = 28.316846592 L (exact).
    public static let litersPerCubicFoot = 28.316_846_592
    /// 1 pound = 0.45359237 kg (exact).
    public static let kilogramsPerPound = 0.453_592_37
    /// 1 knot = 1852 m per hour (exact).
    public static let metersPerSecondPerKnot = 1852.0 / 3600.0

    // MARK: Depth / distance

    public static func feet(fromMeters meters: Double) -> Double { meters / metersPerFoot }
    public static func meters(fromFeet feet: Double) -> Double { feet * metersPerFoot }

    // MARK: Pressure

    public static func psi(fromBar bar: Double) -> Double { bar / barPerPSI }
    public static func bar(fromPSI psi: Double) -> Double { psi * barPerPSI }

    // MARK: Temperature

    public static func fahrenheit(fromCelsius celsius: Double) -> Double { celsius * 9 / 5 + 32 }
    public static func celsius(fromFahrenheit fahrenheit: Double) -> Double { (fahrenheit - 32) * 5 / 9 }

    // MARK: Volume (gas volume, not tank water capacity)

    public static func cubicFeet(fromLiters liters: Double) -> Double { liters / litersPerCubicFoot }
    public static func liters(fromCubicFeet cubicFeet: Double) -> Double { cubicFeet * litersPerCubicFoot }

    // MARK: Speed (wind and current; shown in knots, as on dive boats)

    public static func knots(fromMetersPerSecond speed: Double) -> Double { speed / metersPerSecondPerKnot }
    public static func metersPerSecond(fromKnots knots: Double) -> Double { knots * metersPerSecondPerKnot }

    // MARK: Weight

    public static func pounds(fromKilograms kilograms: Double) -> Double { kilograms / kilogramsPerPound }
    public static func kilograms(fromPounds pounds: Double) -> Double { pounds * kilogramsPerPound }
}

/// Compass points for wind, wave and current directions.
public enum Compass {
    /// The nearest of the 8 main points ("N", "NE", … "NW") for degrees true.
    public static func point(_ degrees: Double) -> String {
        let points = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let normalized = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return points[Int((normalized / 45).rounded()) % 8]
    }
}
