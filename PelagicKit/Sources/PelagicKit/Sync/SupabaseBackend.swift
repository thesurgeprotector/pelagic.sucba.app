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

    /// Reviewing submissions, for whichever account is signed in.
    public var reviewRemote: some ReviewRemote { SupabaseReviewRemote(client: client) }

    /// What the team changed on the signed-in diver's submitted sites.
    public var siteEdits: some SiteEditsRemote { SupabaseSiteEdits(client: client) }

    /// The phones to notify about submissions and edits.
    public var reviewDevices: some ReviewDeviceRemote { SupabaseReviewDevices(client: client) }

    /// Divers' published sites.
    public var communitySites: some CommunitySitesRemote { SupabaseCommunitySites(client: client) }

    /// Photos and videos on site pages and submissions.
    public var siteMedia: some SiteMediaRemote { SupabaseSiteMedia(client: client) }
}

/// `ReviewRemote` over the functions in
/// `supabase/migrations/20261224000000_submission_reviews_in_app.sql`.
struct SupabaseReviewRemote: ReviewRemote {
    let client: SupabaseClient

    private struct SiteDecision: Encodable {
        var submission_id: UUID
        var approve: Bool
        /// Sent as null when there is none: the function has no default.
        var note: AnyJSON
        var seen_version: String
        /// Left out when empty.
        var excluded_media: [UUID]?
        /// Left out when there are none.
        var edits: SiteFields?
    }

    private struct EditDecision: Encodable {
        var edit_id: UUID
        var outcome: SiteEdit.Outcome
        var fields: SiteFields?
    }

    private struct SpeciesDecision: Encodable {
        var for_dive: UUID
        var for_sighting: UUID
        var seen_name: String
        var accept: Bool
    }

    func isReviewer() async throws -> Bool {
        try await mapped { try await client.rpc("is_reviewer").execute().value }
    }

    func queue() async throws -> ReviewQueue {
        try await mapped {
            let sites = try await client.rpc("pending_site_submissions").execute().data
            let species = try await client.rpc("pending_species_sightings").execute().data
            let edits = try await client.siteEdits("rejected_site_edits")
            return try ReviewQueue.decode(sites: sites, species: species, edits: edits)
        }
    }

    func decide(site: UUID, version: String, approve: Bool, note: String?, leavingOut excluded: [UUID], edits: SiteFields?) async throws {
        let decision = SiteDecision(submission_id: site, approve: approve, note: note.map(AnyJSON.string) ?? .null, seen_version: version,
                                    excluded_media: excluded.isEmpty ? nil : excluded, edits: edits)
        try await mapped { _ = try await client.rpc("decide_site_submission", params: decision).execute() }
    }

    func settle(edit: UUID, outcome: SiteEdit.Outcome, fields: SiteFields?) async throws {
        let decision = EditDecision(edit_id: edit, outcome: outcome, fields: fields)
        try await mapped { _ = try await client.rpc("settle_site_edit", params: decision).execute() }
    }

    func decide(species: SpeciesForReview, accept: Bool) async throws {
        let decision = SpeciesDecision(for_dive: species.diveID, for_sighting: species.sightingID, seen_name: species.name, accept: accept)
        try await mapped { _ = try await client.rpc("decide_species_sighting", params: decision).execute() }
    }

    private func mapped<Value>(_ work: () async throws -> Value) async throws -> Value {
        do {
            return try await work()
        } catch let error as PostgrestError where error.code == "PT409" {
            throw ReviewError.changed
        } catch let error as PostgrestError where error.code == "42501" {
            throw ReviewError.notReviewer
        }
    }
}

/// `SiteEditsRemote` over the functions in
/// `supabase/migrations/20270102100000_site_edits.sql`.
struct SupabaseSiteEdits: SiteEditsRemote {
    let client: SupabaseClient

    private struct Answer: Encodable {
        var edit_id: UUID
        var accept: Bool
        var note: String?
    }

    func mine() async throws -> [SiteEdit] {
        try SiteEdit.decode(try await client.siteEdits("my_site_edits")).edits
    }

    func answer(_ edit: UUID, accept: Bool, note: String?) async throws {
        do {
            _ = try await client.rpc("answer_site_edit", params: Answer(edit_id: edit, accept: accept, note: note)).execute()
        } catch let error as PostgrestError where error.code == "PT409" {
            throw ReviewError.changed
        }
    }
}

private extension SupabaseClient {
    /// Rows of a function that lists edits; none while the database doesn't
    /// have the function yet.
    func siteEdits(_ function: String) async throws -> Data {
        do {
            return try await rpc(function).execute().data
        } catch let error as PostgrestError where error.code == "PGRST202" {
            return Data("[]".utf8)
        }
    }
}

/// `ReviewDeviceRemote` over the functions in
/// `supabase/migrations/20270102020000_review_push.sql`.
struct SupabaseReviewDevices: ReviewDeviceRemote {
    let client: SupabaseClient

    func register(token: String, environment: PushEnvironment) async throws {
        _ = try await client.rpc("register_review_device", params: ["device_token": token, "apns_environment": environment.rawValue]).execute()
    }

    func unregister(token: String) async throws {
        _ = try await client.rpc("unregister_review_device", params: ["device_token": token]).execute()
    }
}

/// `CommunitySitesRemote` over the `community_sites` view, readable signed out.
struct SupabaseCommunitySites: CommunitySitesRemote {
    let client: SupabaseClient

    /// The number of sites and the newest change: a site that is added,
    /// edited or taken down changes one or the other.
    func stamp() async throws -> String {
        let response = try await client.from("community_sites")
            .select("updated_at", count: .exact)
            .order("updated_at", ascending: false)
            .limit(1)
            .execute()
        return "\(response.count ?? 0) \(String(decoding: response.data, as: UTF8.self))"
    }

    func page(offset: Int, limit: Int) async throws -> Data {
        try await client.from("community_sites")
            // Everything, so a server without the newest column still answers.
            .select()
            .order("id")
            .range(from: offset, to: offset + limit - 1)
            .execute()
            .data
    }
}

/// `SiteMediaRemote` over Storage, readable signed out for public sites.
struct SupabaseSiteMedia: SiteMediaRemote {
    let client: SupabaseClient

    func data(path: String) async throws -> Data {
        try await client.storage.from(SyncBucket.siteMedia.rawValue).download(path: path)
    }

    func streamingURL(path: String) async throws -> URL {
        try await client.storage.from(SyncBucket.siteMedia.rawValue).createSignedURL(path: path, expiresIn: 3600)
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
        // Site media never changes once sent: a second upload is refused,
        // which means the file is there.
        let replaces = bucket != .siteMedia
        do {
            _ = try await client.storage.from(bucket.rawValue)
                .upload(objectPath(path, in: bucket), data: data, options: FileOptions(contentType: contentType, upsert: replaces))
        } catch let error as StorageError where !replaces && (error.statusCode == "409" || error.message.localizedCaseInsensitiveContains("already exists")) {}
    }

    func remove(bucket: SyncBucket, paths: [String]) async throws {
        guard !paths.isEmpty else { return }
        _ = try await client.storage.from(bucket.rawValue).remove(paths: paths.map { objectPath($0, in: bucket) })
    }

    func download(bucket: SyncBucket, path: String) async throws -> Data {
        do {
            return try await client.storage.from(bucket.rawValue).download(path: objectPath(path, in: bucket))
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

    /// Files live in a folder named by the user id (enforced by RLS), except
    /// site media, which is filed by site so its path names no account.
    private func objectPath(_ path: String, in bucket: SyncBucket) -> String {
        bucket == .siteMedia ? path : "\(userID.uuidString.lowercased())/\(path)"
    }
}
