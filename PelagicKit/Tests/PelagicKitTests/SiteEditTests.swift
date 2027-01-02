import Foundation
import Testing
@testable import PelagicKit

/// An edits server that answers from memory.
actor StubSiteEditsRemote: SiteEditsRemote {
    var edits: [SiteEdit]
    var failure: (any Error)?
    private(set) var answers: [String] = []

    init(_ edits: [SiteEdit] = SiteEdit.samples) { self.edits = edits }

    func fail(with error: (any Error)?) { failure = error }
    func mine() async throws -> [SiteEdit] {
        if let failure, !(failure is ReviewError) { throw failure }
        return edits
    }
    func answer(_ edit: UUID, accept: Bool, note: String?) async throws {
        if let failure { throw failure }
        answers.append("\(accept) \(note ?? "-")")
    }
}

/// Editing a submission during review, and the diver's answer. Placeholder
/// sites only.
@MainActor
struct SiteEditTests {
    let account = Account(id: UUID())
    let site = DiverSite.samples[1]

    // MARK: What changed

    @Test func listsWhatChanged() throws {
        var edited = site.fields
        #expect(SiteChange.changes(from: site.fields, to: edited, units: .metric).isEmpty)
        let pin = try #require(edited.location.coordinate)
        edited.name = "Sample Wall, North End (placeholder)"
        edited.location.coordinate = Coordinate(latitude: pin.latitude + 0.01, longitude: pin.longitude)
        edited.details.access = [.shore, .boat]
        edited.details.level = nil
        edited.details.hazards = ["Placeholder boats within 10 m"]
        edited.details.depthMaxMeters = 30

        let changes = SiteChange.changes(from: site.fields, to: edited, units: .imperial)
        #expect(changes.map(\.field) == [.name, .pin, .access, .level, .deepest, .hazards])
        #expect(changes[0].before == site.name && changes[0].after == edited.name)
        let moved = try #require(changes[1].movedMeters)
        #expect(abs(moved - 1_112) < 2)
        #expect(changes[3].after == nil)
        #expect(changes[4].before == "91.9 ft" && changes[4].after == "98.4 ft")
        #expect(changes[5].before == nil && changes[5].after == "Placeholder boats within 33 ft")
    }

    @Test func theOrderOfChoicesIsNotAChange() {
        var edited = site.fields
        edited.types.reverse()
        #expect(SiteChange.changes(from: site.fields, to: edited, units: .metric).isEmpty)
    }

    @Test func addingTheCountryShows() {
        var old = site
        old.location.countryCode = nil
        var new = old
        new.fillCountryCode()
        #expect(new.location.countryCode == "PH")
        let changes = SiteChange.changes(from: old.fields, to: new.fields, units: .metric)
        #expect(changes == [SiteChange(field: .country, before: "Philippines", after: "🇵🇭 Philippines")])
    }

    @Test func fieldsReadNullsAndUnknownTypes() throws {
        let json = #"{"name":"Sample Reef (placeholder)","location":null,"types":["reef","from_the_future"],"details":null}"#
        let fields = try SyncCoding.decoder.decode(SiteFields.self, from: Data(json.utf8))
        #expect(fields == SiteFields(name: "Sample Reef (placeholder)", types: [.reef]))
        var copy = site
        copy.fields = fields
        #expect(copy.name == fields.name && copy.media == site.media && copy.submission == site.submission)
    }

    @Test func readsServerRows() throws {
        let rows = """
        [{"id":"60000000-0000-0000-0000-000000000001","site_id":"20000000-0000-0000-0000-000000000001","status":"settled","note":"Wrong pin","outcome":"restored",
          "created_at":"2027-01-02T09:00:00.123456+00:00","answer_by":"2027-01-16T09:00:00.123456+00:00",
          "original":{"name":"Sample Wall (placeholder)","location":{"siteName":"","region":"","operatorName":"","coordinate":{"latitude":9.5,"longitude":123.25}},"types":["wall"],"details":{}},
          "edited":{"name":"Sample Wall 2 (placeholder)","location":{"siteName":"","region":"","operatorName":"","countryCode":"PH","coordinate":{"latitude":9.5,"longitude":123.25}},"types":["wall"],"details":{}}},
         {"id":"60000000-0000-0000-0000-000000000002","status":"from_the_future"}]
        """
        let read = try SiteEdit.decode(Data(rows.utf8))
        let edit = try #require(read.edits.first)
        #expect(read.edits.count == 1 && read.unreadable == 1)
        #expect(edit.status == .settled && edit.outcome == .restored && edit.note == "Wrong pin")
        #expect(edit.answerBy.timeIntervalSince(edit.createdAt) == 14 * 86_400)
        #expect(!edit.canRestore) // The diver sent it without a country.
        #expect(SiteEdit.samples[0].canRestore)
    }

    // MARK: The reviewer

    @Test func editsArePublishedWithTheSite() async throws {
        let remote = StubReviewRemote()
        let reviews = SubmissionReviews(remote: remote)
        await reviews.accountChanged(account)
        let submission = try #require(reviews.queue.sites.first)
        var fields = submission.site.fields
        fields.name = "Sample Drop-off (placeholder)"
        reviews.setDraft(fields, for: submission)
        #expect(reviews.draft(for: submission) == fields)

        // Another version of the site starts without them.
        var newer = submission
        newer.version = "2"
        #expect(reviews.draft(for: newer) == nil)
        // Undone by hand: nothing to send.
        reviews.setDraft(submission.site.fields, for: submission)
        #expect(reviews.draft(for: submission) == nil)

        reviews.setDraft(fields, for: submission)
        #expect(await reviews.decide(submission, approve: true))
        #expect(await remote.decisions == ["site 1 true - as Sample Drop-off (placeholder)"])
        #expect(reviews.draft(for: submission) == nil)
    }

    @Test func decliningSendsNoEdits() async throws {
        let remote = StubReviewRemote()
        let reviews = SubmissionReviews(remote: remote)
        await reviews.accountChanged(account)
        let submission = try #require(reviews.queue.sites.first)
        reviews.setDraft(SiteFields(name: "Sample Drop-off (placeholder)"), for: submission)
        #expect(await reviews.decide(submission, approve: false, note: "No"))
        #expect(await remote.decisions == ["site 1 false No"])
    }

    @Test func aMovedPinHasOtherNeighbours() throws {
        let submission = try #require(ReviewQueue.sample.sites.first)
        let pin = Coordinate(latitude: 20, longitude: 30)
        let near = RegistrySite(id: UUID(), name: "Near (placeholder)", countryCode: "PH", latitude: 20.01, longitude: 30)
        let far = RegistrySite(id: UUID(), name: "Far (placeholder)", countryCode: "PH", latitude: 20.1, longitude: 30)
        let itself = RegistrySite(id: submission.id, name: "Itself (placeholder)", countryCode: "PH", latitude: 20, longitude: 30)
        let registry = DiveSiteRegistry(sites: [near, far, itself])
        var fields = submission.site.fields
        fields.name = "Renamed (placeholder)"
        #expect(submission.edited(fields, registry: registry).nearby == submission.nearby)
        fields.location.coordinate = pin
        #expect(submission.edited(fields, registry: registry).nearby.map(\.id) == [near.id])
    }

    @Test func rejectedEditsComeBackOnce() async throws {
        let remote = StubReviewRemote()
        let reviews = SubmissionReviews(remote: remote)
        var published = 0
        reviews.onPublished = { published += 1 }
        await reviews.accountChanged(account)
        let edit = try #require(reviews.newEdits.first)
        reviews.markAlerted()
        #expect(reviews.newEdits.isEmpty && reviews.queue.edits == [edit])

        #expect(await reviews.settle(edit, .kept, fields: edit.edited))
        #expect(reviews.queue.edits.isEmpty && published == 0)
        await reviews.reload()
        #expect(await reviews.settle(edit, .restored))
        await reviews.reload()
        #expect(await reviews.settle(edit, .changed, fields: edit.original))
        #expect(await remote.decisions == ["edit kept -", "edit restored -", "edit changed \(edit.original.name)"])
        #expect(published == 2)
    }

    // MARK: The diver

    @Test func theDiverIsAlertedOnceAndAnswers() async throws {
        let remote = StubSiteEditsRemote()
        let store = SiteEditsStore(remote: remote)
        var accepted = 0
        store.onAccepted = { accepted += 1 }
        #expect(store.new.isEmpty)
        await store.accountChanged(account)
        #expect(store.state == .loaded && store.waiting.count == 1 && store.answered.count == 3)
        let edit = try #require(store.new.first)
        store.markAlerted()
        #expect(store.new.isEmpty && store.waiting == [edit])

        #expect(await store.answer(edit, accept: false, note: "Wrong pin"))
        #expect(store.waiting.isEmpty && store.edits[0].status == .rejected && store.edits[0].note == "Wrong pin" && accepted == 0)
        await store.reload()
        #expect(await store.answer(edit, accept: true, note: "ignored"))
        #expect(await remote.answers == ["false Wrong pin", "true -"])
        #expect(store.edits[0].status == .accepted && accepted == 1)

        await store.accountChanged(nil)
        #expect(store.edits.isEmpty && store.state == .loading)
    }

    @Test func aLateAnswerReloads() async throws {
        let remote = StubSiteEditsRemote()
        let store = SiteEditsStore(remote: remote)
        await store.accountChanged(account)
        let edit = try #require(store.waiting.first)
        #expect(edit.needsAnswer(at: edit.answerBy.addingTimeInterval(-1)) && !edit.needsAnswer(at: edit.answerBy))
        await remote.fail(with: ReviewError.changed)
        #expect(await !store.answer(edit, accept: true))
        #expect(store.answerError == "This was already answered, or its 14 days are over.")

        await remote.fail(with: URLError(.notConnectedToInternet))
        await store.reload()
        #expect(store.edits == SiteEdit.samples && store.state == .failed("No connection. Try again when you're online."))
    }

    @Test func theBadgeAddsUpWhatWaits() async {
        let edits = SiteEditsStore(remote: StubSiteEditsRemote())
        let diver = SubmissionReviews(remote: StubReviewRemote(reviewer: false))
        #expect(AppBadge.count(reviews: diver, edits: edits) == nil)
        await edits.accountChanged(account)
        #expect(AppBadge.count(reviews: diver, edits: edits) == nil) // Maybe a reviewer: not known yet.
        await diver.accountChanged(account)
        #expect(AppBadge.count(reviews: diver, edits: edits) == 1)

        let reviewer = SubmissionReviews(remote: StubReviewRemote())
        await reviewer.accountChanged(account)
        #expect(AppBadge.count(reviews: reviewer, edits: edits) == 1 + ReviewQueue.sample.sites.count + ReviewQueue.sample.edits.count)
    }
}
