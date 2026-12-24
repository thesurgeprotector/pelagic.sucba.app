import Foundation
import Supabase

/// Entry point to the shared Supabase backend (Postgres + PostGIS, Auth,
/// Storage). Devices sync through Supabase, never iCloud, so Android and the
/// web can join later.
///
/// Holds the one `SupabaseClient` the app uses. The signed-in session is
/// kept in the Keychain by the SDK and survives relaunches.
public final class SupabaseBackend: Sendable {
    public let config: SupabaseConfig
    public let client: SupabaseClient

    public init(config: SupabaseConfig) {
        self.config = config
        self.client = SupabaseClient(
            supabaseURL: config.url,
            supabaseKey: config.anonKey,
            options: SupabaseClientOptions(auth: .init(emitLocalSessionAsInitialSession: true))
        )
    }

    public var restURL: URL { config.url.appending(path: "rest/v1") }
    public var authURL: URL { config.url.appending(path: "auth/v1") }
    public var storageURL: URL { config.url.appending(path: "storage/v1") }

    /// Sign-in for this backend.
    public var authProvider: some AuthProvider { SupabaseAuthProvider(client: client) }

    /// Sync for the signed-in user.
    public func syncRemote(userID: UUID) -> some SyncRemote {
        SupabaseSyncRemote(client: client, userID: userID)
    }
}

/// `SyncRemote` over PostgREST and Storage.
struct SupabaseSyncRemote: SyncRemote {
    let client: SupabaseClient
    let userID: UUID

    /// The row as PostgREST reads and writes it. Timestamps travel as
    /// strings so the cursor keeps Postgres' microseconds.
    private struct Wire: Codable {
        var id: UUID
        var modified_at: String
        var deleted: Bool
        var payload: AnyJSON
        var updated_at: String?
    }

    func push(_ rows: [SyncRow], to table: SyncTable) async throws {
        guard !rows.isEmpty else { return }
        let wire = try rows.map { row in
            Wire(
                id: row.id,
                modified_at: SyncCoding.format(row.modifiedAt),
                deleted: row.deleted,
                payload: try JSONDecoder().decode(AnyJSON.self, from: row.payload)
            )
        }
        _ = try await missingTableMapped {
            try await client.from(table.rawValue)
                .upsert(wire, onConflict: "id", returning: .minimal)
                .execute()
        }
    }

    func pull(_ table: SyncTable, after cursor: String?, limit: Int) async throws -> [SyncRow] {
        var query = client.from(table.rawValue).select("id,modified_at,deleted,payload,updated_at")
        if let cursor { query = query.gt("updated_at", value: Self.urlSafe(cursor)) }
        let page = query
        let wire: [Wire] = try await missingTableMapped {
            try await page
                .order("updated_at", ascending: true)
                .limit(limit)
                .execute()
                .value
        }
        return try wire.map { row in
            guard let modified = SyncCoding.parse(row.modified_at) else {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Bad modified_at \(row.modified_at)"))
            }
            return SyncRow(
                id: row.id,
                modifiedAt: modified,
                deleted: row.deleted,
                payload: try JSONEncoder().encode(row.payload),
                serverUpdatedAt: row.updated_at
            )
        }
    }

    /// PostgREST's and Postgres' own codes for a table that isn't there.
    private func missingTableMapped<Value>(_ work: () async throws -> Value) async throws -> Value {
        do {
            return try await work()
        } catch let error as PostgrestError where error.code == "PGRST205" || error.code == "42P01" {
            throw SyncRemoteError.missingTable
        }
    }

    func upload(_ data: Data, bucket: SyncBucket, path: String, contentType: String) async throws {
        _ = try await client.storage.from(bucket.rawValue)
            .upload(objectPath(path), data: data, options: FileOptions(contentType: contentType, upsert: true))
    }

    func download(bucket: SyncBucket, path: String) async throws -> Data {
        do {
            return try await client.storage.from(bucket.rawValue).download(path: objectPath(path))
        } catch let error as StorageError where error.statusCode == "404" || error.message.localizedCaseInsensitiveContains("not found") {
            throw SyncRemoteError.notFound
        }
    }

    /// Postgres writes UTC as "+00:00", and a "+" in a query string reads as
    /// a space. "Z" means the same and keeps the microseconds.
    static func urlSafe(_ timestamp: String) -> String {
        for suffix in ["+00:00", "+0000", "+00"] where timestamp.hasSuffix(suffix) {
            return String(timestamp.dropLast(suffix.count)) + "Z"
        }
        return timestamp
    }

    /// Files live in a folder named by the user id (enforced by RLS).
    private func objectPath(_ path: String) -> String {
        "\(userID.uuidString.lowercased())/\(path)"
    }
}
