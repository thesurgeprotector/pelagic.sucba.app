#if canImport(SwiftData)
import Foundation
import SwiftData

/// The logbook settings row's payload.
public struct LogbookSettingsPayload: Codable, Sendable, Equatable {
    public var startingNumber: Int
}

/// What sync reads from and writes to the local store. Every change that
/// arrives from the server is saved with `local: false`, so it does not
/// trigger another push.
extension DiveStore {
    // MARK: Pushing

    /// Changes made on this device that the server has not confirmed yet,
    /// including deletes. Settings use the user's id as their row id.
    public func pendingRows(_ table: SyncTable, userID: UUID) throws -> [SyncRow] {
        var rows: [SyncRow] = []
        switch table {
        case .dives:
            let records = try context.fetch(FetchDescriptor<DiveRecord>())
            for record in records where record.syncedAt != record.updatedAt {
                rows.append(try .encoding(record.log, id: record.id, modifiedAt: record.updatedAt))
            }
        case .gearItems:
            for record in try context.fetch(FetchDescriptor<GearLockerRecord>()) where record.syncedAt != record.modifiedAt {
                rows.append(try .encoding(record.item, id: record.id, modifiedAt: record.modifiedAt))
            }
        case .diverSites:
            for record in try context.fetch(FetchDescriptor<DiverSiteRecord>()) where record.syncedAt != record.updatedAt {
                rows.append(SyncRow(id: record.id, modifiedAt: record.updatedAt, payload: record.payload))
            }
        case .divePlans:
            for record in try context.fetch(FetchDescriptor<DivePlanRecord>()) where record.syncedAt != record.updatedAt {
                rows.append(SyncRow(id: record.id, modifiedAt: record.updatedAt, payload: record.payload))
            }
        case .logbookSettings:
            if let row = try context.fetch(FetchDescriptor<LogbookSettings>()).first, row.syncedAt != row.updatedAt {
                rows.append(try .encoding(LogbookSettingsPayload(startingNumber: row.startingNumber), id: userID, modifiedAt: row.updatedAt))
            }
        case .profiles:
            return [] // Kept by `DiverProfileStore`.
        }
        for tombstone in try tombstones(table) {
            rows.append(.tombstone(id: tombstone.targetID, deletedAt: tombstone.deletedAt))
        }
        return rows
    }

    /// Records that the server accepted `rows`. Anything changed again since
    /// stays pending.
    public func markPushed(_ rows: [SyncRow], table: SyncTable) throws {
        for row in rows {
            if row.deleted {
                if let tombstone = try tombstone(table, id: row.id), tombstone.deletedAt == row.modifiedAt {
                    context.delete(tombstone)
                }
                continue
            }
            switch table {
            case .dives:
                if let record = try record(id: row.id) { record.syncedAt = row.modifiedAt }
            case .gearItems:
                if let record = try gearRecord(id: row.id) { record.syncedAt = row.modifiedAt }
            case .diverSites:
                if let record = try diverSiteRecord(id: row.id) { record.syncedAt = row.modifiedAt }
            case .divePlans:
                if let record = try divePlanRecord(id: row.id) { record.syncedAt = row.modifiedAt }
            case .logbookSettings:
                if let settings = try context.fetch(FetchDescriptor<LogbookSettings>()).first { settings.syncedAt = row.modifiedAt }
            case .profiles:
                break
            }
        }
        invalidateDives()
        try context.save()
    }

    // MARK: Pulling

    /// Applies rows from the server, newest change winning. Rows that cannot
    /// be read are skipped (a newer app version may have written them).
    /// Returns how many rows changed something here.
    @discardableResult
    public func apply(_ rows: [SyncRow], table: SyncTable) throws -> Int {
        var changed = 0
        for row in rows {
            let action = SyncMerge.action(local: try localState(table, id: row.id), remote: row)
            switch action {
            case .keepLocal, .ignore:
                continue
            case .delete:
                try deleteFromSync(table, id: row.id)
                changed += 1
            case .save:
                if try saveFromSync(row, table: table) { changed += 1 }
            }
        }
        try commit(local: false)
        return changed
    }

    /// After signing in to a different account: everything here is pushed
    /// again to the new account, and deletes meant for the old one are
    /// dropped.
    public func markAllUnsynced() throws {
        for record in try context.fetch(FetchDescriptor<DiveRecord>()) { record.syncedAt = nil }
        for record in try context.fetch(FetchDescriptor<GearLockerRecord>()) { record.syncedAt = nil }
        for record in try context.fetch(FetchDescriptor<DiverSiteRecord>()) { record.syncedAt = nil }
        for record in try context.fetch(FetchDescriptor<DivePlanRecord>()) { record.syncedAt = nil }
        for row in try context.fetch(FetchDescriptor<LogbookSettings>()) { row.syncedAt = nil }
        for tombstone in try context.fetch(FetchDescriptor<SyncTombstone>()) { context.delete(tombstone) }
        invalidateDives()
        try context.save()
    }

    /// Whether anything is waiting to be pushed.
    public func hasPendingChanges(userID: UUID) throws -> Bool {
        for table in SyncTable.pushOrder {
            if try !pendingRows(table, userID: userID).isEmpty { return true }
        }
        return false
    }

    // MARK: Tombstones (used by deletes in DiveStore)

    func addTombstone(_ table: SyncTable, id: UUID) throws {
        if let existing = try tombstone(table, id: id) {
            existing.deletedAt = SyncCoding.truncated(.now)
        } else {
            context.insert(SyncTombstone(table: table, id: id))
        }
    }

    func removeTombstone(_ table: SyncTable, id: UUID) throws {
        if let existing = try tombstone(table, id: id) { context.delete(existing) }
    }

    // MARK: Private

    private func localState(_ table: SyncTable, id: UUID) throws -> LocalSyncState? {
        switch table {
        case .dives:
            if let record = try record(id: id) { return LocalSyncState(modifiedAt: record.updatedAt) }
        case .gearItems:
            if let record = try gearRecord(id: id) { return LocalSyncState(modifiedAt: record.modifiedAt) }
        case .diverSites:
            if let record = try diverSiteRecord(id: id) { return LocalSyncState(modifiedAt: record.updatedAt) }
        case .divePlans:
            if let record = try divePlanRecord(id: id) { return LocalSyncState(modifiedAt: record.updatedAt) }
        case .logbookSettings:
            if let row = try context.fetch(FetchDescriptor<LogbookSettings>()).first { return LocalSyncState(modifiedAt: row.updatedAt) }
            return nil
        case .profiles:
            return nil
        }
        return try tombstone(table, id: id).map { LocalSyncState(modifiedAt: $0.deletedAt, deleted: true) }
    }

    private func saveFromSync(_ row: SyncRow, table: SyncTable) throws -> Bool {
        switch table {
        case .dives:
            guard let log = try? row.decode(DiveLog.self), log.id == row.id else { return false }
            let record: DiveRecord
            if let existing = try self.record(id: row.id) {
                existing.update(log, at: row.modifiedAt)
                record = existing
            } else {
                record = DiveRecord(log, updatedAt: row.modifiedAt)
                context.insert(record)
            }
            record.syncedAt = record.updatedAt
        case .gearItems:
            guard let item = try? row.decode(GearLockerItem.self), item.id == row.id else { return false }
            let record: GearLockerRecord
            if let existing = try gearRecord(id: row.id) {
                existing.update(item, at: row.modifiedAt)
                record = existing
            } else {
                record = GearLockerRecord(item, updatedAt: row.modifiedAt)
                context.insert(record)
            }
            record.syncedAt = record.updatedAt
        case .diverSites:
            guard let site = try? row.decode(DiverSite.self), site.id == row.id else { return false }
            let record: DiverSiteRecord
            if let existing = try diverSiteRecord(id: row.id) {
                existing.update(site, at: row.modifiedAt)
                record = existing
            } else {
                record = DiverSiteRecord(site, updatedAt: row.modifiedAt)
                context.insert(record)
            }
            record.syncedAt = record.updatedAt
        case .divePlans:
            guard let plan = try? row.decode(DivePlan.self), plan.id == row.id else { return false }
            let record: DivePlanRecord
            if let existing = try divePlanRecord(id: row.id) {
                existing.update(plan, at: row.modifiedAt)
                record = existing
            } else {
                record = DivePlanRecord(plan, updatedAt: row.modifiedAt)
                context.insert(record)
            }
            record.syncedAt = record.updatedAt
        case .logbookSettings:
            guard let payload = try? row.decode(LogbookSettingsPayload.self) else { return false }
            let settings = try settings()
            settings.startingNumber = payload.startingNumber
            settings.updatedAt = SyncCoding.truncated(row.modifiedAt)
            settings.syncedAt = settings.updatedAt
        case .profiles:
            return false
        }
        try removeTombstone(table, id: row.id)
        return true
    }

    private func deleteFromSync(_ table: SyncTable, id: UUID) throws {
        switch table {
        case .dives:
            if let record = try record(id: id) { context.delete(record) }
        case .gearItems:
            if let record = try gearRecord(id: id) { context.delete(record) }
        case .diverSites:
            if let record = try diverSiteRecord(id: id) { context.delete(record) }
        case .divePlans:
            if let record = try divePlanRecord(id: id) { context.delete(record) }
        case .logbookSettings, .profiles:
            break
        }
        try removeTombstone(table, id: id)
    }

    private func gearRecord(id: UUID) throws -> GearLockerRecord? {
        var descriptor = FetchDescriptor<GearLockerRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func tombstone(_ table: SyncTable, id: UUID) throws -> SyncTombstone? {
        let key = SyncTombstone.key(table, id)
        var descriptor = FetchDescriptor<SyncTombstone>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func tombstones(_ table: SyncTable) throws -> [SyncTombstone] {
        let raw = table.rawValue
        return try context.fetch(FetchDescriptor<SyncTombstone>(predicate: #Predicate { $0.tableRaw == raw }))
    }
}
#endif
