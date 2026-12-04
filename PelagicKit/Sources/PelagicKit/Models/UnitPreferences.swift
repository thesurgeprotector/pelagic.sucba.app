import Foundation

/// How the user wants values *displayed*. Storage is always metric
/// (meters, bar, °C, liters, seconds, UTC); see CLAUDE.md.
public struct UnitPreferences: Codable, Sendable, Equatable {
    public enum DistanceSystem: String, Codable, Sendable, CaseIterable {
        case metric
        case imperial
    }

    public enum PressureUnit: String, Codable, Sendable, CaseIterable {
        case bar
        case psi
    }

    /// Depth, distance, temperature, volume and weight.
    public var system: DistanceSystem
    /// Tank pressure is chosen separately (many metric divers still use psi, and vice versa).
    public var pressure: PressureUnit

    public init(system: DistanceSystem = .metric, pressure: PressureUnit = .bar) {
        self.system = system
        self.pressure = pressure
    }

    public static let metric = UnitPreferences(system: .metric, pressure: .bar)
    public static let imperial = UnitPreferences(system: .imperial, pressure: .psi)
}
