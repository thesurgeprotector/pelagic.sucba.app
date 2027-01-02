import Foundation

/// The server side of sync, for one signed-in user. `SupabaseSyncRemote`
/// talks to Supabase; `InMemorySyncRemote` stands in for tests and previews.
public protocol SyncRemote: Sendable {
    /// Upserts rows. The server keeps whichever version has the newer
    /// `modifiedAt`, so pushing stale rows is harmless.
    func push(_ rows: [SyncRow], to table: SyncTable) async throws

    /// Rows whose server time is after `cursor` (all rows when nil), oldest
    /// first, at most `limit`.
    func pull(_ table: SyncTable, after cursor: String?, limit: Int) async throws -> [SyncRow]

    /// Stores a file at `path` inside the user's folder of `bucket`
    /// (`siteMedia` has no user folders, and keeps a file already there).
    func upload(_ data: Data, bucket: SyncBucket, path: String, contentType: String) async throws

    /// Reads a file from the user's folder. Throws `SyncRemoteError.notFound`
    /// when there is none.
    func download(bucket: SyncBucket, path: String) async throws -> Data

    /// Deletes files. Missing ones, and ones the server keeps, are skipped.
    func remove(bucket: SyncBucket, paths: [String]) async throws
}

public enum SyncBucket: String, Sendable, CaseIterable {
    /// `<photo id>` (original) and `<photo id>-thumb.jpg`.
    case divePhotos = "dive-photos"
    /// `avatar.jpg`.
    case avatars
    /// Photos and videos of submitted sites: `SiteMedia.path(site:)`.
    case siteMedia = "site-media"
}

public enum SyncRemoteError: Error, Equatable, Sendable {
    case notFound
    case notSignedIn
    /// The server doesn't have this table yet: its migration hasn't been run.
    case missingTable
}

/// Keeps rows and files in memory and applies the same last-write-wins rule
/// as the Postgres trigger. For tests and previews.
public actor InMemorySyncRemote: SyncRemote {
    public private(set) var tables: [SyncTable: [UUID: SyncRow]] = [:]
    public private(set) var files: [String: Data] = [:]
    /// Set to make every call fail, e.g. with `URLError(.notConnectedToInternet)`.
    public var failure: (any Error)?
    /// Tables this server doesn't have, as before their migration is run.
    public var missingTables: Set<SyncTable> = []
    /// Buckets that refuse uploads, as before their migration is run.
    public var missingBuckets: Set<SyncBucket> = []
    private var clock = 0

    public init() {}

    public func setFailure(_ error: (any Error)?) { failure = error }

    public func setMissingTables(_ tables: Set<SyncTable>) { missingTables = tables }

    public func setMissingBuckets(_ buckets: Set<SyncBucket>) { missingBuckets = buckets }

    public func push(_ rows: [SyncRow], to table: SyncTable) async throws {
        if let failure { throw failure }
        if missingTables.contains(table) { throw SyncRemoteError.missingTable }
        for row in rows {
            if let existing = tables[table]?[row.id], row.modifiedAt < existing.modifiedAt { continue }
            clock += 1
            var stored = row
            if row.deleted { stored.payload = Data("{}".utf8) }
            stored.serverUpdatedAt = Self.stamp(clock)
            tables[table, default: [:]][row.id] = stored
        }
    }

    public func pull(_ table: SyncTable, after cursor: String?, limit: Int) async throws -> [SyncRow] {
        if let failure { throw failure }
        if missingTables.contains(table) { throw SyncRemoteError.missingTable }
        let rows = (tables[table] ?? [:]).values
            .filter { cursor == nil || $0.serverUpdatedAt! > cursor! }
            .sorted { $0.serverUpdatedAt! < $1.serverUpdatedAt! }
        return Array(rows.prefix(limit))
    }

    public func upload(_ data: Data, bucket: SyncBucket, path: String, contentType: String) async throws {
        if let failure { throw failure }
        if missingBuckets.contains(bucket) { throw SyncRemoteError.notFound }
        files["\(bucket.rawValue)/\(path)"] = data
    }

    public func remove(bucket: SyncBucket, paths: [String]) async throws {
        if let failure { throw failure }
        for path in paths { files["\(bucket.rawValue)/\(path)"] = nil }
    }

    public func download(bucket: SyncBucket, path: String) async throws -> Data {
        if let failure { throw failure }
        guard let data = files["\(bucket.rawValue)/\(path)"] else { throw SyncRemoteError.notFound }
        return data
    }

    /// Sortable fake server times.
    private static func stamp(_ n: Int) -> String { String(format: "2026-01-01T00:00:00.%06dZ", n) }
}
