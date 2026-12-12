import Foundation

/// A diver's own named set of dives to show on the map, e.g. "Trips with
/// the new camera" or "Red Sea 2026". A dive is in the list when it was
/// picked by hand, used any of the chosen gear, or has any of the chosen tags.
public struct MapList: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: UUID
    public var name: String
    /// Dives picked one by one.
    public var diveIDs: [UUID]
    /// Gear Locker items: every dive the item was used on.
    public var gearIDs: [UUID]
    /// Dive tags, matched ignoring case.
    public var tags: [String]
    public var color: MapListColor
    public var isShown: Bool

    public init(id: UUID = UUID(), name: String, diveIDs: [UUID] = [], gearIDs: [UUID] = [], tags: [String] = [], color: MapListColor = .purple, isShown: Bool = true) {
        self.id = id
        self.name = name
        self.diveIDs = diveIDs
        self.gearIDs = gearIDs
        self.tags = tags
        self.color = color
        self.isShown = isShown
    }

    /// True when nothing is chosen yet, so the list matches no dives.
    public var isEmpty: Bool { diveIDs.isEmpty && gearIDs.isEmpty && tags.isEmpty }

    /// Whether a dive belongs to the list.
    public func contains(_ dive: DiveLog) -> Bool {
        if diveIDs.contains(dive.id) { return true }
        if !gearIDs.isEmpty, dive.gear.lockerItemIDs.contains(where: gearIDs.contains) { return true }
        if !tags.isEmpty {
            let wanted = Set(tags.map(MapList.tagKey))
            if dive.notes.tags.contains(where: { wanted.contains(MapList.tagKey($0)) }) { return true }
        }
        return false
    }

    /// The list's dives, in the order given.
    public func dives(from dives: [DiveLog]) -> [DiveLog] {
        dives.filter(contains)
    }

    static func tagKey(_ tag: String) -> String {
        tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

/// Pin colors a map list can use. Named so every platform can pick its own shade.
public enum MapListColor: String, Codable, Sendable, CaseIterable {
    case purple, pink, red, yellow, green, blue, indigo
}

/// What the map shows. Stored per device (PreferencesStore).
public struct MapLayers: Codable, Sendable, Equatable {
    /// Every dive with a map pin.
    public var showMyDives: Bool
    /// Curated site lists (`SiteList.id`) switched off. Stored as the hidden
    /// ones so a list added later starts shown.
    public var hiddenSiteLists: Set<String>
    /// Every registry site, whatever list it is in.
    public var showAllSites: Bool
    public var lists: [MapList]

    public init(showMyDives: Bool = true, hiddenSiteLists: Set<String> = [], showAllSites: Bool = false, lists: [MapList] = []) {
        self.showMyDives = showMyDives
        self.hiddenSiteLists = hiddenSiteLists
        self.showAllSites = showAllSites
        self.lists = lists
    }

    public func showsSiteList(_ id: String) -> Bool { !hiddenSiteLists.contains(id) }

    public mutating func setSiteList(_ id: String, shown: Bool) {
        if shown { hiddenSiteLists.remove(id) } else { hiddenSiteLists.insert(id) }
    }

    /// Registry sites to draw: every site, or those in at least one shown list.
    public func sites(from registry: DiveSiteRegistry) -> [RegistrySite] {
        if showAllSites { return registry.sites }
        return registry.sites.filter { site in site.lists.contains(where: showsSiteList) }
    }

    /// A dive pin to draw, with the list it is drawn for (nil = My Dives).
    public struct DivePin: Sendable, Equatable {
        public var dive: DiveLog
        public var list: MapList?
    }

    /// Dives to draw, once each. A dive in a shown list takes that list's
    /// pin (the first such list); other dives show under My Dives when it is on.
    /// Only dives with a map pin are returned.
    public func divePins(from dives: [DiveLog]) -> [DivePin] {
        let shownLists = lists.filter(\.isShown)
        return dives.compactMap { dive in
            guard dive.location.coordinate != nil else { return nil }
            if let list = shownLists.first(where: { $0.contains(dive) }) { return DivePin(dive: dive, list: list) }
            return showMyDives ? DivePin(dive: dive, list: nil) : nil
        }
    }

    private enum CodingKeys: String, CodingKey { case showMyDives, hiddenSiteLists, showAllSites, lists }
    /// Before 2026-12-12 there was one list, switched by `showTop100`.
    private enum LegacyKeys: String, CodingKey { case showTop100 }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(showMyDives, forKey: .showMyDives)
        try c.encode(hiddenSiteLists.sorted(), forKey: .hiddenSiteLists)
        try c.encode(showAllSites, forKey: .showAllSites)
        try c.encode(lists, forKey: .lists)
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        showMyDives = try c.decodeIfPresent(Bool.self, forKey: .showMyDives) ?? true
        if let hidden = try c.decodeIfPresent([String].self, forKey: .hiddenSiteLists) {
            hiddenSiteLists = Set(hidden)
        } else {
            let legacy = try decoder.container(keyedBy: LegacyKeys.self)
            let showTop100 = try legacy.decodeIfPresent(Bool.self, forKey: .showTop100) ?? true
            hiddenSiteLists = showTop100 ? [] : [RegistrySite.top100]
        }
        showAllSites = try c.decodeIfPresent(Bool.self, forKey: .showAllSites) ?? false
        lists = try c.decodeIfPresent([MapList].self, forKey: .lists) ?? []
    }
}

/// Choices for building a map list from the diver's logbook.
public enum MapListChoices {
    /// Every tag used on a dive, once each (first spelling seen), alphabetical.
    public static func tags(in dives: [DiveLog]) -> [String] {
        var seen: [String: String] = [:]
        for tag in dives.flatMap(\.notes.tags) {
            let key = MapList.tagKey(tag)
            if !key.isEmpty, seen[key] == nil { seen[key] = tag.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        return seen.values.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// How many dives each locker item was used on.
    public static func diveCounts(for items: [GearLockerItem], in dives: [DiveLog]) -> [UUID: Int] {
        var counts: [UUID: Int] = [:]
        for dive in dives { for id in Set(dive.gear.lockerItemIDs) { counts[id, default: 0] += 1 } }
        return Dictionary(uniqueKeysWithValues: items.map { ($0.id, counts[$0.id] ?? 0) })
    }
}

/// A saved map camera: where the diver left the Map tab. Plain numbers so
/// other platforms can store and restore the same view.
public struct MapViewport: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double
    /// Camera distance from the centre, in meters.
    public var distanceMeters: Double
    public var heading: Double
    public var pitch: Double

    public init(latitude: Double, longitude: Double, distanceMeters: Double, heading: Double = 0, pitch: Double = 0) {
        self.latitude = latitude
        self.longitude = longitude
        self.distanceMeters = distanceMeters
        self.heading = heading
        self.pitch = pitch
    }

    /// False for values a map can't show (NaN, out of range, zero distance).
    public var isValid: Bool {
        latitude.isFinite && longitude.isFinite && distanceMeters.isFinite && heading.isFinite && pitch.isFinite
            && (-90...90).contains(latitude) && (-180...180).contains(longitude) && distanceMeters > 0
    }
}
