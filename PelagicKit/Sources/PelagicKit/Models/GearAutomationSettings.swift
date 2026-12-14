import Foundation

/// Gear automations the diver turns on or off (Serge, 2026-12-14): what
/// gear new dives start with, weight suggestions, which alerts show, and
/// usage stats. Kept on the device with the other settings.
public struct GearAutomationSettings: Codable, Sendable, Equatable {
    /// What gear a new dive starts with.
    public var kitMode: KitMode
    /// The diver's saved kits, e.g. "Cold water" or "Bonaire trip".
    public var kits: [SavedKit]
    /// The kit new dives use when `kitMode` is `.chosenKit`.
    public var activeKitID: UUID?
    /// Last day the chosen kit applies (end of a trip). Nil: until changed.
    /// After it, new dives fall back to the last dive's gear.
    public var activeKitUntil: Date?

    /// Show a weight suggestion on the log form.
    public var suggestsWeight: Bool
    /// The diver's body weight in kilograms, for the weight calculator.
    public var bodyWeightKilograms: Double?

    /// Service and warranty reminders: Needs Attention and notifications.
    public var serviceReminders: Bool
    /// Tank visual inspection and hydrostatic test alerts.
    public var tankAlerts: Bool
    /// Certification expiry alerts (cards with an expiry date).
    public var certificationAlerts: Bool
    /// Dives, hours, depth and last use on each item.
    public var showsUsageStats: Bool

    /// What gear a new dive starts with.
    public enum KitMode: String, Codable, Sendable, CaseIterable, Hashable {
        /// Nothing: the diver picks gear, or taps "Copy last dive".
        case off
        /// The gear from the diver's last dive.
        case lastDive = "last_dive"
        /// The gear last used at the dive site, once a site is chosen;
        /// the last dive's gear until then.
        case perSite = "per_site"
        /// A saved kit the diver picks, e.g. for a trip, optionally until a date.
        case chosenKit = "chosen_kit"
    }

    public init(
        kitMode: KitMode = .lastDive,
        kits: [SavedKit] = [],
        activeKitID: UUID? = nil,
        activeKitUntil: Date? = nil,
        suggestsWeight: Bool = true,
        bodyWeightKilograms: Double? = nil,
        serviceReminders: Bool = true,
        tankAlerts: Bool = true,
        certificationAlerts: Bool = true,
        showsUsageStats: Bool = true
    ) {
        self.kitMode = kitMode
        self.kits = kits
        self.activeKitID = activeKitID
        self.activeKitUntil = activeKitUntil
        self.suggestsWeight = suggestsWeight
        self.bodyWeightKilograms = bodyWeightKilograms
        self.serviceReminders = serviceReminders
        self.tankAlerts = tankAlerts
        self.certificationAlerts = certificationAlerts
        self.showsUsageStats = showsUsageStats
    }

    private enum CodingKeys: String, CodingKey {
        case kitMode, kits, activeKitID, activeKitUntil, suggestsWeight, bodyWeightKilograms
        case serviceReminders, tankAlerts, certificationAlerts, showsUsageStats
    }

    /// Lenient: settings from an older or newer version still load.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = GearAutomationSettings()
        kitMode = (try? c.decodeIfPresent(String.self, forKey: .kitMode)).flatMap(KitMode.init(rawValue:)) ?? fallback.kitMode
        kits = (try? c.decodeIfPresent([SavedKit].self, forKey: .kits)) ?? []
        activeKitID = try? c.decodeIfPresent(UUID.self, forKey: .activeKitID)
        activeKitUntil = try? c.decodeIfPresent(Date.self, forKey: .activeKitUntil)
        suggestsWeight = (try? c.decodeIfPresent(Bool.self, forKey: .suggestsWeight)) ?? fallback.suggestsWeight
        bodyWeightKilograms = try? c.decodeIfPresent(Double.self, forKey: .bodyWeightKilograms)
        serviceReminders = (try? c.decodeIfPresent(Bool.self, forKey: .serviceReminders)) ?? fallback.serviceReminders
        tankAlerts = (try? c.decodeIfPresent(Bool.self, forKey: .tankAlerts)) ?? fallback.tankAlerts
        certificationAlerts = (try? c.decodeIfPresent(Bool.self, forKey: .certificationAlerts)) ?? fallback.certificationAlerts
        showsUsageStats = (try? c.decodeIfPresent(Bool.self, forKey: .showsUsageStats)) ?? fallback.showsUsageStats
    }

    /// The chosen kit, if the mode uses one, it still exists and its end
    /// date (counted to the end of that day) hasn't passed.
    public func activeKit(on date: Date, calendar: Calendar = .current) -> SavedKit? {
        guard kitMode == .chosenKit, let activeKitID, let kit = kits.first(where: { $0.id == activeKitID }) else { return nil }
        if let until = activeKitUntil,
           let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: until)),
           date >= end { return nil }
        return kit
    }
}

/// A named set of gear: what a dive's Gear section holds (weight, suit,
/// typed names and locker items).
public struct SavedKit: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var gear: DiveGear

    public init(id: UUID = UUID(), name: String, gear: DiveGear) {
        self.id = id
        self.name = name
        self.gear = gear
    }

    private enum CodingKeys: String, CodingKey { case id, name, gear }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        gear = (try? c.decodeIfPresent(DiveGear.self, forKey: .gear)) ?? DiveGear()
    }
}
