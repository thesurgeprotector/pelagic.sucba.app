import Foundation
import Testing
@testable import PelagicKit

/// A review server that answers from memory.
actor StubReviewRemote: ReviewRemote {
    var reviewer: Bool
    var waiting: ReviewQueue
    var failure: (any Error)?
    private(set) var decisions: [String] = []

    init(reviewer: Bool = true, queue: ReviewQueue = .sample) {
        self.reviewer = reviewer
        self.waiting = queue
    }

    func fail(with error: (any Error)?) { failure = error }
    func setQueue(_ queue: ReviewQueue) { waiting = queue }

    func isReviewer() async throws -> Bool { reviewer }
    func queue() async throws -> ReviewQueue {
        if let failure, !(failure is ReviewError) { throw failure }
        return waiting
    }
    func decide(site: UUID, version: String, approve: Bool, note: String?) async throws {
        if let failure { throw failure }
        decisions.append("site \(version) \(approve) \(note ?? "-")")
    }
    func decide(species: SpeciesForReview, accept: Bool) async throws {
        if let failure { throw failure }
        decisions.append("species \(species.name) \(accept)")
    }
}

/// Reviewing submissions from the app. Placeholder sites and species only.
@MainActor
struct SubmissionReviewsTests {
    let account = Account(id: UUID())

    @Test func onlyReviewersLoadTheQueue() async {
        let diver = SubmissionReviews(remote: StubReviewRemote(reviewer: false))
        await diver.accountChanged(account)
        #expect(!diver.isReviewer && diver.queue.isEmpty)

        let reviewer = SubmissionReviews(remote: StubReviewRemote())
        await reviewer.accountChanged(account)
        #expect(reviewer.isReviewer && reviewer.queue == .sample && reviewer.state == .loaded)

        await reviewer.accountChanged(nil)
        #expect(!reviewer.isReviewer && reviewer.queue.isEmpty)
    }

    @Test func publishingSendsTheVersionAndClearsTheRow() async throws {
        let remote = StubReviewRemote()
        let reviews = SubmissionReviews(remote: remote)
        var published = 0
        reviews.onPublished = { published += 1 }
        await reviews.accountChanged(account)
        let site = try #require(reviews.queue.sites.first)
        #expect(await reviews.decide(site, approve: true))
        #expect(await remote.decisions == ["site 1 true -"])
        #expect(reviews.queue.sites.isEmpty && published == 1)
    }

    @Test func decliningSendsTheNote() async throws {
        let remote = StubReviewRemote()
        let reviews = SubmissionReviews(remote: remote)
        reviews.onPublished = { Issue.record("Nothing was published") }
        await reviews.accountChanged(account)
        #expect(await reviews.decide(try #require(reviews.queue.sites.first), approve: false, note: "Please move the pin."))
        #expect(await reviews.decide(try #require(reviews.queue.species.first), accept: false))
        #expect(await remote.decisions == ["site 1 false Please move the pin.", "species Sample fish (placeholder) false"])
        #expect(reviews.queue.isEmpty)
    }

    @Test func aChangedSubmissionReloadsInsteadOfPublishing() async throws {
        let remote = StubReviewRemote()
        let reviews = SubmissionReviews(remote: remote)
        await reviews.accountChanged(account)
        let seen = try #require(reviews.queue.sites.first)
        var edited = seen
        edited.version = "2"
        await remote.setQueue(ReviewQueue(sites: [edited]))
        await remote.fail(with: ReviewError.changed)
        #expect(await !reviews.decide(seen, approve: true))
        #expect(reviews.decisionError != nil)
        #expect(reviews.queue.sites.map(\.version) == ["2"])
    }

    @Test func offlineKeepsWhatWasLoaded() async {
        let remote = StubReviewRemote()
        let reviews = SubmissionReviews(remote: remote)
        await reviews.accountChanged(account)
        await remote.fail(with: URLError(.notConnectedToInternet))
        await reviews.reload()
        #expect(reviews.queue == .sample)
        #expect(reviews.state == .failed("No connection. Try again when you're online."))
    }

    @Test func readsServerRows() throws {
        let sites = """
        [{"id":"20000000-0000-0000-0000-000000000001","version":"2026-12-24T01:40:00.123456+00:00","submitted_at":"2026-12-20T09:00:00+00:00","republishing":true,
          "nearby":[{"id":"20000000-0000-0000-0000-000000000009","name":"Sample Reef (placeholder)","meters":556}],
          "payload":{"id":"20000000-0000-0000-0000-000000000001","name":"Sample Wall (placeholder)","types":["wall"],"details":{},"createdAt":"2026-12-20T09:00:00.000Z",
            "location":{"siteName":"Sample Wall (placeholder)","region":"","operatorName":"","countryCode":"PH","coordinate":{"latitude":9.5,"longitude":123.25}},
            "submission":{"credit":{"name":"Diver A"},"submittedAt":"2026-12-20T09:00:00.000Z","review":null}}},
         {"id":"20000000-0000-0000-0000-000000000002","version":"x","republishing":false,"nearby":[],"payload":{"name":5}}]
        """
        let species = """
        [{"dive_id":"30000000-0000-0000-0000-000000000001","sighting_id":"40000000-0000-0000-0000-000000000001","name":"Sample fish (placeholder)",
          "count":2,"note":null,"start_time":"2026-12-06T18:00:00+00:00","site_name":"Sample Cove (placeholder)","country_code":"US","latitude":33.4,"longitude":-118.4}]
        """
        let queue = try ReviewQueue.decode(sites: Data(sites.utf8), species: Data(species.utf8))
        let site = try #require(queue.sites.first)
        #expect(site.version == "2026-12-24T01:40:00.123456+00:00") // Every digit goes back.
        #expect(site.republishing && site.nearby.first?.meters == 556)
        #expect(site.site.canSubmit && site.site.submission?.status == .pending)
        #expect(queue.species.first?.coordinate == Coordinate(latitude: 33.4, longitude: -118.4))
        #expect(queue.species.first?.startTime == SyncCoding.parse("2026-12-06T18:00:00Z"))
        #expect(queue.unreadable == 1 && queue.count == 3)
    }

    @Test func previewShowsWhatPublishingCopies() throws {
        let site = DiverSite.samples[1]
        let page = try #require(site.publicPreview(on: Date(timeIntervalSince1970: 1_798_070_400)))
        #expect(page.id == site.id && page.name == site.name && page.countryCode == "PH" && page.pin == .site)
        #expect(page.credit == .name("Sample Diver") && page.sources == ["pelagic:diver/2026-12-24"])
        #expect(DiverSite(name: "Sample Reef (placeholder)").publicPreview() == nil)
    }
}
