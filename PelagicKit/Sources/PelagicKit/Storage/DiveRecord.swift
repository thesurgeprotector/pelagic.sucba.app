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
    /// Last local change, for sync.
    public var updatedAt: Date
    @Attribute(.externalStorage) public var payload: Data

    public init(_ log: DiveLog, updatedAt: Date = .now) {
        self.id = log.id
        self.startTime = log.startTime
        self.manualNumber = log.manualNumber
        self.siteName = log.location.siteName
        self.updatedAt = updatedAt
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
        updatedAt = date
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
    /// `GearDetails` as JSON: maker, model, serial, dates, warranty and
    /// service schedule. Optional so stores from before it existed migrate.
    public var detailsData: Data?

    public init(_ item: GearLockerItem) {
        self.id = item.id
        self.kindRaw = item.kind.rawValue
        self.name = item.name
        self.addedAt = item.addedAt
        self.detailsData = try? JSONEncoder().encode(item.details)
    }

    public func update(_ item: GearLockerItem) {
        kindRaw = item.kind.rawValue
        name = item.name
        detailsData = try? JSONEncoder().encode(item.details)
    }

    public var item: GearLockerItem {
        var item = GearLockerItem(id: id, kind: GearKind(rawValue: kindRaw) ?? .other, name: name, addedAt: addedAt)
        if let detailsData, let details = try? JSONDecoder().decode(GearDetails.self, from: detailsData) {
            item.details = details
        }
        return item
    }
}

/// Logbook-wide settings. One row.
@Model
public final class LogbookSettings {
    /// Number given to the first dive. See `DiveNumbering`.
    public var startingNumber: Int
    public var updatedAt: Date

    public init(startingNumber: Int = DiveNumbering.defaultStartingNumber, updatedAt: Date = .now) {
        self.startingNumber = startingNumber
        self.updatedAt = updatedAt
    }
}
#endif
