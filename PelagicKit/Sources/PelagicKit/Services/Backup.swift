import Foundation

/// One file holding the diver's dives, gear locker and profile (with its
/// photo and shops), to keep or to move to a new device by Files or AirDrop
/// (Serge, 2026-12-10). JSON, so other platforms can read it too. Dive
/// photos are not inside: they stay in the Photos library or sync.
public struct Backup: Codable, Sendable, Equatable {
    /// Bumped only for changes older apps can't read.
    public static let currentVersion = 1
    public var version: Int
    public var exportedAt: Date
    public var profile: DiverProfile
    /// The profile photo as JPEG, if there is one.
    public var profilePhoto: Data?
    public var dives: [DiveLog]
    public var gear: [GearLockerItem]
    /// Planned dives. Nil in backups from before planning.
    public var plans: [DivePlan]?

    public init(exportedAt: Date = .now, profile: DiverProfile, profilePhoto: Data? = nil, dives: [DiveLog], gear: [GearLockerItem], plans: [DivePlan]? = nil) {
        self.version = Self.currentVersion
        self.exportedAt = exportedAt
        self.profile = profile
        self.profilePhoto = profilePhoto
        self.dives = dives
        self.gear = gear
        self.plans = plans
    }

    public enum ReadError: Error, Equatable {
        /// Not a backup file.
        case unreadable
        /// Made by a newer version of the app.
        case newerVersion(Int)
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        // Seconds since 1970: exact, and easy for any platform to read.
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> Backup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        struct Header: Decodable { var version: Int }
        guard let header = try? decoder.decode(Header.self, from: data) else { throw ReadError.unreadable }
        guard header.version <= currentVersion else { throw ReadError.newerVersion(header.version) }
        guard let backup = try? decoder.decode(Backup.self, from: data) else { throw ReadError.unreadable }
        return backup
    }

    /// "Pelagic Backup 2026-12-10.json" (the app's display name first).
    public static func fileName(appName: String, date: Date = .now) -> String {
        let day = date.formatted(.iso8601.year().month().day())
        return "\(appName) Backup \(day).json"
    }

    // MARK: Restoring

    /// What restoring would do, for the confirmation before it.
    public struct Plan: Sendable, Equatable {
        public var newDives: Int
        public var updatedDives: Int
        public var newGear: Int
        public var updatedGear: Int
    }

    /// Dives and gear are matched by id: new ones are added, ones already
    /// here are replaced by the backup's copy. Nothing is deleted.
    public func plan(existingDives: [DiveLog], existingGear: [GearLockerItem]) -> Plan {
        let diveIDs = Set(existingDives.map(\.id)), gearIDs = Set(existingGear.map(\.id))
        let updatedDives = dives.filter { diveIDs.contains($0.id) }.count
        let updatedGear = gear.filter { gearIDs.contains($0.id) }.count
        return Plan(newDives: dives.count - updatedDives, updatedDives: updatedDives, newGear: gear.count - updatedGear, updatedGear: updatedGear)
    }

    /// The profile after restoring: an empty profile here (a new device)
    /// takes the backup's whole; otherwise this device keeps its name,
    /// tagline and photo, and gains the backup's certifications and shops
    /// it doesn't have.
    public func mergedProfile(into current: DiverProfile) -> DiverProfile {
        let isEmpty = current.name.isEmpty && current.tagline.isEmpty && current.certifications.isEmpty && !current.hasPhoto && current.shops.isEmpty
        if isEmpty { return profile }
        var result = current
        for card in profile.certifications where !result.certifications.contains(where: { $0.id == card.id }) {
            result.certifications.append(card)
        }
        for shop in profile.shops { result.shops = DiveShops.adding(shop, to: result.shops) }
        return result
    }
}
