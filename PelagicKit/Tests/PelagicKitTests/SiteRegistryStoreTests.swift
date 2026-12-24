import Foundation
import Testing
@testable import PelagicKit

/// Serves published sites from memory.
actor StubCommunitySites: CommunitySitesRemote {
    var rows: [String]
    var version = "1"
    var offline = false
    private(set) var pagesServed = 0

    init(rows: [String]) { self.rows = rows }

    func publish(_ rows: [String], version: String) { self.rows = rows; self.version = version }
    func setOffline(_ value: Bool) { offline = value }

    func stamp() async throws -> String {
        if offline { throw URLError(.notConnectedToInternet) }
        return version
    }
    func page(offset: Int, limit: Int) async throws -> Data {
        pagesServed += 1
        return Data("[\(rows.dropFirst(offset).prefix(limit).joined(separator: ","))]".utf8)
    }
}

/// Divers' published sites reaching everyone's list. Placeholder sites only.
@MainActor
struct SiteRegistryStoreTests {
    nonisolated static let curated = RegistrySite(id: UUID(), name: "Sample Wreck (placeholder)", countryCode: "PH", latitude: 9, longitude: 123, lists: ["top100"])
    nonisolated static let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// A `community_sites` row as the server sends it.
    nonisolated static func row(_ id: UUID = UUID(), name: String = "Sample Wall (placeholder)") -> String {
        """
        {"id":"\(id.uuidString.lowercased())","name":"\(name)","area":"Sample Island","state":"Bohol","country_code":"PH",
         "latitude":9.5,"longitude":123.25,"pin":"site","types":["wall","from_a_newer_app"],"sources":["pelagic:diver/2026-12-24"],
         "details":{"summary":"Placeholder wall.","depthMaxMeters":30},"credit":{"name":"Diver A"}}
        """
    }

    func store(_ remote: StubCommunitySites?, cache: URL? = nil) -> SiteRegistryStore {
        SiteRegistryStore(remote: remote, cacheURL: cache) { DiveSiteRegistry(sites: [Self.curated]) }
    }

    func cacheURL() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "Sites-\(UUID().uuidString)/community.json")
    }

    @Test func readsServerRows() throws {
        let id = UUID()
        let broken = #"{"id":"not a uuid","name":"Broken (placeholder)"}"#
        let page = try CommunitySites.decode(Data("[\(Self.row(id)),\(broken)]".utf8))
        #expect(page.rows == 2) // Paging counts every row, readable or not.
        let site = try #require(page.sites.first)
        #expect(page.sites.count == 1)
        #expect(site.id == id && site.area == "Sample Island" && site.state == "Bohol" && site.countryCode == "PH")
        #expect(site.types == [.wall]) // A type from a newer app is dropped.
        #expect(site.credit == .name("Diver A") && site.pinSource == .diver && site.pin == .site)
        #expect(site.details?.depthMaxMeters == 30)
    }

    @Test func publishedSitesJoinTheBundledOnes() async throws {
        let id = UUID()
        let store = store(StubCommunitySites(rows: [Self.row(id)]))
        #expect(store.registry.sites == [Self.curated])
        await store.refresh(now: Self.start)
        #expect(store.registry.sites.map(\.name) == ["Sample Wreck (placeholder)", "Sample Wall (placeholder)"])
        #expect(store.registry.site(id: id) != nil)
        #expect(store.registry.submittedSites.map(\.id) == [id])
        #expect(!store.registry.searchSites("sample wall").isEmpty)
    }

    @Test func savedSitesWorkWithNoSignal() async {
        let url = cacheURL()
        let remote = StubCommunitySites(rows: [Self.row()])
        await store(remote, cache: url).refresh(now: Self.start)
        await remote.setOffline(true)
        let reopened = store(remote, cache: url)
        await reopened.refresh(now: Self.start)
        #expect(reopened.registry.sites.count == 2)
    }

    @Test func downloadsOnlyWhenTheListChanged() async {
        let url = cacheURL()
        let remote = StubCommunitySites(rows: [Self.row()])
        let first = store(remote, cache: url)
        await first.refresh(now: Self.start)
        await first.refresh(now: Self.start + 7200)
        let reopened = store(remote, cache: url)
        await reopened.refresh(now: Self.start + 9000)
        #expect(await remote.pagesServed == 1)

        // Within the hour nothing is asked, unless forced (after publishing).
        await remote.publish([Self.row(), Self.row()], version: "2")
        await reopened.refresh(now: Self.start + 9060)
        #expect(reopened.registry.submittedSites.count == 1)
        let before = reopened.registry.revision
        await reopened.refresh(force: true, now: Self.start + 9060)
        #expect(reopened.registry.submittedSites.count == 2)
        #expect(reopened.registry.revision > before)
    }

    @Test func aSiteTakenDownDisappears() async {
        let remote = StubCommunitySites(rows: [Self.row()])
        let store = store(remote)
        await store.refresh(now: Self.start)
        await remote.publish([], version: "3")
        await store.refresh(force: true, now: Self.start)
        #expect(store.registry.sites == [Self.curated])
    }

    @Test func longListsComeInPages() async {
        let rows = (0..<(SiteRegistryStore.pageSize + 3)).map { Self.row(name: "Sample \($0) (placeholder)") }
        let remote = StubCommunitySites(rows: rows)
        let store = store(remote)
        await store.refresh(now: Self.start)
        #expect(store.registry.submittedSites.count == rows.count)
        #expect(await remote.pagesServed == 2)
    }

    @Test func aBundledSiteIsNeverReplaced() async {
        let store = store(StubCommunitySites(rows: [Self.row(Self.curated.id)]))
        await store.refresh(now: Self.start)
        #expect(store.registry.sites == [Self.curated])
    }

    @Test func noBackendShowsTheBundledList() async {
        let store = store(nil)
        await store.refresh(now: Self.start)
        #expect(store.registry.sites == [Self.curated])
    }

    @Test func submittedSitesHaveTheirOwnMapToggle() {
        let submitted = RegistrySite(id: UUID(), name: "Sample Wall (placeholder)", countryCode: "PH", latitude: 9, longitude: 123, credit: .anonymous)
        let registry = DiveSiteRegistry(sites: [Self.curated, submitted])
        var layers = MapLayers()
        #expect(layers.sites(from: registry) == [Self.curated, submitted]) // Shown to start with.
        layers.setSiteList(MapLayers.submittedSitesID, shown: false)
        #expect(layers.sites(from: registry) == [Self.curated])
    }
}
