import Foundation

/// What a new dive starts with, set once in Settings. Copying the last dive
/// and most-used suggestions still work on top of these.
public struct LoggingDefaults: Codable, Sendable, Equatable {
    /// Dive types ticked on every new dive, e.g. boat.
    public var diveTypes: Set<DiveType>
    /// Water type for new dives. Nil follows the diver's most used, else salt.
    public var water: WaterType?
    /// Gas for the first tank. Nil leaves the tank empty (air when filled in).
    public var gas: GasMix?
    /// Tank for the first tank (a `TankPreset` id). Nil leaves it unset.
    public var tankPresetID: String?
    /// Start new dives with a safety stop already logged.
    public var logsSafetyStop: Bool
    /// The safety stop used when one is logged. Nil uses 5 m (or 15 ft) for 3 minutes.
    public var safetyStop: SafetyStop?

    public init(
        diveTypes: Set<DiveType> = [],
        water: WaterType? = nil,
        gas: GasMix? = nil,
        tankPresetID: String? = nil,
        logsSafetyStop: Bool = false,
        safetyStop: SafetyStop? = nil
    ) {
        self.diveTypes = diveTypes
        self.water = water
        self.gas = gas
        self.tankPresetID = tankPresetID
        self.logsSafetyStop = logsSafetyStop
        self.safetyStop = safetyStop
    }

    /// The safety stop to log: the diver's own, else the standard one.
    public func safetyStop(for units: UnitPreferences) -> SafetyStop {
        safetyStop ?? .standard(for: units)
    }

    /// Lenient: settings saved by an older version still load.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        diveTypes = (try? c.decodeIfPresent(Set<DiveType>.self, forKey: .diveTypes)) ?? []
        water = try? c.decodeIfPresent(WaterType.self, forKey: .water)
        gas = try? c.decodeIfPresent(GasMix.self, forKey: .gas)
        tankPresetID = try? c.decodeIfPresent(String.self, forKey: .tankPresetID)
        logsSafetyStop = (try? c.decodeIfPresent(Bool.self, forKey: .logsSafetyStop)) ?? false
        safetyStop = try? c.decodeIfPresent(SafetyStop.self, forKey: .safetyStop)
    }
}

/// Light, dark, or follow the phone.
public enum AppAppearance: String, Codable, Sendable, CaseIterable {
    case system, light, dark
}

/// The first day shown in calendars and date pickers.
public enum FirstWeekday: String, Codable, Sendable, CaseIterable {
    case system, sunday, monday, saturday

    /// `Calendar.firstWeekday` (1 = Sunday), or nil to follow the phone.
    public var calendarValue: Int? {
        switch self {
        case .system: nil
        case .sunday: 1
        case .monday: 2
        case .saturday: 7
        }
    }

    /// `calendar` with this first weekday.
    public func calendar(adjusting calendar: Calendar = .current) -> Calendar {
        var result = calendar
        if let calendarValue { result.firstWeekday = calendarValue }
        return result
    }
}
