import Foundation
import Observation

/// Device-local display preferences (units, clock, date format). Storage of
/// dive data is always metric and UTC; this only changes what the user sees
/// and types.
@MainActor
@Observable
public final class PreferencesStore {
    private let defaults: UserDefaults

    private enum Key {
        static let legacySystem = "units.system"
        static let depth = "units.depth"
        static let pressure = "units.pressure"
        static let temperature = "units.temperature"
        static let weight = "units.weight"
        static let volume = "units.volume"
        static let clock = "time.clock"
        static let dateOrder = "time.dateOrder"
        static let firstWeekday = "time.firstWeekday"
        static let appearance = "appearance"
        static let logging = "logging.defaults"
        static let ascentLimit = "profile.ascentRateLimit"
        static let divePage = "divePage.layout"
        static let profileChart = "profile.chart.v2"
        static let mapLayers = "map.layers"
        static let mapViewport = "map.viewport"
        static let gear = "gear.automation"
        static let autoFillConditions = "conditions.autoFill"
        static let logAutomation = "log.automation"
        static let confirmSwipeDelete = "log.confirmSwipeDelete"
    }

    public var units: UnitPreferences {
        didSet {
            defaults.set(units.depth.rawValue, forKey: Key.depth)
            defaults.set(units.pressure.rawValue, forKey: Key.pressure)
            defaults.set(units.temperature.rawValue, forKey: Key.temperature)
            defaults.set(units.weight.rawValue, forKey: Key.weight)
            defaults.set(units.volume.rawValue, forKey: Key.volume)
        }
    }

    public var dateTime: DateTimePreferences {
        didSet {
            defaults.set(dateTime.clock.rawValue, forKey: Key.clock)
            defaults.set(dateTime.dateOrder.rawValue, forKey: Key.dateOrder)
        }
    }

    public var firstWeekday: FirstWeekday {
        didSet { defaults.set(firstWeekday.rawValue, forKey: Key.firstWeekday) }
    }

    public var appearance: AppAppearance {
        didSet { defaults.set(appearance.rawValue, forKey: Key.appearance) }
    }

    /// What new dives start with.
    public var logging: LoggingDefaults {
        didSet { defaults.set(try? JSONEncoder().encode(logging), forKey: Key.logging) }
    }

    /// Ascent speed above which the profile chart highlights the ascent,
    /// m/min (stored metric). A display aid, not decompression advice.
    public var ascentRateLimitMetersPerMinute: Double {
        didSet { defaults.set(ascentRateLimitMetersPerMinute, forKey: Key.ascentLimit) }
    }

    /// Card order, hidden cards and stat cards on the dive page.
    public var divePage: DivePageLayout {
        didSet { defaults.set(try? JSONEncoder().encode(divePage), forKey: Key.divePage) }
    }

    /// Which overlays the profile chart draws, and how.
    public var profileChart: ProfileChartSettings {
        didSet { defaults.set(try? JSONEncoder().encode(profileChart), forKey: Key.profileChart) }
    }

    /// What the Map tab shows: your dives, dive sites, your map lists.
    public var mapLayers: MapLayers {
        didSet { defaults.set(try? JSONEncoder().encode(mapLayers), forKey: Key.mapLayers) }
    }

    /// Where the Map tab's camera was last left, so it reopens there.
    /// nil until the diver first moves the map.
    public var mapViewport: MapViewport? {
        didSet { defaults.set(try? JSONEncoder().encode(mapViewport), forKey: Key.mapViewport) }
    }

    /// Default kit, weight suggestion, gear and certification alerts, and
    /// usage stats (Gear Locker settings).
    public var gear: GearAutomationSettings {
        didSet { defaults.set(try? JSONEncoder().encode(gear), forKey: Key.gear) }
    }

    /// Look up weather and sea conditions when a dive is saved (Pro). On by default.
    public var autoFillConditions: Bool {
        didSet { defaults.set(autoFillConditions, forKey: Key.autoFillConditions) }
    }

    /// Details the app works out for each dive (numbers, surface interval,
    /// gas, sun tags, moon, tide, likely species), each switchable.
    public var logAutomation: LogAutomationSettings {
        didSet { defaults.set(try? JSONEncoder().encode(logAutomation), forKey: Key.logAutomation) }
    }

    /// Ask before deleting a dive or a plan swiped open in a list. On by default.
    /// The dive and plan pages always ask, since their Delete is a single tap.
    public var confirmSwipeDelete: Bool {
        didSet { defaults.set(confirmSwipeDelete, forKey: Key.confirmSwipeDelete) }
    }

    /// Reads saved settings, or picks units from the region on first launch.
    /// A single "metric or imperial" choice from an earlier version is kept.
    public init(defaults: UserDefaults = .standard, locale: Locale = .current) {
        self.defaults = defaults
        let legacy = defaults.string(forKey: Key.legacySystem).flatMap(UnitPreferences.DistanceSystem.init(rawValue:))
        var fallback = UnitPreferences.defaultFor(locale: locale)
        if let legacy { fallback = UnitPreferences(system: legacy, pressure: fallback.pressure) }

        func read<T: RawRepresentable>(_ key: String, _ otherwise: T) -> T where T.RawValue == String {
            guard let raw = defaults.string(forKey: key), let value = T(rawValue: raw) else { return otherwise }
            return value
        }
        self.units = UnitPreferences(
            depth: read(Key.depth, fallback.depth),
            pressure: read(Key.pressure, fallback.pressure),
            temperature: read(Key.temperature, fallback.temperature),
            weight: read(Key.weight, fallback.weight),
            volume: read(Key.volume, fallback.volume)
        )
        self.dateTime = DateTimePreferences(
            clock: read(Key.clock, DateTimePreferences.Clock.system),
            dateOrder: read(Key.dateOrder, DateTimePreferences.DateOrder.system)
        )
        self.firstWeekday = read(Key.firstWeekday, FirstWeekday.system)
        self.appearance = read(Key.appearance, AppAppearance.system)
        let savedLimit = defaults.double(forKey: Key.ascentLimit)
        self.ascentRateLimitMetersPerMinute = savedLimit > 0 ? savedLimit : AscentRate.defaultLimitMetersPerMinute
        self.divePage = defaults.data(forKey: Key.divePage).flatMap { try? JSONDecoder().decode(DivePageLayout.self, from: $0) } ?? DivePageLayout()
        self.profileChart = defaults.data(forKey: Key.profileChart).flatMap { try? JSONDecoder().decode(ProfileChartSettings.self, from: $0) } ?? ProfileChartSettings()
        self.mapLayers = defaults.data(forKey: Key.mapLayers).flatMap { try? JSONDecoder().decode(MapLayers.self, from: $0) } ?? MapLayers()
        self.mapViewport = defaults.data(forKey: Key.mapViewport).flatMap { try? JSONDecoder().decode(MapViewport.self, from: $0) }
        self.gear = defaults.data(forKey: Key.gear).flatMap { try? JSONDecoder().decode(GearAutomationSettings.self, from: $0) } ?? GearAutomationSettings()
        self.autoFillConditions = defaults.object(forKey: Key.autoFillConditions) as? Bool ?? true
        self.confirmSwipeDelete = defaults.object(forKey: Key.confirmSwipeDelete) as? Bool ?? true
        self.logAutomation = defaults.data(forKey: Key.logAutomation).flatMap { try? JSONDecoder().decode(LogAutomationSettings.self, from: $0) } ?? LogAutomationSettings()
        self.logging = defaults.data(forKey: Key.logging).flatMap { try? JSONDecoder().decode(LoggingDefaults.self, from: $0) } ?? LoggingDefaults()
    }
}
