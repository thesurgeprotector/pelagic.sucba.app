import Foundation
import Observation

/// A submitted site as a reviewer sees it (`pending_site_submissions`).
public struct SiteForReview: Sendable, Equatable, Identifiable, Hashable {
    /// A public site within 2 km: maybe the same one.
    public struct Nearby: Codable, Sendable, Equatable, Hashable, Identifiable {
        public var id: UUID
        public var name: String
        public var meters: Double

        /// So close, or so alike in name, that it is probably the same site:
        /// the rule the diver's own warning uses (`possibleDuplicates`).
        public func isProbably(_ site: DiverSite) -> Bool {
            meters <= 500 || (!DiveSites.key(name).isEmpty && DiveSites.key(name) == DiveSites.key(site.name))
        }

        public init(id: UUID, name: String, meters: Double) {
            self.id = id
            self.name = name
            self.meters = meters
        }
    }

    public var site: DiverSite
    /// The server's version of the row, sent back with the decision so
    /// nobody publishes edits they haven't seen. Postgres text, kept as is.
    public var version: String
    /// It was published before; publishing again updates the public page.
    public var republishing: Bool
    public var nearby: [Nearby]

    public var id: UUID { site.id }

    /// Listed sites this is probably a second copy of, nearest first: the
    /// server's nearby ones, and the same name farther off in the app's list.
    /// The diver saw the same warning before sending it.
    public func possibleDuplicates(in registry: DiveSiteRegistry) -> [Nearby] {
        var found = nearby.filter { $0.isProbably(site) }
        guard let pin = site.location.coordinate else { return found }
        for listed in site.possibleDuplicates(in: registry) where listed.id != site.id && !found.contains(where: { $0.id == listed.id }) {
            found.append(Nearby(id: listed.id, name: listed.name, meters: DiveSites.distanceMeters(pin, listed.coordinate).rounded()))
        }
        return found.sorted { $0.meters < $1.meters }
    }

    /// The same submission with the reviewer's edits. A moved pin has other
    /// neighbours, found in the app's list.
    public func edited(_ fields: SiteFields, registry: DiveSiteRegistry) -> SiteForReview {
        var copy = self
        copy.site.fields = fields
        if let pin = fields.location.coordinate, pin != site.location.coordinate {
            copy.nearby = registry.sites.filter { $0.id != id }
                .map { Nearby(id: $0.id, name: $0.name, meters: DiveSites.distanceMeters(pin, $0.coordinate).rounded()) }
                .filter { $0.meters <= 2_000 }
                .sorted { $0.meters < $1.meters }
        }
        return copy
    }

    public init(site: DiverSite, version: String, republishing: Bool = false, nearby: [Nearby] = []) {
        self.site = site
        self.version = version
        self.republishing = republishing
        self.nearby = nearby
    }

    public static func == (a: Self, b: Self) -> Bool {
        a.site == b.site && a.version == b.version && a.republishing == b.republishing && a.nearby == b.nearby
    }
    public func hash(into hasher: inout Hasher) {
        hasher.combine(site.id)
        hasher.combine(version)
    }
}

/// A species name a diver typed by hand and sent for review
/// (`pending_species_sightings`).
public struct SpeciesForReview: Sendable, Equatable, Identifiable, Hashable {
    public var diveID: UUID
    public var sightingID: UUID
    public var name: String
    public var count: Int?
    public var note: String?
    public var startTime: Date?
    public var siteName: String?
    public var countryCode: String?
    public var coordinate: Coordinate?

    public struct ID: Hashable, Sendable {
        var dive: UUID
        var sighting: UUID
    }
    public var id: ID { ID(dive: diveID, sighting: sightingID) }

    public init(diveID: UUID, sightingID: UUID, name: String, count: Int? = nil, note: String? = nil, startTime: Date? = nil, siteName: String? = nil, countryCode: String? = nil, coordinate: Coordinate? = nil) {
        self.diveID = diveID
        self.sightingID = sightingID
        self.name = name
        self.count = count
        self.note = note
        self.startTime = startTime
        self.siteName = siteName
        self.countryCode = countryCode
        self.coordinate = coordinate
    }
}

/// Everything waiting for review.
public struct ReviewQueue: Sendable, Equatable {
    public var sites: [SiteForReview]
    public var species: [SpeciesForReview]
    /// Edits of ours that the diver rejected.
    public var edits: [SiteEdit]
    /// Rows this version of the app can't read.
    public var unreadable: Int

    public init(sites: [SiteForReview] = [], species: [SpeciesForReview] = [], edits: [SiteEdit] = [], unreadable: Int = 0) {
        self.sites = sites
        self.species = species
        self.edits = edits
        self.unreadable = unreadable
    }

    public var count: Int { sites.count + species.count + edits.count + unreadable }
    public var isEmpty: Bool { count == 0 }

    /// Reads the JSON rows of the queue functions.
    public static func decode(sites: Data, species: Data, edits: Data = Data("[]".utf8)) throws -> ReviewQueue {
        let siteRows = try SyncCoding.decoder.decode([Lossy<SiteRow>].self, from: sites)
        let speciesRows = try SyncCoding.decoder.decode([Lossy<SpeciesRow>].self, from: species)
        var queue = ReviewQueue()
        queue.sites = siteRows.compactMap(\.value).map {
            SiteForReview(site: $0.payload, version: $0.version, republishing: $0.republishing, nearby: $0.nearby)
        }
        queue.species = speciesRows.compactMap(\.value).map { row in
            var pin: Coordinate?
            if let latitude = row.latitude, let longitude = row.longitude { pin = Coordinate(latitude: latitude, longitude: longitude) }
            return SpeciesForReview(diveID: row.dive_id, sightingID: row.sighting_id, name: row.name, count: row.count, note: row.note,
                                    startTime: row.start_time, siteName: row.site_name, countryCode: row.country_code, coordinate: pin)
        }
        queue.unreadable = siteRows.count + speciesRows.count - queue.sites.count - queue.species.count
        let rejected = try SiteEdit.decode(edits)
        queue.edits = rejected.edits
        queue.unreadable += rejected.unreadable
        return queue
    }

    private struct SiteRow: Decodable {
        var payload: DiverSite
        var version: String
        var republishing: Bool
        var nearby: [SiteForReview.Nearby]
    }

    private struct SpeciesRow: Decodable {
        var dive_id: UUID
        var sighting_id: UUID
        var name: String
        var count: Int?
        var note: String?
        var start_time: Date?
        var site_name: String?
        var country_code: String?
        var latitude: Double?
        var longitude: Double?
    }
}

public enum ReviewError: Error, Equatable, Sendable {
    /// Edited, withdrawn or already reviewed since the queue was loaded.
    case changed
    /// The account may not review (any more).
    case notReviewer
}

/// The server side of reviewing, for the signed-in account.
public protocol ReviewRemote: Sendable {
    func isReviewer() async throws -> Bool
    func queue() async throws -> ReviewQueue
    func decide(site: UUID, version: String, approve: Bool, note: String?, leavingOut excluded: [UUID], edits: SiteFields?) async throws
    /// Decides about an edit the diver rejected. `fields` only for `.changed`.
    func settle(edit: UUID, outcome: SiteEdit.Outcome, fields: SiteFields?) async throws
    func decide(species: SpeciesForReview, accept: Bool) async throws
}

/// The team's review queue: submitted dive sites and hand-entered species.
/// Only for accounts the server lists as reviewers; the server checks every
/// call, this only decides what to show.
@MainActor
@Observable
public final class SubmissionReviews {
    public enum State: Equatable, Sendable {
        case loading
        case loaded
        /// Couldn't load; anything loaded before stays.
        case failed(String)
    }

    public private(set) var isReviewer = false
    /// The server said whether this account reviews.
    public private(set) var knowsRole = false
    public private(set) var state: State = .loading
    public private(set) var queue = ReviewQueue()
    /// A decision is being sent.
    public private(set) var isDeciding = false
    /// Why the last decision didn't go through.
    public var decisionError: String?
    /// Called after a site is published.
    public var onPublished: (() -> Void)?

    private let remote: (any ReviewRemote)?
    private var account: Account?
    /// Unsent edits to submissions, kept while the app is open.
    private var drafts: [String: SiteFields] = [:]
    private let defaults: UserDefaults?
    /// Site submissions the reviewer has been alerted to, on this device.
    private var alerted: Set<String>
    private static let alertedKey = "reviews.alertedSites"

    /// - Parameter defaults: remembers which submissions were alerted; nil
    ///   keeps it in memory.
    public init(remote: (any ReviewRemote)?, defaults: UserDefaults? = nil) {
        self.remote = remote
        self.defaults = defaults
        alerted = Set(defaults?.stringArray(forKey: Self.alertedKey) ?? [])
    }

    /// A fixed state, for previews.
    public init(previewQueue: ReviewQueue, state: State = .loaded) {
        self.remote = nil
        self.defaults = nil
        self.alerted = []
        self.isReviewer = true
        self.knowsRole = true
        self.queue = previewQueue
        self.state = state
    }

    // MARK: Alert

    /// Submitted sites the reviewer hasn't been alerted to yet, oldest first
    /// (Serge, 2026-12-31). A site that is sent again counts as new.
    public var newSites: [SiteForReview] {
        isReviewer ? queue.sites.filter { !alerted.contains(Self.alertKey($0)) } : []
    }

    /// Rejected edits the reviewer hasn't been alerted to yet.
    public var newEdits: [SiteEdit] {
        isReviewer ? queue.edits.filter { !alerted.contains(Self.alertKey($0)) } : []
    }

    /// Dive sites and rejected edits waiting, for the badge on the app's icon (Serge,
    /// 2027-01-01). Nil until this account's queue is known, so the badge the
    /// last notification set stays; signing out clears it.
    public var badgeCount: Int? {
        isReviewer && state == .loaded ? queue.sites.count + queue.edits.count : nil
    }

    /// The reviewer saw or closed the alert, or opened the queue.
    public func markAlerted() {
        // Only what is still waiting is worth remembering, once that is known.
        let waiting = Set(queue.sites.map { Self.alertKey($0) } + queue.edits.map { Self.alertKey($0) })
        let seen = state == .loaded ? waiting : alerted.union(waiting)
        guard seen != alerted else { return }
        alerted = seen
        defaults?.set(seen.sorted(), forKey: Self.alertedKey)
    }

    private static func alertKey(_ submission: SiteForReview) -> String {
        "\(submission.id.uuidString) \(submission.site.submission.map { SyncCoding.format($0.submittedAt) } ?? "")"
    }

    private static func alertKey(_ edit: SiteEdit) -> String { "edit \(edit.id.uuidString)" }

    // MARK: Edits before publishing

    /// The reviewer's changes to this version of a submission, not sent yet.
    public func draft(for submission: SiteForReview) -> SiteFields? { drafts[Self.draftKey(submission)] }

    /// Nil, or the site as it was sent, drops the changes.
    public func setDraft(_ fields: SiteFields?, for submission: SiteForReview) {
        drafts[Self.draftKey(submission)] = fields == submission.site.fields ? nil : fields
    }

    private static func draftKey(_ submission: SiteForReview) -> String { "\(submission.id.uuidString) \(submission.version)" }

    /// Follows sign-in: asks whether this account reviews, and loads the queue.
    public func accountChanged(_ account: Account?) async {
        guard remote != nil, account != self.account else { return }
        self.account = account
        isReviewer = false
        knowsRole = false
        drafts = [:]
        queue = ReviewQueue()
        state = .loading
        decisionError = nil
        await reload()
    }

    public func reload() async {
        guard let remote, let asking = account else { return }
        do {
            let reviewer = try await remote.isReviewer()
            guard account == asking else { return }
            isReviewer = reviewer
            knowsRole = true
            guard reviewer else { return }
            let latest = try await remote.queue()
            guard account == asking else { return }
            queue = latest
            state = .loaded
        } catch {
            guard account == asking, !(error is CancellationError) else { return }
            state = .failed(Self.message(for: error))
        }
    }

    /// Publishes a site, with the reviewer's edits if there are any (the diver
    /// is then asked about them), or declines it with a note its diver sees.
    /// - Parameter excluded: photos and videos to leave off the public page.
    /// - Returns: whether the decision was saved.
    @discardableResult
    public func decide(_ submission: SiteForReview, approve: Bool, note: String? = nil, leavingOut excluded: Set<UUID> = []) async -> Bool {
        let edits = approve ? draft(for: submission) : nil
        let done = await send { try await $0.decide(site: submission.id, version: submission.version, approve: approve, note: note, leavingOut: excluded.sorted { $0.uuidString < $1.uuidString }, edits: edits) }
        if done {
            setDraft(nil, for: submission)
            queue.sites.removeAll { $0.id == submission.id }
            if approve { onPublished?() }
        }
        return done
    }

    /// Decides about an edit its diver rejected: keep it, go back to the
    /// diver's version, or publish `fields` instead.
    @discardableResult
    public func settle(_ edit: SiteEdit, _ outcome: SiteEdit.Outcome, fields: SiteFields? = nil) async -> Bool {
        let done = await send { try await $0.settle(edit: edit.id, outcome: outcome, fields: outcome == .changed ? fields : nil) }
        if done {
            queue.edits.removeAll { $0.id == edit.id }
            if outcome != .kept { onPublished?() }
        }
        return done
    }

    /// Accepts or dismisses a species name.
    @discardableResult
    public func decide(_ sighting: SpeciesForReview, accept: Bool) async -> Bool {
        let done = await send { try await $0.decide(species: sighting, accept: accept) }
        if done { queue.species.removeAll { $0.id == sighting.id } }
        return done
    }

    private func send(_ work: (any ReviewRemote) async throws -> Void) async -> Bool {
        guard let remote, !isDeciding else { return false }
        isDeciding = true
        decisionError = nil
        defer { isDeciding = false }
        do {
            try await work(remote)
            return true
        } catch {
            decisionError = Self.message(for: error)
            if error is ReviewError { await reload() }
            return false
        }
    }

    static func message(for error: any Error) -> String {
        switch error {
        case ReviewError.changed:
            String(localized: "This one was changed, withdrawn or already reviewed. The list is up to date now.")
        case ReviewError.notReviewer:
            String(localized: "This account can't review submissions.")
        case is URLError:
            String(localized: "No connection. Try again when you're online.")
        default:
            error.localizedDescription
        }
    }
}

public extension ReviewQueue {
    /// Placeholder submissions for previews. Not real sites or species.
    static let sample = ReviewQueue(
        sites: DiverSite.samples.filter { $0.submission?.status == .pending }.map {
            SiteForReview(site: $0, version: "1", nearby: [.init(id: DiverSite.samples[2].id, name: "Sample Pinnacle (placeholder)", meters: 320)])
        },
        species: [
            SpeciesForReview(diveID: UUID(uuidString: "5A3E0000-0000-4000-8000-0000000000D1")!, sightingID: UUID(uuidString: "5A3E0000-0000-4000-8000-0000000000E1")!,
                             name: "Sample fish (placeholder)", count: 2, note: "Under a ledge (placeholder)", startTime: Date(timeIntervalSince1970: 1_796_000_000),
                             siteName: "Sample Cove (placeholder)", countryCode: "PH", coordinate: Coordinate(latitude: 9.5, longitude: 123.25)),
        ],
        edits: SiteEdit.samples.filter { $0.status == .rejected }
    )
}
