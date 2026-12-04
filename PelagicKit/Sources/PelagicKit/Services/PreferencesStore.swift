import Foundation
import Observation

/// Device-local display preferences (units). Storage of dive data is always
/// metric; this only changes what the user sees and types.
@MainActor
@Observable
public final class PreferencesStore {
    private let defaults: UserDefaults
    private static let systemKey = "units.system"
    private static let pressureKey = "units.pressure"

    public var units: UnitPreferences {
        didSet {
            defaults.set(units.system.rawValue, forKey: Self.systemKey)
            defaults.set(units.pressure.rawValue, forKey: Self.pressureKey)
        }
    }

    /// Reads saved units, or picks them from the region on first launch.
    public init(defaults: UserDefaults = .standard, locale: Locale = .current) {
        self.defaults = defaults
        let fallback = UnitPreferences.defaultFor(locale: locale)
        let system = defaults.string(forKey: Self.systemKey).flatMap(UnitPreferences.DistanceSystem.init(rawValue:)) ?? fallback.system
        let pressure = defaults.string(forKey: Self.pressureKey).flatMap(UnitPreferences.PressureUnit.init(rawValue:)) ?? fallback.pressure
        self.units = UnitPreferences(system: system, pressure: pressure)
    }
}
