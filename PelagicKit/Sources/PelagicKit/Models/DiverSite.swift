import Foundation

/// How a published site credits the diver who submitted it (Serge,
/// 2026-12-12): their name, or "a <app> user". Stored in the diver's
/// submission and copied to the public site (`dive_sites.credit`) when the
/// team publishes it.
///
/// JSON: `{"name": "Serge"}` or `{"anonymous": true}`, the same in the app,
/// the database and any other platform.
public enum SiteCredit: Codable, Sendable, Equatable, Hashable {
    /// Credited by name, as the diver's profile name read when they submitted.
    case name(String)
    /// "Submitted by a <app> user".
    case anonymous

    /// "Submitted by Serge" or "Submitted by a Pelagic user". `appName` is
    /// the display name (`Brand.appName` in the app); "an" goes before a vowel.
    public func byline(appName: String) -> String {
        switch self {
        case .name(let name):
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return String(localized: "Submitted by \(trimmed)") }
            return Self.anonymous.byline(appName: appName)
        case .anonymous:
            return String(localized: "Submitted by \(Self.article(before: appName)) \(appName) user")
        }
    }

    /// "a" or "an" for English copy. Goes by the first letter, which is right
    /// for any plain brand name ("an Abyss user", "a Pelagic user").
    public static func article(before word: String) -> String {
        guard let first = word.trimmingCharacters(in: .whitespaces).lowercased().first else { return "a" }
        return "aeiou".contains(first) ? "an" : "a"
    }

    private enum CodingKeys: String, CodingKey { case name, anonymous }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let name = try c.decodeIfPresent(String.self, forKey: .name),
           !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self = .name(name)
        } else {
            self = .anonymous
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .name(let name): try c.encode(name, forKey: .name)
        case .anonymous: try c.encode(true, forKey: .anonymous)
        }
    }
}

/// Where a submitted site stands. Only the team's review (on the server)
/// moves it past `pending`.
public enum SubmissionStatus: String, Codable, Sendable, CaseIterable {
    /// Sent, waiting for the team. Also the state before the first sync.
    case pending
    /// Published: every diver can find it in the dive site list.
    case approved
    /// Not published; `SiteReview.note` says why. The diver can edit and resubmit.
    case rejected
}

/// The team's decision, written by the server (`review_site_submission`),
/// never by the app.
public struct SiteReview: Codable, Sendable, Equatable, Hashable {
    public var status: SubmissionStatus
    /// Why it was not published, or a note on what was changed.
    public var note: String?
    public var reviewedAt: Date?
    /// The public site's id (`dive_sites.id`), once published.
    public var publishedSiteID: UUID?

    public init(status: SubmissionStatus, note: String? = nil, reviewedAt: Date? = nil, publishedSiteID: UUID? = nil) {
        self.status = status
        self.note = note
        self.reviewedAt = reviewedAt
        self.publishedSiteID = publishedSiteID
    }
}

/// A diver's request to add their site to the public dive site list.
public struct SiteSubmission: Codable, Sendable, Equatable, Hashable {
    public var credit: SiteCredit
    /// When the diver sent it (or last resubmitted it).
    public var submittedAt: Date
    /// When the diver confirmed that they own the site's photos and videos
    /// and that the app may show them. Nil: not confirmed.
    public var mediaPermissionAt: Date?
    /// Nil until the team has looked at it.
    public var review: SiteReview?

    public init(credit: SiteCredit, submittedAt: Date = .now, mediaPermissionAt: Date? = nil, review: SiteReview? = nil) {
        self.credit = credit
        self.submittedAt = submittedAt
        self.mediaPermissionAt = mediaPermissionAt
        self.review = review
    }

    public var status: SubmissionStatus { review?.status ?? .pending }
}

/// A dive site the diver added themselves (Profile > My Dive Sites). Private
/// to them unless they submit it; synced through `diver_sites`.
///
/// Uses the same detail fields as the registry's sites (`SiteDetails`), so a
/// published site looks like every other site page. Metric.
public struct DiverSite: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    /// Pin, country, state and area. `siteName` follows `name`, and
    /// `siteID` is this site's id, so dives logged here link to it (and to
    /// the public site once published, which keeps the same id).
    public var location: DiveLocation
    public var types: [SiteType]
    public var details: SiteDetails
    /// Photos and videos to show on the public page.
    public var media: [SiteMedia]
    public var createdAt: Date
    /// Nil: private. Set: sent to the team for the public list.
    public var submission: SiteSubmission?

    public init(id: UUID = UUID(), name: String = "", location: DiveLocation = DiveLocation(), types: [SiteType] = [], details: SiteDetails = SiteDetails(), media: [SiteMedia] = [], createdAt: Date = .now, submission: SiteSubmission? = nil) {
        self.id = id
        self.name = name
        self.location = location
        self.types = types
        self.details = details
        self.media = media
        self.createdAt = createdAt
        self.submission = submission
    }

    /// A new site filled from a site the diver has logged dives at.
    public init(from option: DiveSiteOption) {
        var location = option.location
        location.operatorName = ""
        self.init(name: option.name, location: location)
        self.location.siteID = id
    }

    /// The dive location a diver gets by choosing this site for a dive.
    public var diveLocation: DiveLocation {
        var location = location
        location.siteName = name
        location.siteID = id
        location.operatorName = ""
        return location
    }

    /// Whether it is waiting for the team or already public. Edits to a
    /// published site stay on the diver's copy.
    public var isPublished: Bool { submission?.status == .approved }

    /// The public page as it would look once published, for the reviewer's
    /// preview: the same fields `review_site_submission` copies. Nil while
    /// the pin or country is missing.
    public func publicPreview(on date: Date = .now) -> RegistrySite? {
        guard let pin = location.coordinate, let country = location.countryCode, country.count == 2 else { return nil }
        return RegistrySite(
            id: id, name: name, area: location.region, state: location.stateOrRegion ?? "", countryCode: country.uppercased(),
            latitude: pin.latitude, longitude: pin.longitude, types: types,
            sources: [PinSource.diverPrefix + String(SyncCoding.format(date).prefix(10))],
            details: details, credit: submission?.credit ?? .anonymous, media: media
        )
    }

    // MARK: Submitting

    /// Shortest description a submission may have, in characters.
    public static let minDescriptionLength = 10

    /// What stops a submission from being sent (Serge, 2026-12-31): a name,
    /// a pin that gives a country and a place, the kind of dive, how to get
    /// there, a short description, and the owner's permission for any photos
    /// and videos. Depth, level, hazards and the rest are optional.
    public enum Problem: String, Sendable, Equatable, CaseIterable {
        case missingName
        case missingPin
        case missingCountry
        case missingPlace
        case missingType
        case missingAccess
        case shortDescription
        case missingMediaPermission

        public var message: String {
            switch self {
            case .missingName: String(localized: "Give the site a name.")
            case .missingPin: String(localized: "Drop a pin on the spot you dive.")
            case .missingCountry: String(localized: "Choose the country.")
            case .missingPlace: String(localized: "Add the state or the area, such as the island or bay.")
            case .missingType: String(localized: "Choose at least one kind of dive.")
            case .missingAccess: String(localized: "Choose how divers get there. You can pick more than one.")
            case .shortDescription: String(localized: "Describe the site in at least \(DiverSite.minDescriptionLength) characters.")
            case .missingMediaPermission: String(localized: "Confirm that the photos and videos are yours, or remove them.")
            }
        }
    }

    public var submissionProblems: [Problem] {
        var problems: [Problem] = []
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { problems.append(.missingName) }
        if location.coordinate == nil { problems.append(.missingPin) }
        if (location.resolvedCountry()?.code ?? location.countryCode).map({ $0.count == 2 }) != true { problems.append(.missingCountry) }
        if [location.region, location.city ?? "", location.stateOrRegion ?? ""].allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            problems.append(.missingPlace)
        }
        if types.isEmpty { problems.append(.missingType) }
        if details.access.isEmpty { problems.append(.missingAccess) }
        if (details.summary ?? "").trimmingCharacters(in: .whitespacesAndNewlines).count < Self.minDescriptionLength { problems.append(.shortDescription) }
        if !media.isEmpty, submission?.mediaPermissionAt == nil { problems.append(.missingMediaPermission) }
        return problems
    }

    public var canSubmit: Bool { submissionProblems.isEmpty }

    /// Whether the server can publish it: a name, a pin and a country. The
    /// team may publish a site sent before the other fields were required.
    public var canPublish: Bool { Set(submissionProblems).isDisjoint(with: [.missingName, .missingPin, .missingCountry]) }

    /// The diver ticks or unticks "I own these photos and videos".
    public mutating func setMediaPermission(_ given: Bool, at date: Date = .now) {
        submission?.mediaPermissionAt = given ? date : nil
    }

    /// Turns the public toggle on or off. Turning it on sends a new
    /// submission; off withdraws one the team has not published. A
    /// published site cannot be withdrawn from the app (returns false).
    /// A rejected site that is switched off and on again is resubmitted.
    @discardableResult
    public mutating func setSubmitted(_ submit: Bool, credit: SiteCredit, at date: Date = .now) -> Bool {
        if isPublished { return submit }
        if submit {
            if var current = submission, current.status == .pending {
                current.credit = credit
                submission = current
            } else {
                submission = SiteSubmission(credit: credit, submittedAt: date)
            }
        } else {
            submission = nil
        }
        return true
    }

    /// Sends a rejected site again after edits.
    public mutating func resubmit(at date: Date = .now) {
        guard let current = submission, current.status == .rejected else { return }
        submission = SiteSubmission(credit: current.credit, submittedAt: date, mediaPermissionAt: current.mediaPermissionAt)
    }

    /// Public sites close to this one, so the diver can see if it is already
    /// listed before submitting: any site within `radiusMeters`, and sites
    /// with the same name within 25 km. Nearest first.
    public func possibleDuplicates(in registry: DiveSiteRegistry, radiusMeters: Double = 500) -> [RegistrySite] {
        guard let pin = location.coordinate else {
            let key = DiveSites.key(name)
            guard !key.isEmpty else { return [] }
            return registry.sites.filter { DiveSites.key($0.name) == key }
        }
        let key = DiveSites.key(name)
        return registry.sites
            .map { ($0, DiveSites.distanceMeters(pin, $0.coordinate)) }
            .filter { entry in
                entry.1 <= radiusMeters || (!key.isEmpty && DiveSites.key(entry.0.name) == key && entry.1 <= 25_000)
            }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
    }

    // MARK: Coding

    private enum CodingKeys: String, CodingKey { case id, name, location, types, details, media, createdAt, submission }

    /// Missing keys read as empty, so rows from newer or older apps decode.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        location = try c.decodeIfPresent(DiveLocation.self, forKey: .location) ?? DiveLocation()
        // Unknown types from a newer app are dropped, not fatal.
        types = (try c.decodeIfPresent([String].self, forKey: .types) ?? []).compactMap(SiteType.init(rawValue:))
        details = try c.decodeIfPresent(SiteDetails.self, forKey: .details) ?? SiteDetails()
        media = try c.decodeMedia(forKey: .media)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .distantPast
        submission = try c.decodeIfPresent(SiteSubmission.self, forKey: .submission)
    }
}

/// The diver's own sites as a site picker source.
public struct DiverSitesSource: DiveSiteSource {
    public let sites: [DiverSite]

    public init(sites: [DiverSite]) {
        self.sites = sites.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func search(_ text: String) -> [DiveSiteOption] {
        let words = text.lowercased().split(separator: " ").map(String.init)
        return sites.filter { site in
            let haystack = "\(site.name) \(site.location.placeDescription)".lowercased()
            return words.allSatisfy { haystack.contains($0) }
        }.map(option)
    }

    public func nearest(to point: Coordinate, limit: Int, radiusMeters: Double) -> [(site: DiveSiteOption, meters: Double)] {
        sites.compactMap { site -> (DiveSiteOption, Double)? in
            guard let pin = site.location.coordinate else { return nil }
            let meters = DiveSites.distanceMeters(point, pin)
            return meters <= radiusMeters ? (option(site), meters) : nil
        }
        .sorted { $0.1 < $1.1 }
        .prefix(limit)
        .map { (site: $0.0, meters: $0.1) }
    }

    private func option(_ site: DiverSite) -> DiveSiteOption {
        DiveSiteOption(location: site.diveLocation, origin: .diverSite)
    }
}

public extension DiverSite {
    /// Placeholder sites for previews and tests, one in each state. Not real sites.
    static let samples: [DiverSite] = {
        let base = Date(timeIntervalSince1970: 1_796_000_000)
        func site(_ number: Int, _ name: String, _ lat: Double, _ lon: Double, media: [SiteMedia] = [], submission: SiteSubmission?) -> DiverSite {
            let id = UUID(uuidString: "5A3E0000-0000-4000-8000-00000000000\(number)")!
            var site = DiverSite(
                id: id,
                name: name,
                location: DiveLocation(siteName: name, siteID: id, coordinate: Coordinate(latitude: lat, longitude: lon), country: "Philippines", stateOrRegion: "Bohol", region: "Sample Island (placeholder)", countryCode: "PH"),
                types: [.reef, .wall],
                details: SiteDetails(summary: "Placeholder description of a sample site.", access: [.boat], level: .openWater, depthMinMeters: 5, depthMaxMeters: 28),
                media: media,
                createdAt: base.addingTimeInterval(Double(number) * 86_400),
                submission: submission
            )
            site.location.siteName = name
            return site
        }
        let media = [SiteMedia.Kind.photo, .photo, .video].enumerated().map { index, kind in
            SiteMedia(id: UUID(uuidString: "5A3E0000-0000-4000-8000-0000000000F\(index)")!, kind: kind, pixelWidth: 640, pixelHeight: 480,
                      durationSeconds: kind == .video ? 24 : nil, addedAt: base)
        }
        return [
            site(1, "House Reef (placeholder)", 9.51, 123.26, submission: nil),
            site(2, "Sample Wall (placeholder)", 9.50, 123.25, media: media, submission: SiteSubmission(credit: .name("Sample Diver"), submittedAt: base, mediaPermissionAt: base)),
            site(3, "Sample Pinnacle (placeholder)", 9.52, 123.27, submission: SiteSubmission(credit: .anonymous, submittedAt: base, review: SiteReview(status: .approved, reviewedAt: base.addingTimeInterval(86_400), publishedSiteID: UUID(uuidString: "5A3E0000-0000-4000-8000-000000000003")))),
            site(4, "Sample Bommie (placeholder)", 9.53, 123.28, submission: SiteSubmission(credit: .anonymous, submittedAt: base, review: SiteReview(status: .rejected, note: "Placeholder note: please move the pin onto the reef.", reviewedAt: base.addingTimeInterval(86_400)))),
        ]
    }()
}

public enum MyDiveSites {
    /// The logbook dives at one of the diver's sites: linked to it, or
    /// (for a site made from logged dives) unlinked with the same name.
    public static func dives(at site: DiverSite, in dives: [DiveLog]) -> [DiveLog] {
        let name = DiveSites.key(site.name)
        return dives.filter { dive in
            if let id = dive.location.siteID { return id == site.id }
            return !name.isEmpty && DiveSites.key(dive.location.siteName) == name
        }
    }

    /// Dives assigned to a site from My Dive Sites (Serge, 2026-12-23) take
    /// its name, pin and place, keeping their own dive shop; dives taken off
    /// it keep their place but lose the link. Returns only the dives that
    /// change, ready to save. Also carries an edited site onto its dives.
    public static func applying(_ site: DiverSite, assigned: Set<UUID>, to dives: [DiveLog]) -> [DiveLog] {
        dives.compactMap { dive in
            var copy = dive
            if assigned.contains(dive.id) {
                var location = site.diveLocation
                location.operatorName = dive.location.operatorName
                copy.location = location
            } else if dive.location.siteID == site.id {
                copy.location.siteID = nil
            }
            return copy == dive ? nil : copy
        }
    }

    /// Sites from the diver's dives that they could add to My Dive Sites:
    /// not linked to a public site, and not already one of theirs (by link
    /// or by name). Most recently dived first.
    public static func unsavedSites(dives: [DiveLog], saved: [DiverSite], registry: DiveSiteRegistry = .bundled) -> [DiveSiteOption] {
        let savedIDs = Set(saved.map(\.id))
        let savedNames = Set(saved.map { DiveSites.key($0.name) })
        return PastDiveSites(dives: dives).sites.filter { option in
            if let id = option.location.siteID, savedIDs.contains(id) || registry.site(id: id) != nil { return false }
            return !savedNames.contains(DiveSites.key(option.name))
        }
    }
}
