import Foundation

/// Entry point to the shared Supabase backend (Postgres + PostGIS, Auth,
/// Storage). Devices sync through Supabase, never iCloud, so Android and the
/// web can join later.
///
/// Stub: holds the config and the service endpoints. Real requests will go
/// through the official supabase-swift SDK once it is approved as a
/// dependency (see CLAUDE.md, "Open decisions").
public final class SupabaseBackend: Sendable {
    public let config: SupabaseConfig

    public init(config: SupabaseConfig) {
        self.config = config
    }

    public var restURL: URL { config.url.appending(path: "rest/v1") }
    public var authURL: URL { config.url.appending(path: "auth/v1") }
    public var storageURL: URL { config.url.appending(path: "storage/v1") }
}
