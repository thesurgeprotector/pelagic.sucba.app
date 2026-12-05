import Foundation

/// How the user wants values *displayed*. Storage is always metric
/// (meters, bar, °C, liters, seconds, UTC); see CLAUDE.md. Each kind of
/// measure is chosen on its own, since many divers mix them (feet and °C,
/// meters and psi).
public struct UnitPreferences: Codable, Sendable, Equatable {
    public enum DistanceSystem: String, Codable, Sendable, CaseIterable {
        case metric
        case imperial
    }

    public enum PressureUnit: String, Codable, Sendable, CaseIterable {
        case bar
        case psi
    }

    public enum TemperatureUnit: String, Codable, Sendable, CaseIterable {
        case celsius
        case fahrenheit
    }

    public enum WeightUnit: String, Codable, Sendable, CaseIterable {
        case kilograms
        case pounds
    }

    public enum VolumeUnit: String, Codable, Sendable, CaseIterable {
        case liters
        case cubicFeet
    }

    /// Depth, visibility and distance: meters or feet.
    public var depth: DistanceSystem
    /// Tank pressure.
    public var pressure: PressureUnit
    public var temperature: TemperatureUnit
    /// Lead and body weight.
    public var weight: WeightUnit
    /// Gas volume (tank size, RMV).
    public var volume: VolumeUnit

    public init(
        depth: DistanceSystem = .metric,
        pressure: PressureUnit = .bar,
        temperature: TemperatureUnit = .celsius,
        weight: WeightUnit = .kilograms,
        volume: VolumeUnit = .liters
    ) {
        self.depth = depth
        self.pressure = pressure
        self.temperature = temperature
        self.weight = weight
        self.volume = volume
    }

    /// Every measure but pressure in one system.
    public init(system: DistanceSystem, pressure: PressureUnit) {
        let metric = system == .metric
        self.init(
            depth: system,
            pressure: pressure,
            temperature: metric ? .celsius : .fahrenheit,
            weight: metric ? .kilograms : .pounds,
            volume: metric ? .liters : .cubicFeet
        )
    }

    public static let metric = UnitPreferences(system: .metric, pressure: .bar)
    public static let imperial = UnitPreferences(system: .imperial, pressure: .psi)
}
