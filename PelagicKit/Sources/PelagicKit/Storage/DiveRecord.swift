#if canImport(SwiftData)
import Foundation
import SwiftData

/// SwiftData row for one dive.
///
/// The whole `DiveLog` is kept as JSON in `payload` (the same JSON sync will
/// send), and the fields the app sorts or filters on are copied into
/// columns. This keeps the schema stable while the dive fields grow.
@Model
public final class DiveRecord {
    @Attribute(.unique) public var id: UUID
    public var startTime: Date
    public var manualNumber: Int?
    public var siteName: String
    /// Last change, for sync (millisecond precision, see `SyncCoding`).
    public var updatedAt: Date
    /// The `updatedAt` the server last confirmed. When it differs from
    /// `updatedAt` the dive has changes to push. Nil: never synced.
    public var syncedAt: Date?
    @Attribute(.externalStorage) public var payload: Data

    public init(_ log: DiveLog, updatedAt: Date = .now) {
        self.id = log.id
        self.startTime = log.startTime
        self.manualNumber = log.manualNumber
        self.siteName = log.location.siteName
        self.updatedAt = SyncCoding.truncated(updatedAt)
        self.payload = (try? DiveRecord.encoder.encode(log)) ?? Data()
    }

    /// The dive. Falls back to a blank dive with this record's id and time if
    /// the payload cannot be read, so a bad row never crashes the app.
    public var log: DiveLog {
        (try? DiveRecord.decoder.decode(DiveLog.self, from: payload))
            ?? DiveLog(id: id, startTime: startTime, manualNumber: manualNumber)
    }

    public func update(_ log: DiveLog, at date: Date = .now) {
        precondition(log.id == id, "A record keeps its dive id")
        startTime = log.startTime
        manualNumber = log.manualNumber
        siteName = log.location.siteName
        updatedAt = SyncCoding.truncated(date)
        if let data = try? DiveRecord.encoder.encode(log) { payload = data }
    }

    // Default date strategy keeps full precision, so `startTime` in the
    // column and in the payload always match.
    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }

    private static var decoder: JSONDecoder { JSONDecoder() }
}

/// One gear locker item.
@Model
public final class GearLockerRecord {
    @Attribute(.unique) public var id: UUID
    public var kindRaw: String
    public var name: String
    public var addedAt: Date
    /// Last change, for sync. Nil on items from before sync: treated as
    /// `addedAt`.
    public var updatedAt: Date?
    /// The `updatedAt` the server last confirmed (see `DiveRecord.syncedAt`).
    public var syncedAt: Date?
    /// `GearDetails` as JSON: maker, model, serial, dates, warranty and
    /// service schedule. Optional so stores from before it existed migrate.
    public var detailsData: Data?

    public init(_ item: GearLockerItem, updatedAt: Date = .now) {
        self.id = item.id
        self.kindRaw = item.kind.rawValue
        self.name = item.name
        self.addedAt = item.addedAt
        self.updatedAt = SyncCoding.truncated(updatedAt)
        self.detailsData = try? JSONEncoder().encode(item.details)
    }

    public func update(_ item: GearLockerItem, at date: Date = .now) {
        kindRaw = item.kind.rawValue
        name = item.name
        detailsData = try? JSONEncoder().encode(item.details)
        updatedAt = SyncCoding.truncated(date)
    }

    /// When this item last changed.
    public var modifiedAt: Date { updatedAt ?? addedAt }

    public var item: GearLockerItem {
        var item = GearLockerItem(id: id, kind: GearKind(rawValue: kindRaw) ?? .other, name: name, addedAt: addedAt)
        if let detailsData, let details = try? JSONDecoder().decode(GearDetails.self, from: detailsData) {
            item.details = details
        }
        return item
    }
}

/// A dive site the diver added (`DiverSite`), kept as JSON like dives.
@Model
public final class DiverSiteRecord {
    @Attribute(.unique) public var id: UUID
    public var name: String
    /// Last change, for sync (see `DiveRecord.updatedAt`).
    public var updatedAt: Date
    /// The `updatedAt` the server last confirmed (see `DiveRecord.syncedAt`).
    public var syncedAt: Date?
    public var payload: Data

    public init(_ site: DiverSite, updatedAt: Date = .now) {
        self.id = site.id
        self.name = site.name
        self.updatedAt = SyncCoding.truncated(updatedAt)
        self.payload = (try? SyncCoding.encoder.encode(site)) ?? Data()
    }

    public func update(_ site: DiverSite, at date: Date = .now) {
        precondition(site.id == id, "A record keeps its site id")
        name = site.name
        updatedAt = SyncCoding.truncated(date)
        if let data = try? SyncCoding.encoder.encode(site) { payload = data }
    }

    /// The site; a blank one with this id and name if the payload can't be read.
    public var site: DiverSite {
        (try? SyncCoding.decoder.decode(DiverSite.self, from: payload)) ?? DiverSite(id: id, name: name)
    }
}

/// A dive planned ahead (`DivePlan`), kept as JSON like dives.
@Model
public final class DivePlanRecord {
    @Attribute(.unique) public var id: UUID
    public var startTime: Date
    /// Last change, for sync (see `DiveRecord.updatedAt`).
    public var updatedAt: Date
    /// The `updatedAt` the server last confirmed (see `DiveRecord.syncedAt`).
    public var syncedAt: Date?
    public var payload: Data

    public init(_ plan: DivePlan, updatedAt: Date = .now) {
        self.id = plan.id
        self.startTime = plan.startTime
        self.updatedAt = SyncCoding.truncated(updatedAt)
        self.payload = (try? SyncCoding.encoder.encode(plan)) ?? Data()
    }

    public func update(_ plan: DivePlan, at date: Date = .now) {
        precondition(plan.id == id, "A record keeps its plan id")
        startTime = plan.startTime
        updatedAt = SyncCoding.truncated(date)
        if let data = try? SyncCoding.encoder.encode(plan) { payload = data }
    }

    /// The plan; a blank one with this id and time if the payload can't be read.
    public var plan: DivePlan {
        (try? SyncCoding.decoder.decode(DivePlan.self, from: payload)) ?? DivePlan(id: id, startTime: startTime)
    }
}

/// Logbook-wide settings. One row.
@Model
public final class LogbookSettings {
    /// Number given to the first dive. See `DiveNumbering`.
    public var startingNumber: Int
    public var updatedAt: Date
    /// The `updatedAt` the server last confirmed (see `DiveRecord.syncedAt`).
    public var syncedAt: Date?

    public init(startingNumber: Int = DiveNumbering.defaultStartingNumber, updatedAt: Date = .now) {
        self.startingNumber = startingNumber
        self.updatedAt = SyncCoding.truncated(updatedAt)
    }
}

/// A local delete still to be pushed, so other devices delete it too.
/// Removed once the server has it.
@Model
public final class SyncTombstone {
    @Attribute(.unique) public var key: String
    public var tableRaw: String
    /// The deleted object's id. (Not `objectID`: SwiftData models are Core
    /// Data objects underneath, and that name is taken.)
    public var targetID: UUID
    public var deletedAt: Date

    public init(table: SyncTable, id: UUID, deletedAt: Date = .now) {
        self.key = Self.key(table, id)
        self.tableRaw = table.rawValue
        self.targetID = id
        self.deletedAt = SyncCoding.truncated(deletedAt)
    }

    public var table: SyncTable? { SyncTable(rawValue: tableRaw) }

    static func key(_ table: SyncTable, _ id: UUID) -> String { "\(table.rawValue)/\(id.uuidString)" }
}
#endif
