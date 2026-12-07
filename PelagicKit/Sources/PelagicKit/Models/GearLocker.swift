import Foundation

/// Gear categories, for the log form and the Gear Locker.
public enum GearKind: String, Codable, Sendable, CaseIterable, Hashable {
    case computer, bcd, regulator, tank, suit, camera, other

    /// Unknown values from newer versions read as "other".
    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = GearKind(rawValue: raw) ?? .other
    }
}

/// One item in the diver's gear locker (Pro): what it is, its warranty,
/// and its service schedule.
public struct GearLockerItem: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: UUID
    public var kind: GearKind
    /// What the diver calls it, e.g. "Shearwater" or "Main reg".
    public var name: String
    public var addedAt: Date
    public var manufacturer: String
    public var model: String
    public var serialNumber: String
    public var purchaseDate: Date?
    public var warranty: Warranty
    /// Service and inspection schedule. Starts from `GearMaintenance.suggestedTasks(for:)`.
    public var maintenance: [MaintenanceTask]
    public var notes: String
    /// The catalog model this item was filled from, if any. The item keeps
    /// its own copy of every value, so the catalog changing never changes it.
    public var catalogItemID: UUID?
    /// The diver's own photo of this item, kept by `PhotoStore` under this
    /// id. Without one, the app shows an icon (catalog photos from makers
    /// are not used).
    public var photoID: UUID?

    public init(
        id: UUID = UUID(),
        kind: GearKind,
        name: String,
        addedAt: Date = .now,
        manufacturer: String = "",
        model: String = "",
        serialNumber: String = "",
        purchaseDate: Date? = nil,
        warranty: Warranty = .none,
        maintenance: [MaintenanceTask] = [],
        notes: String = "",
        catalogItemID: UUID? = nil,
        photoID: UUID? = nil
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.addedAt = addedAt
        self.manufacturer = manufacturer
        self.model = model
        self.serialNumber = serialNumber
        self.purchaseDate = purchaseDate
        self.warranty = warranty
        self.maintenance = maintenance
        self.notes = notes
        self.catalogItemID = catalogItemID
        self.photoID = photoID
    }

    /// The fields beyond id, kind, name and date, stored together.
    public var details: GearDetails {
        get { GearDetails(manufacturer: manufacturer, model: model, serialNumber: serialNumber, purchaseDate: purchaseDate, warranty: warranty, maintenance: maintenance, notes: notes, catalogItemID: catalogItemID, photoID: photoID) }
        set {
            manufacturer = newValue.manufacturer
            model = newValue.model
            serialNumber = newValue.serialNumber
            purchaseDate = newValue.purchaseDate
            warranty = newValue.warranty
            maintenance = newValue.maintenance
            notes = newValue.notes
            catalogItemID = newValue.catalogItemID
            photoID = newValue.photoID
        }
    }
}

/// Everything about a locker item except its id, kind, name and date.
/// Lenient decoding, so older and newer versions read each other's data.
public struct GearDetails: Codable, Sendable, Equatable, Hashable {
    public var manufacturer = ""
    public var model = ""
    public var serialNumber = ""
    public var purchaseDate: Date?
    public var warranty: Warranty = .none
    public var maintenance: [MaintenanceTask] = []
    public var notes = ""
    public var catalogItemID: UUID?
    public var photoID: UUID?

    public init(manufacturer: String = "", model: String = "", serialNumber: String = "", purchaseDate: Date? = nil, warranty: Warranty = .none, maintenance: [MaintenanceTask] = [], notes: String = "", catalogItemID: UUID? = nil, photoID: UUID? = nil) {
        self.manufacturer = manufacturer
        self.model = model
        self.serialNumber = serialNumber
        self.purchaseDate = purchaseDate
        self.warranty = warranty
        self.maintenance = maintenance
        self.notes = notes
        self.catalogItemID = catalogItemID
        self.photoID = photoID
    }

    private enum CodingKeys: String, CodingKey { case manufacturer, model, serialNumber, purchaseDate, warranty, maintenance, notes, catalogItemID, photoID }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        manufacturer = (try? c.decodeIfPresent(String.self, forKey: .manufacturer)) ?? ""
        model = (try? c.decodeIfPresent(String.self, forKey: .model)) ?? ""
        serialNumber = (try? c.decodeIfPresent(String.self, forKey: .serialNumber)) ?? ""
        purchaseDate = try? c.decodeIfPresent(Date.self, forKey: .purchaseDate)
        warranty = (try? c.decodeIfPresent(Warranty.self, forKey: .warranty)) ?? .none
        maintenance = (try? c.decodeIfPresent([MaintenanceTask].self, forKey: .maintenance)) ?? []
        notes = (try? c.decodeIfPresent(String.self, forKey: .notes)) ?? ""
        catalogItemID = try? c.decodeIfPresent(UUID.self, forKey: .catalogItemID)
        photoID = try? c.decodeIfPresent(UUID.self, forKey: .photoID)
    }
}

/// How long the maker's warranty lasts from the purchase date.
public enum Warranty: Codable, Sendable, Equatable, Hashable {
    case none
    case months(Int)
    case lifetime

    /// Common lengths to offer first, in months.
    public static let commonMonths = [12, 24, 36, 60]
}

/// One recurring job on a piece of gear: a service, an inspection or a
/// check. Due after `intervalMonths` or `intervalDives`, whichever comes
/// first, counted from `lastDone` (or the purchase date, or when the item
/// was added).
public struct MaintenanceTask: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: UUID
    public var title: String
    public var intervalMonths: Int?
    public var intervalDives: Int?
    public var lastDone: Date?

    public init(id: UUID = UUID(), title: String, intervalMonths: Int? = nil, intervalDives: Int? = nil, lastDone: Date? = nil) {
        self.id = id
        self.title = title
        self.intervalMonths = intervalMonths
        self.intervalDives = intervalDives
        self.lastDone = lastDone
    }
}

/// A choice in a gear picker.
public struct GearOption: Sendable, Equatable, Identifiable, Hashable {
    public var name: String
    /// Set when the option is a locker item.
    public var lockerItemID: UUID?
    public var id: String { name.lowercased() }

    public init(name: String, lockerItemID: UUID? = nil) {
        self.name = name
        self.lockerItemID = lockerItemID
    }
}

public enum GearOptions {
    /// Locker items of this kind first (alphabetical), then names typed on
    /// past dives, most used first. No duplicates by name.
    public static func options(for kind: GearKind, locker: [GearLockerItem], dives: [DiveLog]) -> [GearOption] {
        var result = locker
            .filter { $0.kind == kind }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .map { GearOption(name: $0.name, lockerItemID: $0.id) }
        let names = dives.sorted { $0.startTime > $1.startTime }.flatMap { names(of: kind, in: $0.gear) }
        for name in DiveAutofill.ranked(names, limit: 50) where !result.contains(where: { $0.id == name.lowercased() }) {
            result.append(GearOption(name: name))
        }
        return result
    }

    /// The typed names for one kind of gear on a dive.
    public static func names(of kind: GearKind, in gear: DiveGear) -> [String] {
        let raw: [String] = switch kind {
        case .computer: gear.computers
        case .bcd: [gear.bcd]
        case .regulator: [gear.regulator]
        case .camera: gear.cameras
        case .tank, .suit: []
        case .other: gear.other
        }
        return raw.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}
