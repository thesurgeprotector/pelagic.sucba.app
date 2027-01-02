import Foundation
import Testing
@testable import PelagicKit

/// Two devices syncing through one server. `InMemorySyncRemote` applies the
/// same last-write-wins rule as the Postgres trigger.
@MainActor
struct SyncEngineTests {
    let account = Account(id: UUID(), email: "diver@example.com")

    /// One phone: its own store, profile, photo folder and sync engine.
    struct Device {
        let dives: DiveStore
        let diver: DiverProfileStore
        let photos: PhotoStore
        let sync: SyncEngine
    }

    func device(_ remote: InMemorySyncRemote, seed: [DiveLog] = [], profile: DiverProfile? = nil) -> Device {
        let dives = DiveStore.inMemory(seed: seed)
        let diver = profile.map { DiverProfileStore.temporary($0) }
            ?? DiverProfileStore(directory: FileManager.default.temporaryDirectory.appending(path: "Diver-\(UUID().uuidString)"))
        let photos = PhotoStore(directory: FileManager.default.temporaryDirectory.appending(path: "Photos-\(UUID().uuidString)"))
        let sync = SyncEngine(dives: dives, diver: diver, photos: photos, stateURL: nil) { _ in remote }
        sync.debounce = .seconds(3600) // tests call syncNow() themselves
        sync.accountChanged(account, startSync: false)
        return Device(dives: dives, diver: diver, photos: photos, sync: sync)
    }

    /// Lets the clock move so later edits have later times.
    func tick() async throws { try await Task.sleep(for: .milliseconds(5)) }

    @Test func divesReachAnotherDevice() async throws {
        let remote = InMemorySyncRemote()
        let phone = device(remote, seed: SampleDives.all)
        await phone.sync.syncNow()
        #expect(phone.sync.status == .idle)
        #expect(await remote.tables[.dives]?.count == SampleDives.all.count)
        #expect(try phone.dives.pendingRows(.dives, userID: account.id).isEmpty)

        let tablet = device(remote)
        await tablet.sync.syncNow()
        #expect(try tablet.dives.allDives() == phone.dives.allDives())
        #expect(try tablet.dives.pendingRows(.dives, userID: account.id).isEmpty)
    }

    @Test func latestEditWins() async throws {
        let remote = InMemorySyncRemote()
        let phone = device(remote, seed: [SampleDives.morningReef])
        await phone.sync.syncNow()
        let tablet = device(remote)
        await tablet.sync.syncNow()

        var onTablet = try #require(try tablet.dives.dive(id: SampleDives.morningReef.id))
        onTablet.title = "Edited on the tablet first"
        try tablet.dives.save(onTablet)
        try await tick()
        var onPhone = try #require(try phone.dives.dive(id: SampleDives.morningReef.id))
        onPhone.title = "Edited on the phone later"
        try phone.dives.save(onPhone)

        await phone.sync.syncNow()
        await tablet.sync.syncNow() // its older edit is refused, the newer one comes down
        #expect(try tablet.dives.dive(id: SampleDives.morningReef.id)?.title == "Edited on the phone later")
        await phone.sync.syncNow()
        #expect(try phone.dives.dive(id: SampleDives.morningReef.id)?.title == "Edited on the phone later")
    }

    @Test func deletesReachAnotherDevice() async throws {
        let remote = InMemorySyncRemote()
        let phone = device(remote, seed: SampleDives.all)
        await phone.sync.syncNow()
        let tablet = device(remote)
        await tablet.sync.syncNow()

        try phone.dives.delete(id: SampleDives.nightShore.id)
        #expect(try phone.dives.pendingRows(.dives, userID: account.id).map(\.deleted) == [true])
        await phone.sync.syncNow()
        #expect(try phone.dives.pendingRows(.dives, userID: account.id).isEmpty)
        #expect(await remote.tables[.dives]?[SampleDives.nightShore.id]?.deleted == true)

        await tablet.sync.syncNow()
        #expect(try tablet.dives.dive(id: SampleDives.nightShore.id) == nil)
        #expect(try tablet.dives.allDives().count == SampleDives.all.count - 1)
    }

    @Test func offlineKeepsChangesUntilTheNextRun() async throws {
        let remote = InMemorySyncRemote()
        await remote.setFailure(URLError(.notConnectedToInternet))
        let phone = device(remote, seed: [SampleDives.morningReef])
        await phone.sync.syncNow()
        #expect(phone.sync.status == .offline)
        #expect(try phone.dives.allDives().count == 1) // logging is never blocked
        #expect(try phone.dives.pendingRows(.dives, userID: account.id).count == 1)

        await remote.setFailure(nil)
        await phone.sync.syncNow()
        #expect(phone.sync.status == .idle)
        #expect(phone.sync.lastSyncedAt != nil)
        #expect(try phone.dives.pendingRows(.dives, userID: account.id).isEmpty)
    }

    @Test func otherErrorsAreReported() async throws {
        struct ServerDown: Error {}
        let remote = InMemorySyncRemote()
        await remote.setFailure(ServerDown())
        let phone = device(remote, seed: [SampleDives.morningReef])
        await phone.sync.syncNow()
        guard case .failed = phone.sync.status else {
            Issue.record("Expected a failed status, got \(phone.sync.status)")
            return
        }
    }

    @Test func gearAndSettingsSync() async throws {
        let remote = InMemorySyncRemote()
        let phone = device(remote)
        let regulator = GearLockerItem(kind: .regulator, name: "Sample Regulator (placeholder)", addedAt: Date(timeIntervalSince1970: 1_700_000_000))
        try phone.dives.addToLocker([regulator])
        try phone.dives.setStartingNumber(101)
        await phone.sync.syncNow()

        let tablet = device(remote)
        await tablet.sync.syncNow()
        #expect(try tablet.dives.lockerItems().map(\.name) == ["Sample Regulator (placeholder)"])
        #expect(tablet.dives.startingNumber == 101)
        #expect(await remote.tables[.logbookSettings]?.keys.first == account.id)

        try tablet.dives.deleteLockerItem(id: regulator.id)
        await tablet.sync.syncNow()
        await phone.sync.syncNow()
        #expect(try phone.dives.lockerItems().isEmpty)
    }

    @Test func diverSitesAndReviewsSync() async throws {
        let remote = InMemorySyncRemote()
        let phone = device(remote)
        var site = DiverSiteTests.site()
        site.setSubmitted(true, credit: .anonymous)
        try phone.dives.saveDiverSite(site)
        await phone.sync.syncNow()
        #expect(await remote.tables[.diverSites]?.count == 1)
        #expect(try phone.dives.pendingRows(.diverSites, userID: account.id).isEmpty)

        let tablet = device(remote)
        await tablet.sync.syncNow()
        let onTablet = try #require(try tablet.dives.diverSite(id: site.id))
        #expect(onTablet.submission?.credit == .anonymous)
        #expect(onTablet.submission?.status == .pending)

        // The team publishes it: the server writes the review, newer than the phone's copy.
        var reviewed = try #require(try phone.dives.diverSite(id: site.id))
        reviewed.submission?.review = SiteReview(status: .approved, publishedSiteID: site.id)
        try await tick()
        try await remote.push([.encoding(reviewed, id: site.id, modifiedAt: .now)], to: .diverSites)
        await phone.sync.syncNow()
        #expect(try phone.dives.diverSite(id: site.id)?.isPublished == true)

        // A later edit on the phone keeps the review.
        var edited = try #require(try phone.dives.diverSite(id: site.id))
        edited.details.summary = "Placeholder summary."
        try await tick()
        try phone.dives.saveDiverSite(edited)
        #expect(try phone.dives.diverSite(id: site.id)?.isPublished == true)
        try await tick()

        try phone.dives.deleteDiverSite(id: site.id)
        await phone.sync.syncNow()
        await tablet.sync.syncNow()
        #expect(try tablet.dives.diverSites().isEmpty)
    }

    @Test func plansSyncEditAndDelete() async throws {
        let remote = InMemorySyncRemote()
        let phone = device(remote)
        var plan = DivePlan(location: DiveLocation(siteName: "Sample Reef (placeholder)"), startTime: Date(timeIntervalSince1970: 1_800_000_000), createdAt: Date(timeIntervalSince1970: 1_790_000_000))
        try phone.dives.savePlan(plan)
        await phone.sync.syncNow()
        #expect(try phone.dives.pendingRows(.divePlans, userID: account.id).isEmpty)

        let tablet = device(remote)
        await tablet.sync.syncNow()
        #expect(try tablet.dives.divePlans() == [plan])

        try await tick()
        plan.packed = ["tank"]
        try tablet.dives.savePlan(plan)
        await tablet.sync.syncNow()
        await phone.sync.syncNow()
        #expect(try phone.dives.divePlan(id: plan.id)?.packed == ["tank"])

        try await tick()
        try phone.dives.deletePlan(id: plan.id)
        await phone.sync.syncNow()
        await tablet.sync.syncNow()
        #expect(try tablet.dives.divePlans().isEmpty)
    }

    /// A server without the plans table must not hold up dives.
    @Test func divesSyncWhileTheServerHasNoPlansTable() async throws {
        let remote = InMemorySyncRemote()
        await remote.setMissingTables([.divePlans])
        let phone = device(remote, seed: [SampleDives.morningReef])
        await phone.sync.syncNow()
        #expect(phone.sync.status == .idle)

        try phone.dives.savePlan(DivePlan(startTime: Date(timeIntervalSince1970: 1_800_000_000)))
        await phone.sync.syncNow()
        #expect(await remote.tables[.dives]?.count == 1)
        guard case .failed = phone.sync.status else {
            Issue.record("Waiting plans should be reported, got \(phone.sync.status)")
            return
        }

        // Once the table exists the waiting plan goes up by itself.
        await remote.setMissingTables([])
        await phone.sync.syncNow()
        #expect(phone.sync.status == .idle)
        #expect(await remote.tables[.divePlans]?.count == 1)
    }

    @Test func profileAndPhotoSync() async throws {
        let remote = InMemorySyncRemote()
        let phone = device(remote, profile: SampleDives.diver)
        await phone.sync.syncNow()
        #expect(await remote.tables[.profiles]?.keys.first == account.id)

        let tablet = device(remote)
        await tablet.sync.syncNow()
        #expect(tablet.diver.profile == SampleDives.diver)

        try await tick()
        tablet.diver.update { $0.name = "Renamed on the tablet" }
        await tablet.sync.syncNow()
        await phone.sync.syncNow()
        #expect(phone.diver.profile.name == "Renamed on the tablet")
    }

    @Test func siteMediaGoesUpBeforeItsSite() async throws {
        let remote = InMemorySyncRemote()
        let dives = DiveStore.inMemory(seed: [SampleDives.morningReef])
        let media = SiteMediaStore(directory: FileManager.default.temporaryDirectory.appending(path: "Media-\(UUID().uuidString)"))
        let sync = SyncEngine(dives: dives, diver: .temporary(), photos: PhotoStore(directory: media.directory), siteMedia: media, stateURL: nil) { _ in remote }
        sync.debounce = .seconds(3600)
        sync.accountChanged(account, startSync: false)
        var site = DiverSite.samples[1]
        let (photo, video, missing) = (site.media[0], site.media[2], site.media[1])
        for item in [photo, video] { try media.store(file: Data("file".utf8), thumbnail: Data("thumb".utf8), for: item) }
        try dives.saveDiverSite(site)

        // The files can't be sent: the site waits for them, dives don't.
        await remote.setMissingBuckets([.siteMedia])
        await sync.syncNow()
        #expect(await remote.tables[.diverSites] == nil)
        #expect(await remote.tables[.dives]?.count == 1)
        guard case .failed = sync.status else { Issue.record("Expected a failed status"); return }

        await remote.setMissingBuckets([])
        await sync.syncNow()
        #expect(sync.status == .idle)
        #expect(await remote.tables[.diverSites]?.count == 1)
        // A file that isn't on this device doesn't hold the site back.
        let sent = Set([photo, video].flatMap { ["site-media/" + $0.path(site: site.id), "site-media/" + $0.thumbnailPath(site: site.id)] })
        #expect(await Set(remote.files.keys) == sent)
        #expect(!sent.contains("site-media/" + missing.path(site: site.id)))

        // Taken off the site: taken off the server.
        site.media.removeAll { $0.id == video.id }
        try dives.saveDiverSite(site)
        await sync.syncNow()
        #expect(await remote.files.count == 2)
        #expect(await remote.files["site-media/" + photo.path(site: site.id)] != nil)
    }

    @Test func photoFilesTravelWithTheDive() async throws {
        let remote = InMemorySyncRemote()
        let phone = device(remote)
        let photo = DivePhoto(addedAt: Date(timeIntervalSince1970: 1_700_000_000))
        try phone.photos.store(original: Data("original".utf8), thumbnail: Data("thumb".utf8), for: photo.id)
        var dive = SampleDives.morningReef
        dive.photos = [photo]
        try phone.dives.save(dive)
        await phone.sync.syncNow()

        let key = photo.id.uuidString.lowercased()
        #expect(await remote.files["dive-photos/\(key)"] == Data("original".utf8))
        #expect(await remote.files["dive-photos/\(key)-thumb.jpg"] == Data("thumb".utf8))

        let tablet = device(remote)
        await tablet.sync.syncNow()
        #expect(try Data(contentsOf: tablet.photos.imageURL(for: photo.id)) == Data("original".utf8))
        #expect(try Data(contentsOf: tablet.photos.thumbnailURL(for: photo.id)) == Data("thumb".utf8))
    }

    @Test func signingOutStopsSyncAndKeepsDives() async throws {
        let remote = InMemorySyncRemote()
        let phone = device(remote, seed: SampleDives.all)
        phone.sync.accountChanged(nil)
        #expect(phone.sync.status == .signedOut)
        await phone.sync.syncNow()
        #expect(await remote.tables[.dives] == nil)
        #expect(try phone.dives.allDives().count == SampleDives.all.count)
    }

    @Test func anotherAccountGetsEverythingOnThisDevice() async throws {
        let first = InMemorySyncRemote()
        let second = InMemorySyncRemote()
        let other = Account(id: UUID())
        let dives = DiveStore.inMemory(seed: SampleDives.all)
        let diver = DiverProfileStore.temporary(SampleDives.diver)
        let photos = PhotoStore(directory: FileManager.default.temporaryDirectory.appending(path: "Photos-\(UUID().uuidString)"))
        let accountID = account.id
        let sync = SyncEngine(dives: dives, diver: diver, photos: photos, stateURL: nil) { id in id == accountID ? first : second }
        sync.debounce = .seconds(3600)

        sync.accountChanged(account, startSync: false)
        await sync.syncNow()
        sync.accountChanged(nil)
        sync.accountChanged(other, startSync: false)
        await sync.syncNow()
        #expect(await second.tables[.dives]?.count == SampleDives.all.count)
        #expect(await second.tables[.profiles]?.keys.first == other.id)
    }

    @Test func syncOffWithoutABackend() {
        let engine = SyncEngine(dives: .inMemory(), diver: .temporary(), photos: PhotoStore(directory: FileManager.default.temporaryDirectory), stateURL: nil, makeRemote: nil)
        engine.accountChanged(account)
        #expect(engine.status == .off)
    }

    @Test func stateIsSavedBetweenLaunches() async throws {
        let remote = InMemorySyncRemote()
        let stateURL = FileManager.default.temporaryDirectory.appending(path: "SyncState-\(UUID().uuidString).json")
        let dives = DiveStore.inMemory(seed: [SampleDives.morningReef])
        let diver = DiverProfileStore.temporary()
        let photos = PhotoStore(directory: FileManager.default.temporaryDirectory)
        let sync = SyncEngine(dives: dives, diver: diver, photos: photos, stateURL: stateURL) { _ in remote }
        sync.accountChanged(account, startSync: false)
        await sync.syncNow()

        let saved = try JSONDecoder().decode(SyncState.self, from: Data(contentsOf: stateURL))
        #expect(saved.userID == account.id)
        #expect(saved.cursors["dives"] != nil)
        let relaunched = SyncEngine(dives: dives, diver: diver, photos: photos, stateURL: stateURL) { _ in remote }
        #expect(relaunched.lastSyncedAt == sync.lastSyncedAt)
    }
}
