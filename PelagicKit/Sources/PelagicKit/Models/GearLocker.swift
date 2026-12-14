import Foundation

/// Gear categories, for the log form and the Gear Locker.
public enum GearKind: String, Codable, Sendable, CaseIterable, Hashable {
    case computer, bcd, regulator, tank, suit
    /// Masks (a snorkel is an optional add-on) and fins (Serge, 2026-12-10).
    case mask, fins
    case camera
    /// Depth and pressure gauges and air-integration transmitters (Serge, 2026-12-09).
    case gauge
    /// Rebreathers and other tech diving gear, entered by hand (Serge, 2026-12-09).
    case tech
    /// Protection, safety, tools and anything else, in sub-categories the
    /// diver can add to (`GearSpecs.otherCategory`).
    case other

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
    /// Icon color and the kind-specific fields (tank, DIN/yoke, air integration, gauge).
    public var specs: GearSpecs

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
        photoID: UUID? = nil,
        specs: GearSpecs = GearSpecs()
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
        self.specs = specs
    }

    private enum CodingKeys: String, CodingKey { case id, kind, name, addedAt, manufacturer, model, serialNumber, purchaseDate, warranty, maintenance, notes, catalogItemID, photoID, specs }

    /// Id, kind, name and date are required; the rest is lenient, so an
    /// item synced from an older or newer version still reads.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(GearKind.self, forKey: .kind)
        name = try c.decode(String.self, forKey: .name)
        addedAt = try c.decode(Date.self, forKey: .addedAt)
        manufacturer = (try? c.decodeIfPresent(String.self, forKey: .manufacturer)) ?? ""
        model = (try? c.decodeIfPresent(String.self, forKey: .model)) ?? ""
        serialNumber = (try? c.decodeIfPresent(String.self, forKey: .serialNumber)) ?? ""
        purchaseDate = try? c.decodeIfPresent(Date.self, forKey: .purchaseDate)
        warranty = (try? c.decodeIfPresent(Warranty.self, forKey: .warranty)) ?? .none
        maintenance = (try? c.decodeIfPresent([MaintenanceTask].self, forKey: .maintenance)) ?? []
        notes = (try? c.decodeIfPresent(String.self, forKey: .notes)) ?? ""
        catalogItemID = try? c.decodeIfPresent(UUID.self, forKey: .catalogItemID)
        photoID = try? c.decodeIfPresent(UUID.self, forKey: .photoID)
        specs = (try? c.decodeIfPresent(GearSpecs.self, forKey: .specs)) ?? GearSpecs()
    }

    /// The fields beyond id, kind, name and date, stored together.
    public var details: GearDetails {
        get { GearDetails(manufacturer: manufacturer, model: model, serialNumber: serialNumber, purchaseDate: purchaseDate, warranty: warranty, maintenance: maintenance, notes: notes, catalogItemID: catalogItemID, photoID: photoID, specs: specs) }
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
            specs = newValue.specs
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
    public var specs = GearSpecs()

    public init(manufacturer: String = "", model: String = "", serialNumber: String = "", purchaseDate: Date? = nil, warranty: Warranty = .none, maintenance: [MaintenanceTask] = [], notes: String = "", catalogItemID: UUID? = nil, photoID: UUID? = nil, specs: GearSpecs = GearSpecs()) {
        self.manufacturer = manufacturer
        self.model = model
        self.serialNumber = serialNumber
        self.purchaseDate = purchaseDate
        self.warranty = warranty
        self.maintenance = maintenance
        self.notes = notes
        self.catalogItemID = catalogItemID
        self.photoID = photoID
        self.specs = specs
    }

    private enum CodingKeys: String, CodingKey { case manufacturer, model, serialNumber, purchaseDate, warranty, maintenance, notes, catalogItemID, photoID, specs }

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
        specs = (try? c.decodeIfPresent(GearSpecs.self, forKey: .specs)) ?? GearSpecs()
    }
}

/// What a locker item is beyond maker and model: its icon color, and the
/// fields that only some kinds use (tank valve and gas, DIN or yoke, air
/// integration, gauge type). Fields a kind doesn't use stay at their
/// defaults. Lenient decoding, like `GearDetails`.
public struct GearSpecs: Codable, Sendable, Equatable, Hashable {
    /// The icon's color. Nil is the app's default (green for a nitrox tank).
    public var color: GearColor?

    // Tanks and regulators
    /// DIN or yoke (A-clamp). Nil until set; editors default it by region.
    public var valveConnection: ValveConnection?
    /// The diver has, or the gear takes, a DIN/yoke adaptor.
    public var hasAdaptor = false

    // Tanks
    /// K, H or Y valve. Nil until set; editors default to K.
    public var valve: TankValve?
    /// Working (service) pressure in bar. Filled from the catalog; editable.
    public var workingPressureBar: Double?
    /// Water capacity in liters. Filled from the catalog; editable.
    public var waterCapacityLiters: Double?
    public var alloyCode = ""
    public var hydroTestNumber = ""
    /// The diver's own label for the tank, often a number.
    public var tankLabel = ""
    /// Marked as a nitrox tank: the icon turns green and the oxygen
    /// percentage sets the maximum operating depth.
    public var nitrox = false
    /// The tech gas rows (oxygen, nitrogen, helium, argon, hydrogen) are shown.
    public var techGas = false
    public var gas = TankGas()
    /// The ppO2 limit the maximum operating depth is worked out for, in bar.
    public var maxPPO2Bar = TankGas.defaultMaxPPO2
    /// Typed maximum operating depth in meters, used when there is no
    /// oxygen percentage to work it out from.
    public var manualMaxDepthMeters: Double?

    // Computers and regulators
    /// Air integration in use: a wireless transmitter on a regulator first
    /// stage sends tank pressure to a computer.
    public var airIntegration = false
    /// On a computer, the regulator its transmitter is on; on a regulator,
    /// the computer it sends to. Optional.
    public var airIntegrationPartnerID: UUID?

    // Suits
    /// Filled from the catalog model's type; the diver can set it by hand.
    public var suitType: SuitType?
    /// Thickness as the maker writes it, e.g. "7/5" or "3", in millimeters.
    public var suitThickness = ""
    public var suitSize = ""
    /// Drysuits: shell material and seal type.
    public var drysuitShell: DrysuitShell?
    public var drysuitSeals: DrysuitSeals?

    // Camera gear
    /// Action camera, camera, smartphone, housing, lighting or accessory.
    /// Filled from the catalog's group; the diver can set it by hand.
    public var cameraType: CameraGearType?
    /// Housings, lighting and accessories: the camera (a locker item) it's
    /// used with. Optional (Serge, 2026-12-10).
    public var cameraID: UUID?

    // Every kind
    /// Where the diver bought it (Serge, 2026-12-10). Also kept in the
    /// profile's shops.
    public var purchasedFrom: DiveShop?

    // Regulators
    /// Set, first stage, second stage or octopus. Filled from the catalog
    /// model's sub-category; the diver can set it. Nil: not known (treated
    /// like a set).
    public var regulatorPart: RegulatorPart?
    /// What this item is kept with (Serge, 2026-12-10): a second stage or
    /// octopus on its first stage or set, a wing on its backplate (or the
    /// other way round), other gear on a BCD. It's counted on every dive
    /// that one is on; see `GearKits`.
    public var attachedToID: UUID?
    /// Dives the item would follow from what it's attached to (or its
    /// camera, or its regulator for a transmitter) but wasn't on: the
    /// diver unticked them.
    public var skippedDiveIDs: [UUID] = []

    // BCDs
    /// All-in-one, wing, backplate or other. Filled from the catalog
    /// model's sub-category; the diver can set it.
    public var bcdPart: BCDPart?

    // Masks
    /// A snorkel kept with the mask; the diver types its maker and model.
    public var hasSnorkel = false
    public var snorkelMaker = ""
    public var snorkelModel = ""

    // Other gear
    /// Sub-category: one of `OtherGearCategory`'s raw values, or a name the
    /// diver made up. Empty: not sorted yet (shown under Other).
    public var otherCategory = ""

    // Gauges
    public var gaugeType: GaugeType?
    /// AI transmitter: the computer it sends to, and the regulator it's on.
    public var transmitterComputerID: UUID?
    public var transmitterRegulatorID: UUID?

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case color, valveConnection, hasAdaptor, valve, workingPressureBar, waterCapacityLiters, alloyCode, hydroTestNumber, tankLabel
        case nitrox, techGas, gas, maxPPO2Bar, manualMaxDepthMeters, airIntegration, airIntegrationPartnerID
        case gaugeType, transmitterComputerID, transmitterRegulatorID
        case suitType, suitThickness, suitSize, drysuitShell, drysuitSeals
        case cameraType, cameraID
        case hasSnorkel, snorkelMaker, snorkelModel, otherCategory
        case regulatorPart, attachedToID, purchasedFrom, skippedDiveIDs, bcdPart
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        color = (try? c.decodeIfPresent(String.self, forKey: .color)).flatMap(GearColor.init(rawValue:))
        valveConnection = (try? c.decodeIfPresent(String.self, forKey: .valveConnection)).flatMap(ValveConnection.init(rawValue:))
        hasAdaptor = (try? c.decodeIfPresent(Bool.self, forKey: .hasAdaptor)) ?? false
        valve = (try? c.decodeIfPresent(String.self, forKey: .valve)).flatMap(TankValve.init(rawValue:))
        workingPressureBar = try? c.decodeIfPresent(Double.self, forKey: .workingPressureBar)
        waterCapacityLiters = try? c.decodeIfPresent(Double.self, forKey: .waterCapacityLiters)
        alloyCode = (try? c.decodeIfPresent(String.self, forKey: .alloyCode)) ?? ""
        hydroTestNumber = (try? c.decodeIfPresent(String.self, forKey: .hydroTestNumber)) ?? ""
        tankLabel = (try? c.decodeIfPresent(String.self, forKey: .tankLabel)) ?? ""
        nitrox = (try? c.decodeIfPresent(Bool.self, forKey: .nitrox)) ?? false
        techGas = (try? c.decodeIfPresent(Bool.self, forKey: .techGas)) ?? false
        gas = (try? c.decodeIfPresent(TankGas.self, forKey: .gas)) ?? TankGas()
        maxPPO2Bar = (try? c.decodeIfPresent(Double.self, forKey: .maxPPO2Bar)) ?? TankGas.defaultMaxPPO2
        manualMaxDepthMeters = try? c.decodeIfPresent(Double.self, forKey: .manualMaxDepthMeters)
        airIntegration = (try? c.decodeIfPresent(Bool.self, forKey: .airIntegration)) ?? false
        airIntegrationPartnerID = try? c.decodeIfPresent(UUID.self, forKey: .airIntegrationPartnerID)
        gaugeType = (try? c.decodeIfPresent(String.self, forKey: .gaugeType)).flatMap(GaugeType.init(rawValue:))
        transmitterComputerID = try? c.decodeIfPresent(UUID.self, forKey: .transmitterComputerID)
        transmitterRegulatorID = try? c.decodeIfPresent(UUID.self, forKey: .transmitterRegulatorID)
        suitType = (try? c.decodeIfPresent(String.self, forKey: .suitType)).flatMap(SuitType.init(rawValue:))
        suitThickness = (try? c.decodeIfPresent(String.self, forKey: .suitThickness)) ?? ""
        suitSize = (try? c.decodeIfPresent(String.self, forKey: .suitSize)) ?? ""
        drysuitShell = (try? c.decodeIfPresent(String.self, forKey: .drysuitShell)).flatMap(DrysuitShell.init(rawValue:))
        drysuitSeals = (try? c.decodeIfPresent(String.self, forKey: .drysuitSeals)).flatMap(DrysuitSeals.init(rawValue:))
        cameraType = (try? c.decodeIfPresent(String.self, forKey: .cameraType)).flatMap(CameraGearType.init(rawValue:))
        cameraID = try? c.decodeIfPresent(UUID.self, forKey: .cameraID)
        hasSnorkel = (try? c.decodeIfPresent(Bool.self, forKey: .hasSnorkel)) ?? false
        snorkelMaker = (try? c.decodeIfPresent(String.self, forKey: .snorkelMaker)) ?? ""
        snorkelModel = (try? c.decodeIfPresent(String.self, forKey: .snorkelModel)) ?? ""
        otherCategory = (try? c.decodeIfPresent(String.self, forKey: .otherCategory)) ?? ""
        regulatorPart = (try? c.decodeIfPresent(String.self, forKey: .regulatorPart)).flatMap(RegulatorPart.init(rawValue:))
        attachedToID = try? c.decodeIfPresent(UUID.self, forKey: .attachedToID)
        purchasedFrom = try? c.decodeIfPresent(DiveShop.self, forKey: .purchasedFrom)
        skippedDiveIDs = (try? c.decodeIfPresent([UUID].self, forKey: .skippedDiveIDs)) ?? []
        bcdPart = (try? c.decodeIfPresent(String.self, forKey: .bcdPart)).flatMap(BCDPart.init(rawValue:))
    }
}

/// A color for a gear icon. Raw values are stored; unknown ones read as nil.
public enum GearColor: String, Codable, Sendable, CaseIterable, Hashable {
    case blue, teal, green, yellow, orange, red, pink, purple, gray
    /// Pure black (Serge, 2026-12-10).
    case black
}

/// How a regulator first stage meets the tank valve.
public enum ValveConnection: String, Codable, Sendable, CaseIterable, Hashable {
    case yoke, din

    /// Members of the European Union (ISO 3166-1 alpha-2), where DIN is
    /// the default (Serge, 2026-12-09).
    public static let dinRegions: Set<String> = [
        "AT", "BE", "BG", "HR", "CY", "CZ", "DK", "EE", "FI", "FR", "DE", "GR", "HU", "IE",
        "IT", "LV", "LT", "LU", "MT", "NL", "PL", "PT", "RO", "SK", "SI", "ES", "SE",
    ]

    /// DIN in the EU, yoke everywhere else (and when the region is unknown).
    public static func regionalDefault(region: String?) -> ValveConnection {
        guard let region else { return .yoke }
        return dinRegions.contains(region.uppercased()) ? .din : .yoke
    }
}

/// Tank valve type.
public enum TankValve: String, Codable, Sendable, CaseIterable, Hashable {
    /// Single outlet, the most common.
    case k
    /// Two outlets side by side, each with its own knob.
    case h
    /// Two outlets in a Y, each with its own knob.
    case y
}

/// Suit type. Raw values match the catalog's suit categories.
public enum SuitType: String, Codable, Sendable, CaseIterable, Hashable {
    case wetsuit
    case semiDry = "semi_dry"
    case drysuit
    /// Shorty or skin.
    case shorty

    /// The suit type for a catalog category, nil for other kinds' categories.
    public init?(_ category: GearCatalogItem.Category?) {
        guard let category, let type = SuitType(rawValue: category.rawValue) else { return nil }
        self = type
    }
}

/// Camera gear groups (Serge, 2026-12-10). Raw values match the catalog's
/// camera categories.
public enum CameraGearType: String, Codable, Sendable, CaseIterable, Hashable {
    case actionCamera = "action_camera"
    case camera
    case smartphone
    case housing
    /// Strobes and video lights.
    case lighting
    /// Trays, arms, wet lenses, ports, filters and the rest.
    case accessory

    /// The type for a catalog category, nil for other kinds' categories.
    public init?(_ category: GearCatalogItem.Category?) {
        guard let category, let type = CameraGearType(rawValue: category.rawValue) else { return nil }
        self = type
    }

    /// Something that takes pictures (the others can be linked to one).
    public var takesPictures: Bool {
        self == .actionCamera || self == .camera || self == .smartphone
    }
}

/// What part of a regulator a locker item is. Raw values match the
/// catalog's regulator categories.
public enum RegulatorPart: String, Codable, Sendable, CaseIterable, Hashable {
    /// First and second stage together.
    case set
    case firstStage = "first_stage"
    case secondStage = "second_stage"
    /// Alternate air source.
    case octopus

    /// The part for a catalog category, nil for other kinds' categories.
    public init?(_ category: GearCatalogItem.Category?) {
        guard let category, let part = RegulatorPart(rawValue: category.rawValue) else { return nil }
        self = part
    }

    /// Meets the tank valve: DIN or yoke, an adaptor and an air-integration
    /// transmitter only apply here (Serge, 2026-12-10). Nil (unknown) counts.
    public static func meetsTheValve(_ part: RegulatorPart?) -> Bool {
        part != .secondStage && part != .octopus
    }

    /// Second stages and octopuses attach to a first stage or set.
    public var attaches: Bool { self == .secondStage || self == .octopus }
}

/// What kind of BCD a locker item is. Raw values match the catalog's BCD
/// categories.
public enum BCDPart: String, Codable, Sendable, CaseIterable, Hashable {
    /// All-in-one: jacket, back-inflate or hybrid.
    case bcd
    case wing
    /// A backplate and harness.
    case backplate
    case other

    public init?(_ category: GearCatalogItem.Category?) {
        guard let category, let part = BCDPart(rawValue: category.rawValue) else { return nil }
        self = part
    }

    /// Wings and backplates make a kit with each other (Serge, 2026-12-10).
    public var kitsWith: BCDPart? {
        switch self {
        case .wing: .backplate
        case .backplate: .wing
        case .bcd, .other: nil
        }
    }
}

public extension GearLockerItem {
    /// A regulator that meets the tank valve (first stage, set, or unknown part).
    var meetsTheValve: Bool { kind == .regulator && RegulatorPart.meetsTheValve(resolvedRegulatorPart) }

    /// The part as set, or else as the catalog model says (regulators saved
    /// before parts existed, e.g. a first stage picked from the catalog).
    var resolvedRegulatorPart: RegulatorPart? {
        specs.regulatorPart ?? RegulatorPart(catalogItemID.flatMap(GearCatalog.bundled.item(id:))?.category)
    }

    /// The BCD part as set, or else as the catalog model says.
    var resolvedBCDPart: BCDPart? {
        specs.bcdPart ?? BCDPart(catalogItemID.flatMap(GearCatalog.bundled.item(id:))?.category)
    }

    /// Locker items this one can be attached to: a second stage or octopus
    /// to first stages and sets, a wing to backplates and a backplate to
    /// wings, other gear to any BCD. Never to itself or to something
    /// already attached to it.
    static func attachTargets(for item: GearLockerItem, in locker: [GearLockerItem]) -> [GearLockerItem] {
        let candidates: [GearLockerItem]
        switch item.kind {
        case .regulator:
            candidates = locker.filter { $0.kind == .regulator && ($0.resolvedRegulatorPart == .firstStage || $0.resolvedRegulatorPart == .set) }
        case .bcd:
            guard let partner = item.resolvedBCDPart?.kitsWith else { return [] }
            candidates = locker.filter { $0.kind == .bcd && $0.resolvedBCDPart == partner }
        case .other:
            candidates = locker.filter { $0.kind == .bcd }
        default:
            return []
        }
        return candidates
            .filter { $0.id != item.id && !GearKits.chain(from: $0, in: locker).contains(item.id) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Items attached to this one (seconds, octopuses, a wing or plate,
    /// other gear).
    static func attached(to item: GearLockerItem, in locker: [GearLockerItem]) -> [GearLockerItem] {
        locker.filter { $0.id != item.id && $0.specs.attachedToID == item.id }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// The built-in sub-categories of Other gear (Serge, 2026-12-10). Divers
/// can add their own; those are stored as typed.
public enum OtherGearCategory: String, Codable, Sendable, CaseIterable, Hashable {
    /// Boots, hoods, gloves.
    case protection
    /// Primary, backup and canister dive lights.
    case lights
    /// SMBs, reels and spools, compasses, first aid and other safety gear.
    case safety
    /// Knives, cutters, repair kits.
    case tools
    /// Diver propulsion vehicles.
    case scooters
    /// Gear bags and travel cases.
    case bags
    case other

    /// Sub-categories for the picker and the locker, in order: the built-in
    /// ones, then the diver's own from `locker` (alphabetical, each once,
    /// ignoring case and outer spaces).
    public static func all(in locker: [GearLockerItem]) -> [String] {
        let builtIn = allCases.filter { $0 != .other }.map(\.rawValue)
        var seen = Set(allCases.map(\.rawValue))
        let custom = locker
            .filter { $0.kind == .other }
            .map { $0.specs.otherCategory.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        return builtIn + custom + [other.rawValue]
    }

    /// The sub-category an item is listed under: built-in matches ignore
    /// case, unsorted items go under Other, and a custom name keeps the
    /// spelling first used in `known`.
    public static func key(for item: GearLockerItem, known: [String]) -> String {
        let typed = item.specs.otherCategory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return other.rawValue }
        return known.first { $0.lowercased() == typed.lowercased() } ?? typed
    }
}

/// What a drysuit's shell is made of.
public enum DrysuitShell: String, Codable, Sendable, CaseIterable, Hashable {
    case trilaminate
    case neoprene
    case crushedNeoprene = "crushed_neoprene"
    case rubber
    case other
}

/// A drysuit's neck and wrist seals.
public enum DrysuitSeals: String, Codable, Sendable, CaseIterable, Hashable {
    case latex, silicone, neoprene, mixed
}

/// Gauge sub-categories (Serge, 2026-12-09).
public enum GaugeType: String, Codable, Sendable, CaseIterable, Hashable {
    case depth
    case pressure
    case depthAndPressure = "depth_pressure"
    case transmitter = "ai_transmitter"
    case other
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
    /// What the task is, when the app needs to know: a tank's visual
    /// inspection or hydrostatic test (for tank alerts). Nil for the rest.
    public var role: Role?

    /// Tasks the app treats specially.
    public enum Role: String, Codable, Sendable, CaseIterable, Hashable {
        /// Tank visual inspection (VIP).
        case visualInspection = "visual_inspection"
        /// Tank hydrostatic test.
        case hydroTest = "hydro_test"
    }

    public init(id: UUID = UUID(), title: String, intervalMonths: Int? = nil, intervalDives: Int? = nil, lastDone: Date? = nil, role: Role? = nil) {
        self.id = id
        self.title = title
        self.intervalMonths = intervalMonths
        self.intervalDives = intervalDives
        self.lastDone = lastDone
        self.role = role
    }

    private enum CodingKeys: String, CodingKey { case id, title, intervalMonths, intervalDives, lastDone, role }

    /// Lenient: tasks saved before roles existed still read, and an unknown
    /// role from a newer version reads as none.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        intervalMonths = try? c.decodeIfPresent(Int.self, forKey: .intervalMonths)
        intervalDives = try? c.decodeIfPresent(Int.self, forKey: .intervalDives)
        lastDone = try? c.decodeIfPresent(Date.self, forKey: .lastDone)
        role = (try? c.decodeIfPresent(String.self, forKey: .role)).flatMap(Role.init(rawValue:))
    }

    /// The role as stored, else worked out from a tank task's suggested
    /// English title (tanks saved before roles existed).
    public var resolvedRole: Role? {
        if let role { return role }
        switch title.lowercased() {
        case "visual inspection": return .visualInspection
        case "hydrostatic test": return .hydroTest
        default: return nil
        }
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
        case .tank, .suit, .mask, .fins, .gauge, .tech: []
        case .other: gear.other
        }
        return raw.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}
