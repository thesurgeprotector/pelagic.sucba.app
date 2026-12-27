import Foundation

/// The tables devices sync through Supabase. Each has the same core columns;
/// see `supabase/migrations`.
public enum SyncTable: String, CaseIterable, Sendable, Codable {
    case profiles
    case logbookSettings = "logbook_settings"
    case gearItems = "gear_items"
    case dives
    /// Sites the diver added, and their submissions to the public list.
    case diverSites = "diver_sites"
    /// Dives planned ahead.
    case divePlans = "dive_plans"

    /// Push order: gear and sites before the dives that link to them.
    public static let pushOrder: [SyncTable] = [.profiles, .logbookSettings, .gearItems, .diverSites, .dives, .divePlans]
}

/// One row as it travels to and from Supabase.
public struct SyncRow: Sendable, Equatable {
    public var id: UUID
    /// When a device last changed it (that device's clock). Last write wins.
    public var modifiedAt: Date
    /// Tombstone: the object was deleted.
    public var deleted: Bool
    /// The object as `SyncCoding` JSON. Empty for tombstones.
    public var payload: Data
    /// Server clock of the last accepted write, as Postgres wrote it. Set
    /// on rows read from the server; the pull cursor.
    public var serverUpdatedAt: String?

    public init(id: UUID, modifiedAt: Date, deleted: Bool = false, payload: Data, serverUpdatedAt: String? = nil) {
        self.id = id
        self.modifiedAt = modifiedAt
        self.deleted = deleted
        self.payload = payload
        self.serverUpdatedAt = serverUpdatedAt
    }

    public static func tombstone(id: UUID, deletedAt: Date) -> SyncRow {
        SyncRow(id: id, modifiedAt: deletedAt, deleted: true, payload: Data("{}".utf8))
    }

    public static func encoding<T: Encodable>(_ value: T, id: UUID, modifiedAt: Date) throws -> SyncRow {
        SyncRow(id: id, modifiedAt: modifiedAt, payload: try SyncCoding.encoder.encode(value))
    }

    public func decode<T: Decodable>(_ type: T.Type) throws -> T {
        try SyncCoding.decoder.decode(type, from: payload)
    }
}

/// What this device knows about one object.
public struct LocalSyncState: Sendable, Equatable {
    public var modifiedAt: Date
    public var deleted: Bool

    public init(modifiedAt: Date, deleted: Bool = false) {
        self.modifiedAt = modifiedAt
        self.deleted = deleted
    }
}

/// Decides what to do with a row pulled from the server. Pure, so every
/// platform can port the rules and their tests.
public enum SyncMerge {
    public enum Action: Equatable, Sendable {
        /// Save the server's version here (insert or replace).
        case save
        /// Delete the object here.
        case delete
        /// Keep what this device has (it is the same or newer, and will push).
        case keepLocal
        /// Nothing to do: a delete for something this device never had.
        case ignore
    }

    /// Last write wins on `modifiedAt`; ties keep the local copy, which
    /// is then the same data.
    public static func action(local: LocalSyncState?, remote: SyncRow) -> Action {
        guard let local else { return remote.deleted ? .ignore : .save }
        if SyncCoding.sameInstant(local.modifiedAt, remote.modifiedAt) || local.modifiedAt > remote.modifiedAt {
            return .keepLocal
        }
        if remote.deleted { return local.deleted ? .keepLocal : .delete }
        return .save
    }
}
