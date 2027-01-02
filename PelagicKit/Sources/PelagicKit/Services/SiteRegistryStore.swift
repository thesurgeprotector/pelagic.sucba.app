import Foundation
import Observation

/// Divers' published sites on the server (`public.community_sites`).
/// `SupabaseCommunitySites` in the app; stubs in tests.
public protocol CommunitySitesRemote: Sendable {
    /// Changes whenever the published list does, so an unchanged list is
    /// never downloaded again.
    func stamp() async throws -> String
    /// Rows ordered by id, from `offset`, as JSON (see `CommunitySites`).
    func page(offset: Int, limit: Int) async throws -> Data
}

/// Reads `community_sites` rows.
public enum CommunitySites {
    /// - Returns: the sites this app can read, and how many rows came. A row
    ///   from a newer app that can't be read is skipped, not fatal.
    public static func decode(_ data: Data) throws -> (sites: [RegistrySite], rows: Int) {
        let rows = try JSONDecoder().decode([Lossy<Row>].self, from: data)
        return (rows.compactMap { $0.value?.site }, rows.count)
    }

    private struct Row: Decodable {
        var site: RegistrySite

        enum CodingKeys: String, CodingKey {
            case id, name, area, state, latitude, longitude, pin, types, sources, details, credit, media
            case countryCode = "country_code"
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            site = RegistrySite(
                id: try c.decode(UUID.self, forKey: .id),
                name: try c.decode(String.self, forKey: .name),
                area: try c.decodeIfPresent(String.self, forKey: .area) ?? "",
                state: try c.decodeIfPresent(String.self, forKey: .state) ?? "",
                countryCode: try c.decode(String.self, forKey: .countryCode),
                latitude: try c.decode(Double.self, forKey: .latitude),
                longitude: try c.decode(Double.self, forKey: .longitude),
                pin: (try? c.decode(PinPrecision.self, forKey: .pin)) ?? .site,
                types: (try c.decodeIfPresent([String].self, forKey: .types) ?? []).compactMap(SiteType.init(rawValue:)),
                sources: try c.decodeIfPresent([String].self, forKey: .sources) ?? [],
                details: try? c.decodeIfPresent(SiteDetails.self, forKey: .details),
                credit: try c.decodeIfPresent(SiteCredit.self, forKey: .credit) ?? .anonymous,
                media: (try? c.decodeMedia(forKey: .media)) ?? []
            )
        }
    }
}

/// An array element that reads as nil instead of failing the whole array.
struct Lossy<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
}

/// The dive site registry the app shows: the sites bundled with the app plus
/// divers' published sites, which are downloaded and kept on the device, so
/// they work with no signal too. Signing in is not needed.
@MainActor
@Observable
public final class SiteRegistryStore {
    /// What the last download left on the device.
    struct Cache: Codable {
        var stamp: String
        var sites: [RegistrySite]
    }

    nonisolated static let pageSize = 500
    /// How often opening the app asks the server for changes.
    static let checkEvery: TimeInterval = 3600

    /// Nil until downloaded sites are read, so launch doesn't wait for the
    /// bundled list to load.
    private var merged: DiveSiteRegistry?
    public var registry: DiveSiteRegistry { merged ?? base() }

    private let base: @Sendable () -> DiveSiteRegistry
    private let remote: (any CommunitySitesRemote)?
    private let cacheURL: URL?
    private var stamp: String?
    private var revision = 0
    private var lastCheck: Date?
    private var loadedCache = false
    private var refreshing = false

    /// - Parameters:
    ///   - remote: nil when there is no backend; the bundled list is used.
    ///   - cacheURL: where downloaded sites are kept; nil keeps them in memory.
    public init(remote: (any CommunitySitesRemote)?, cacheURL: URL? = nil, base: @escaping @Sendable () -> DiveSiteRegistry = { .bundled }) {
        self.remote = remote
        self.cacheURL = cacheURL
        self.base = base
    }

    public static func defaultCacheURL() -> URL? {
        guard let folder = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        return folder.appending(path: "Sites", directoryHint: .isDirectory).appending(path: "community.json")
    }

    /// Reads the saved sites, then downloads the list if it changed. With no
    /// signal or a server error the saved sites stay.
    /// - Parameter force: ask the server even if it was asked recently.
    public func refresh(force: Bool = false, now: Date = .now) async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        await loadCache()
        guard let remote else { return }
        if !force, let lastCheck, now.timeIntervalSince(lastCheck) < Self.checkEvery { return }
        do {
            let latest = try await remote.stamp()
            if latest != stamp {
                let sites = try await Self.download(remote)
                await show(sites)
                stamp = latest
                await save(Cache(stamp: latest, sites: sites))
            }
            lastCheck = now
        } catch {
            // Keep what is here; the next opening tries again.
        }
    }

    private nonisolated static func download(_ remote: any CommunitySitesRemote) async throws -> [RegistrySite] {
        var sites: [RegistrySite] = []
        var offset = 0
        while true {
            let page = try CommunitySites.decode(try await remote.page(offset: offset, limit: pageSize))
            sites += page.sites
            offset += page.rows
            if page.rows < pageSize { return sites }
        }
    }

    private func loadCache() async {
        guard !loadedCache else { return }
        loadedCache = true
        guard let cacheURL else { return }
        let cache = await Task.detached {
            (try? Data(contentsOf: cacheURL)).flatMap { try? JSONDecoder().decode(Cache.self, from: $0) }
        }.value
        guard let cache else { return }
        await show(cache.sites)
        stamp = cache.stamp
    }

    private func save(_ cache: Cache) async {
        guard let cacheURL else { return }
        await Task.detached {
            try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? JSONEncoder().encode(cache).write(to: cacheURL, options: .atomic)
        }.value
    }

    private func show(_ sites: [RegistrySite]) async {
        revision += 1
        let base = base, revision = revision
        merged = await Task.detached { base().adding(sites, revision: revision) }.value
    }
}
