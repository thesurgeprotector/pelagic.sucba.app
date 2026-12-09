import Foundation
import Testing
@testable import PelagicKit

/// Last write wins. The same rule runs in the Postgres trigger
/// (supabase/migrations, `sync_guard`).
struct SyncMergeTests {
    let id = UUID()
    let earlier = Date(timeIntervalSince1970: 1_000)
    let later = Date(timeIntervalSince1970: 2_000)

    func row(at date: Date, deleted: Bool = false) -> SyncRow {
        deleted ? .tombstone(id: id, deletedAt: date) : SyncRow(id: id, modifiedAt: date, payload: Data("{}".utf8))
    }

    @Test func newRowsAreSaved() {
        #expect(SyncMerge.action(local: nil, remote: row(at: earlier)) == .save)
    }

    @Test func deletesOfUnknownRowsAreIgnored() {
        #expect(SyncMerge.action(local: nil, remote: row(at: earlier, deleted: true)) == .ignore)
    }

    @Test func newerRemoteWins() {
        #expect(SyncMerge.action(local: LocalSyncState(modifiedAt: earlier), remote: row(at: later)) == .save)
        #expect(SyncMerge.action(local: LocalSyncState(modifiedAt: earlier), remote: row(at: later, deleted: true)) == .delete)
    }

    @Test func newerLocalWins() {
        #expect(SyncMerge.action(local: LocalSyncState(modifiedAt: later), remote: row(at: earlier)) == .keepLocal)
        #expect(SyncMerge.action(local: LocalSyncState(modifiedAt: later), remote: row(at: earlier, deleted: true)) == .keepLocal)
    }

    @Test func tiesKeepLocal() {
        #expect(SyncMerge.action(local: LocalSyncState(modifiedAt: later), remote: row(at: later)) == .keepLocal)
        // The server keeps milliseconds; finer differences are the same write.
        #expect(SyncMerge.action(local: LocalSyncState(modifiedAt: later.addingTimeInterval(0.0004)), remote: row(at: later)) == .keepLocal)
    }

    @Test func editAfterLocalDeleteBringsTheObjectBack() {
        let deletedHere = LocalSyncState(modifiedAt: earlier, deleted: true)
        #expect(SyncMerge.action(local: deletedHere, remote: row(at: later)) == .save)
        #expect(SyncMerge.action(local: deletedHere, remote: row(at: later, deleted: true)) == .keepLocal)
    }
}
