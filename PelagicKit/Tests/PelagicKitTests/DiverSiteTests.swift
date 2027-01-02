import Foundation
import Testing
@testable import PelagicKit

/// Divers' own sites and submitting them to the public list. Placeholder
/// sites only; nothing here is a real dive site.
struct DiverSiteTests {
    static let pin = Coordinate(latitude: 9.5, longitude: 123.25)

    static func site(name: String = "Sample Wall (placeholder)", pin: Coordinate? = pin, countryCode: String? = "PH") -> DiverSite {
        DiverSite(name: name, location: DiveLocation(coordinate: pin, country: countryCode == nil ? nil : "Philippines", region: "Sample Island (placeholder)", countryCode: countryCode),
                  types: [.wall], details: SiteDetails(summary: "Ten chars.", access: [.boat]))
    }

    // MARK: Credit

    @Test func creditShowsTheNameOrAnAppUser() {
        #expect(SiteCredit.name("Serge").byline(appName: "Pelagic") == "Submitted by Serge")
        #expect(SiteCredit.anonymous.byline(appName: "Pelagic") == "Submitted by a Pelagic user")
        #expect(SiteCredit.anonymous.byline(appName: "Abyss") == "Submitted by an Abyss user")
        // A blank name falls back to the anonymous line.
        #expect(SiteCredit.name("  ").byline(appName: "Pelagic") == "Submitted by a Pelagic user")
    }

    @Test func creditJSONIsTheSharedShape() throws {
        let named = try SyncCoding.encoder.encode(SiteCredit.name("Serge"))
        #expect(String(decoding: named, as: UTF8.self) == #"{"name":"Serge"}"#)
        let anonymous = try SyncCoding.encoder.encode(SiteCredit.anonymous)
        #expect(String(decoding: anonymous, as: UTF8.self) == #"{"anonymous":true}"#)
        #expect(try SyncCoding.decoder.decode(SiteCredit.self, from: Data(#"{"name":""}"#.utf8)) == .anonymous)
    }

    // MARK: What a submission needs

    @Test func submissionNeedsNamePinAndCountry() {
        #expect(Self.site().canSubmit)
        #expect(Self.site(name: " ").submissionProblems == [.missingName])
        #expect(Self.site(pin: nil).submissionProblems == [.missingPin])
        #expect(Self.site(countryCode: nil).submissionProblems == [.missingCountry])
    }

    @Test func submissionNeedsPlaceTypeAccessAndDescription() {
        var site = Self.site()
        site.location.region = " "
        #expect(site.submissionProblems == [.missingPlace])
        site.location.stateOrRegion = "Bohol"
        #expect(site.canSubmit)

        site.types = []
        site.details.access = []
        site.details.summary = "  Nine char  "
        #expect(site.submissionProblems == [.missingType, .missingAccess, .shortDescription])
        // The team can still publish a site sent before these were required.
        #expect(site.canPublish)
        #expect(!Self.site(pin: nil).canPublish)

        // Depth, level and hazards stay optional, and there can be several ways in.
        site = Self.site()
        site.details.access = [.shore, .boat]
        #expect(site.canSubmit && site.details.depthMaxMeters == nil && site.details.level == nil && site.details.hazards.isEmpty)
    }

    @Test func mediaNeedsTheOwnersPermission() {
        var site = Self.site()
        site.media = [SiteMedia()]
        site.setSubmitted(true, credit: .anonymous)
        #expect(site.submissionProblems == [.missingMediaPermission])
        let given = Date(timeIntervalSince1970: 1_800_000_000)
        site.setMediaPermission(true, at: given)
        #expect(site.canSubmit && site.submission?.mediaPermissionAt == given)

        // It holds when the site is sent again, and can be taken back.
        site.submission?.review = SiteReview(status: .rejected)
        site.resubmit()
        #expect(site.canSubmit)
        site.setMediaPermission(false)
        #expect(!site.canSubmit)
    }

    @Test func mediaPathsNameNoAccount() throws {
        let id = try #require(UUID(uuidString: "5A3E0000-0000-4000-8000-0000000000F1"))
        let site = try #require(UUID(uuidString: "5A3E0000-0000-4000-8000-000000000001"))
        #expect(SiteMedia(id: id).path(site: site) == "5a3e0000-0000-4000-8000-000000000001/5a3e0000-0000-4000-8000-0000000000f1.jpg")
        #expect(SiteMedia(id: id, kind: .video).path(site: site) == "5a3e0000-0000-4000-8000-000000000001/5a3e0000-0000-4000-8000-0000000000f1.mp4")
        #expect(SiteMedia(id: id, kind: .video).thumbnailPath(site: site) == "5a3e0000-0000-4000-8000-000000000001/5a3e0000-0000-4000-8000-0000000000f1-thumb.jpg")
    }

    @Test func mediaSurvivesCodingAndOddItemsAreLeftOut() throws {
        let site = DiverSite.samples[1]
        #expect(try SyncCoding.decoder.decode(DiverSite.self, from: SyncCoding.encoder.encode(site)) == site)
        let odd = #"{"id":"5A3E0000-0000-4000-8000-000000000001","media":[{"id":"5A3E0000-0000-4000-8000-0000000000F1","kind":"photo"},{"id":"5A3E0000-0000-4000-8000-0000000000F2","kind":"hologram"},3]}"#
        #expect(try SyncCoding.decoder.decode(DiverSite.self, from: Data(odd.utf8)).media.count == 1)
    }

    // MARK: The toggle

    @Test func toggleSendsAndWithdraws() {
        var site = Self.site()
        let sent = Date(timeIntervalSince1970: 1_800_000_000)
        site.setSubmitted(true, credit: .name("Serge"), at: sent)
        #expect(site.submission == SiteSubmission(credit: .name("Serge"), submittedAt: sent))
        #expect(site.submission?.status == .pending)

        // Changing the credit while pending keeps the same submission.
        site.setSubmitted(true, credit: .anonymous, at: sent.addingTimeInterval(60))
        #expect(site.submission?.credit == .anonymous)
        #expect(site.submission?.submittedAt == sent)

        site.setSubmitted(false, credit: .anonymous)
        #expect(site.submission == nil)
    }

    @Test func publishedSitesCannotBeWithdrawn() {
        var site = Self.site()
        site.submission = SiteSubmission(credit: .name("Serge"), review: SiteReview(status: .approved, publishedSiteID: site.id))
        #expect(site.isPublished)
        #expect(site.setSubmitted(false, credit: .anonymous) == false)
        #expect(site.submission?.credit == .name("Serge"))
    }

    @Test func declinedSitesCanBeResubmitted() {
        var site = Self.site()
        let first = Date(timeIntervalSince1970: 1_800_000_000)
        site.submission = SiteSubmission(credit: .anonymous, submittedAt: first, review: SiteReview(status: .rejected, note: "Move the pin."))
        site.resubmit(at: first.addingTimeInterval(3600))
        #expect(site.submission?.status == .pending)
        #expect(site.submission?.review == nil)
        #expect(site.submission?.credit == .anonymous)
        #expect(site.submission?.submittedAt == first.addingTimeInterval(3600))
    }

    // MARK: Already listed?

    @Test func findsListedSitesNearbyOrWithTheSameName() {
        let close = RegistrySite(id: UUID(), name: "Other Reef (placeholder)", countryCode: "PH", latitude: 9.501, longitude: 123.251)
        let sameName = RegistrySite(id: UUID(), name: "sample wall (placeholder)", countryCode: "PH", latitude: 9.6, longitude: 123.25)
        let far = RegistrySite(id: UUID(), name: "Far Reef (placeholder)", countryCode: "PH", latitude: 10.5, longitude: 123.25)
        let registry = DiveSiteRegistry(sites: [far, sameName, close])
        #expect(Self.site().possibleDuplicates(in: registry).map(\.id) == [close.id, sameName.id])
    }

    // MARK: Using the site for a dive

    @Test func divesLinkToTheSiteByItsID() {
        let site = Self.site()
        #expect(site.diveLocation.siteID == site.id)
        #expect(site.diveLocation.siteName == site.name)
        let source = DiverSitesSource(sites: [site])
        #expect(source.search("wall").map(\.location.siteID) == [site.id])
        #expect(source.search("wall").first?.origin == .diverSite)
        #expect(source.nearest(to: Self.pin, limit: 5, radiusMeters: 1_000).count == 1)
    }

    @Test func payloadFromANewerAppStillReads() throws {
        let json = #"{"id":"20000000-0000-0000-0000-000000000002","name":"Sample Wall (placeholder)","types":["wall","kelp_forest_from_the_future"],"futureField":1}"#
        let site = try SyncCoding.decoder.decode(DiverSite.self, from: Data(json.utf8))
        #expect(site.types == [.wall])
        #expect(site.submission == nil)
    }

    @Test func registrySitesReadTheCredit() throws {
        let json = #"{"id":"20000000-0000-0000-0000-000000000002","name":"Sample Wall (placeholder)","countryCode":"PH","latitude":9.5,"longitude":123.25,"credit":{"anonymous":true}}"#
        let site = try JSONDecoder().decode(RegistrySite.self, from: Data(json.utf8))
        #expect(site.credit == .anonymous)
        let curated = RegistrySite(id: UUID(), name: "Listed (placeholder)", countryCode: "PH", latitude: 0, longitude: 0)
        #expect(curated.credit == nil)
    }
}

/// Saving sites keeps the team's review, which only the server writes.
@MainActor
struct DiverSiteStoreTests {
    @Test func savesSitesAndKeepsTheServersReview() throws {
        let store = DiveStore.inMemory()
        var site = DiverSiteTests.site()
        site.setSubmitted(true, credit: .name("Serge"))
        // The app never sends a review of its own.
        site.submission?.review = SiteReview(status: .approved)
        try store.saveDiverSite(site)
        #expect(try store.diverSite(id: site.id)?.submission?.review == nil)
        #expect(try store.diverSite(id: site.id)?.location.siteID == site.id)
    }
}

struct MyDiveSitesTests {
    @Test func offersLoggedSitesThatAreNotPublicOrSaved() {
        let listed = RegistrySite(id: UUID(), name: "Listed Reef (placeholder)", countryCode: "PH", latitude: 9, longitude: 123)
        let registry = DiveSiteRegistry(sites: [listed])
        let saved = DiverSiteTests.site(name: "Saved Wall (placeholder)")
        func dive(_ name: String, siteID: UUID? = nil, daysAgo: Double) -> DiveLog {
            DiveLog(startTime: Date(timeIntervalSince1970: 1_800_000_000 - daysAgo * 86_400), location: DiveLocation(siteName: name, siteID: siteID))
        }
        let dives = [
            dive("Listed Reef (placeholder)", siteID: listed.id, daysAgo: 1),
            dive("saved wall (placeholder)", daysAgo: 2),
            dive("Somewhere New (placeholder)", daysAgo: 3),
            dive("Another Spot (placeholder)", daysAgo: 0),
        ]
        let offered = MyDiveSites.unsavedSites(dives: dives, saved: [saved], registry: registry).map(\.name)
        #expect(offered == ["Another Spot (placeholder)", "Somewhere New (placeholder)"])
    }

    // MARK: Dives at a site (Serge, 2026-12-23)

    @Test func divesAtASiteAreLinkedOrUnlinkedWithItsName() {
        let site = DiverSiteTests.site()
        let linked = DiveLog(startTime: .now, location: DiveLocation(siteName: "Other name", siteID: site.id))
        let named = DiveLog(startTime: .now, location: DiveLocation(siteName: "sample wall (placeholder)"))
        let elsewhere = DiveLog(startTime: .now, location: DiveLocation(siteName: "Sample Reef (placeholder)", siteID: UUID()))
        #expect(MyDiveSites.dives(at: site, in: [linked, named, elsewhere]).map(\.id) == [linked.id, named.id])
    }

    @Test func assigningDivesGivesThemTheSiteAndKeepsTheirShop() {
        let site = DiverSiteTests.site()
        let dive = DiveLog(startTime: .now, location: DiveLocation(siteName: "Typo Wall", operatorName: "Sample Dive Shop (placeholder)"))
        let changed = MyDiveSites.applying(site, assigned: [dive.id], to: [dive])
        #expect(changed.count == 1)
        #expect(changed[0].location.siteID == site.id)
        #expect(changed[0].location.siteName == site.name)
        #expect(changed[0].location.coordinate == DiverSiteTests.pin)
        #expect(changed[0].location.operatorName == "Sample Dive Shop (placeholder)")
        // Already matching: nothing to save.
        #expect(MyDiveSites.applying(site, assigned: [dive.id], to: changed).isEmpty)
    }

    @Test func unassignedDivesKeepTheirPlaceButLoseTheLink() {
        let site = DiverSiteTests.site()
        let dive = DiveLog(startTime: .now, location: site.diveLocation)
        let changed = MyDiveSites.applying(site, assigned: [], to: [dive])
        #expect(changed.first?.location.siteID == nil)
        #expect(changed.first?.location.siteName == site.name)
        #expect(changed.first?.location.coordinate == DiverSiteTests.pin)
    }
}
