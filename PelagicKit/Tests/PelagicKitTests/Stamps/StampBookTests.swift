import Foundation
import Testing
@testable import PelagicKit

/// The stamp rules (docs/feature-plan.md, "Stamps"). Other platforms follow
/// these tests.
struct StampBookTests {
    static let start = ISO8601DateFormatter().date(from: "2025-01-01T15:00:00Z")!

    /// Dives one day apart, UTC, starting 2025-01-01.
    static func dives(_ count: Int, _ edit: (Int, inout DiveLog) -> Void = { _, _ in }) -> [DiveLog] {
        (0..<count).map { i in
            var dive = DiveLog(startTime: start.addingTimeInterval(Double(i) * 86_400), timeZoneIdentifier: "UTC",
                               details: DiveDetails(durationSeconds: 45 * 60, maxDepthMeters: 12))
            edit(i, &dive)
            return dive
        }
    }

    static func stamp(_ id: String, in stamps: [Stamp]) -> Stamp? { stamps.first { $0.id == id } }

    static let empty = SpeciesDatabase()
    static let noSites = DiveSiteRegistry(sites: [])

    static func book(_ dives: [DiveLog], certifications: [Certification] = [], registry: DiveSiteRegistry = noSites, species: SpeciesDatabase = empty, lists: Bool = false) -> [Stamp] {
        StampBook.stamps(dives: dives, certifications: certifications, registry: registry, species: species, includeListStamps: lists)
    }

    @Test func emptyLogbookHasOnlyLockedStamps() {
        let stamps = Self.book([])
        #expect(!stamps.isEmpty)
        #expect(stamps.allSatisfy { !$0.isEarned })
        #expect(Self.stamp("dives.1", in: stamps)?.title == "First Splash")
        #expect(Self.stamp("dives.10", in: stamps)?.progress == StampProgress(current: 0, target: 10))
    }

    @Test func diveMilestonesAreEarnedOnTheDiveThatReachesThem() {
        let dives = Self.dives(12)
        let stamps = Self.book(dives)
        #expect(Self.stamp("dives.1", in: stamps)?.diveID == dives[0].id)
        #expect(Self.stamp("dives.10", in: stamps)?.diveID == dives[9].id)
        #expect(Self.stamp("dives.10", in: stamps)?.earnedOn == dives[9].startTime)
        let next = Self.stamp("dives.25", in: stamps)
        #expect(next?.isEarned == false)
        #expect(next?.progress == StampProgress(current: 12, target: 25))
    }

    @Test func orderDoesNotDependOnInputOrder() {
        let dives = Self.dives(11)
        #expect(Self.book(dives) == Self.book(dives.reversed()))
    }

    @Test func earnedComeFirstOldestFirstThenLocked() {
        let stamps = Self.book(Self.dives(10))
        let earned = stamps.prefix { $0.isEarned }
        #expect(earned.count == stamps.filter(\.isEarned).count)
        let dates = earned.compactMap(\.earnedOn)
        #expect(dates == dates.sorted())
    }

    @Test func depthStampsUseMetricThresholds() {
        let dives = Self.dives(3) { i, dive in dive.details.maxDepthMeters = [17.9, 18, 31][i] }
        let stamps = Self.book(dives)
        #expect(Self.stamp("depth.18", in: stamps)?.diveID == dives[1].id)
        #expect(Self.stamp("depth.30", in: stamps)?.diveID == dives[2].id)
        #expect(Self.stamp("depth.40", in: stamps)?.isEarned == false)
        #expect(Self.stamp("depth.40", in: stamps)?.progress == StampProgress(current: 31, target: 40))
    }

    @Test func hoursUnderwaterAddUp() {
        // 14 dives of 45 min = 10.5 h: the 10-hour stamp lands on dive 14.
        let dives = Self.dives(14)
        let stamps = Self.book(dives)
        #expect(Self.stamp("hours.10", in: stamps)?.diveID == dives[13].id)
        #expect(Self.stamp("hours.24", in: stamps)?.isEarned == false)
        #expect(Self.stamp("time.hourDive", in: stamps)?.isEarned == false)
    }

    @Test func bottomTimeCountsWhenDurationIsMissing() {
        let dives = Self.dives(1) { _, dive in
            dive.details.durationSeconds = nil
            dive.details.bottomTimeSeconds = 3600
        }
        #expect(Self.stamp("time.hourDive", in: Self.book(dives))?.isEarned == true)
    }

    @Test func diveTypesWaterAndGas() {
        let dives = Self.dives(6) { i, dive in
            switch i {
            case 0: dive.details.diveTypes = [.night, .wreck]
            case 1: dive.details.diveTypes = [.cavern]
            case 2: dive.environment.water = .fresh
            case 3: dive.environment.bottomTemperatureCelsius = 10
            case 4: dive.environment.surfaceTemperatureCelsius = 29.5
            default: dive.gas = DiveGas(tanks: [TankUse(mix: GasMix(oxygen: 0.32))])
            }
        }
        let stamps = Self.book(dives)
        #expect(Self.stamp("light.night", in: stamps)?.diveID == dives[0].id)
        #expect(Self.stamp("type.wreck", in: stamps)?.diveID == dives[0].id)
        #expect(Self.stamp("type.cave", in: stamps)?.diveID == dives[1].id)
        #expect(Self.stamp("type.fresh", in: stamps)?.diveID == dives[2].id)
        #expect(Self.stamp("water.cold", in: stamps)?.diveID == dives[3].id)
        #expect(Self.stamp("water.warm", in: stamps)?.diveID == dives[4].id)
        #expect(Self.stamp("gas.nitrox", in: stamps)?.diveID == dives[5].id)
        #expect(Self.stamp("gas.trimix", in: stamps)?.isEarned == false)
    }

    @Test func oneCountryStampPerCountryOnItsFirstDive() {
        let dives = Self.dives(4) { i, dive in dive.location = DiveLocation(siteName: "Spot \(i)", countryCode: ["MX", "mx", "BZ", nil][i]) }
        let stamps = Self.book(dives)
        let countries = stamps.filter { $0.category == .countries }
        #expect(countries.map(\.countryCode) == ["MX", "BZ"])
        #expect(Self.stamp("country.MX", in: stamps)?.diveID == dives[0].id)
        #expect(Self.stamp("country.MX", in: stamps)?.size == .medium)
        #expect(Self.stamp("countries.5", in: stamps)?.progress == StampProgress(current: 2, target: 5))
    }

    @Test func certificationsAreBiggestAndSpecialtiesNext() {
        let core = Certification(course: TrainingCourse(agency: .padi, name: CourseCatalog.groups(for: .padi)[0].courses[0]), issuedOn: Self.start)
        let typed = Certification(course: TrainingCourse(agency: .other, agencyName: "Club", name: "Underwater Knots"))
        let stamps = Self.book([], certifications: [core, typed])
        let coreStamp = Self.stamp("cert.\(core.id.uuidString)", in: stamps)
        let specialty = Self.stamp("cert.\(typed.id.uuidString)", in: stamps)
        #expect(coreStamp?.size == .large)
        #expect(coreStamp?.isEarned == true)
        #expect(coreStamp?.earnedOn == Self.start)
        #expect(specialty?.size == .medium)
        #expect(specialty?.isEarned == true)
        #expect(specialty?.earnedOn == nil)
        #expect(Stamp.Size.allCases.allSatisfy { $0 <= (coreStamp?.size ?? .small) })
    }

    @Test func listSitesGetTheirOwnStampAndCountTowardTheList() {
        let site = RegistrySite(id: UUID(), name: "Sample Wall (placeholder)", countryCode: "PW", latitude: 7, longitude: 134, lists: ["top100"])
        let registry = DiveSiteRegistry(sites: [site], lists: [SiteList(id: "top100", title: "Top 100", shortTitle: "Top 100", url: "")])
        let dives = Self.dives(2) { _, dive in dive.location = DiveLocation(siteName: site.name, siteID: site.id, countryCode: "PW") }
        let stamps = Self.book(dives, registry: registry, lists: true)
        #expect(stamps.filter { $0.id == "site.\(site.id.uuidString)" }.count == 1)
        #expect(Self.stamp("site.\(site.id.uuidString)", in: stamps)?.diveID == dives[0].id)
        #expect(Self.stamp("list.top100.5", in: stamps)?.progress == StampProgress(current: 1, target: 5))
    }

    @Test func listStampsAreHiddenByDefault() {
        // Hidden until each list site has its own design (Serge, 2026-12-15).
        let site = RegistrySite(id: UUID(), name: "Sample Wall (placeholder)", countryCode: "PW", latitude: 7, longitude: 134, lists: ["top100"])
        let registry = DiveSiteRegistry(sites: [site], lists: [SiteList(id: "top100", title: "Top 100", shortTitle: "Top 100", url: "")])
        let dives = Self.dives(2) { _, dive in dive.location = DiveLocation(siteName: site.name, siteID: site.id, countryCode: "PW") }
        let stamps = Self.book(dives, registry: registry)
        #expect(!stamps.contains { $0.id.hasPrefix("site.") || $0.id.hasPrefix("list.") })
    }

    @Test func certificationStampsCarryTheAgency() {
        let padi = Certification(course: TrainingCourse(agency: .padi, name: "Sample Course"))
        let typed = Certification(course: TrainingCourse(agency: .other, agencyName: "Club", name: "Underwater Knots"))
        let blank = Certification(course: TrainingCourse(agency: .other, agencyName: "  ", name: "Knots"))
        let stamps = Self.book([], certifications: [padi, typed, blank])
        #expect(Self.stamp("cert.\(padi.id.uuidString)", in: stamps)?.agency == TrainingAgency.padi.shortName)
        #expect(Self.stamp("cert.\(typed.id.uuidString)", in: stamps)?.agency == "Club")
        #expect(Self.stamp("cert.\(blank.id.uuidString)", in: stamps)?.agency == nil)
    }

    @Test func placeCountsUseSergesNames() {
        let dives = Self.dives(30) { i, dive in dive.location = DiveLocation(siteName: "Reef \(i)", countryCode: ["MX", "US", "EG", "PH", "ID", "AU"][i % 6]) }
        let stamps = Self.book(dives)
        #expect(Self.stamp("countries.5", in: stamps)?.title == "Tourist")
        #expect(Self.stamp("countries.10", in: stamps)?.title == "Explorer")
        #expect(Self.stamp("countries.25", in: stamps)?.title == "Adventurer")
        #expect(Self.stamp("countries.5", in: stamps)?.isEarned == true)
        #expect(Self.stamp("sites.10", in: stamps)?.title == "Casual Diver")
        #expect(Self.stamp("sites.25", in: stamps)?.title == "Reef Roamer")
        #expect(Self.stamp("sites.50", in: stamps)?.title == "Ocean Explorer")
        // Every counted stamp in a group has its own picture.
        for prefix in ["hours.", "countries.", "sites.", "dives."] where prefix != "dives." {
            let symbols = stamps.filter { $0.id.hasPrefix(prefix) }.map(\.symbol)
            #expect(Set(symbols).count == symbols.count, "\(prefix) repeats a symbol")
        }
        #expect(stamps.filter { $0.id.hasPrefix("dives.") }.allSatisfy { $0.symbol == "pelagic.tank" })
    }

    @Test func distinctSitesByIdOrName() {
        let dives = Self.dives(12) { i, dive in dive.location = DiveLocation(siteName: i < 2 ? "Same Reef" : "Reef \(i)", countryCode: "MX") }
        let stamps = Self.book(dives)
        // 11 distinct sites: the 10th new one is dive 11.
        #expect(Self.stamp("sites.10", in: stamps)?.diveID == dives[10].id)
    }

    @Test func speciesCountsAndGroups() {
        let shark = SpeciesProfile(id: "worms:1", scientificName: "Sample shark", commonName: "Sample shark", category: "sharks", aphiaID: 1)
        let db = SpeciesDatabase(categories: [SpeciesCategory(id: "sharks", name: "Sharks", systemImage: "fish"),
                                              SpeciesCategory(id: "other", name: "Other", systemImage: "questionmark")],
                                 species: [shark])
        let dives = Self.dives(2) { i, dive in
            dive.species = i == 0 ? [SpeciesSighting(name: "Some fish")] : [SpeciesSighting(name: "Sample shark", speciesID: shark.id)]
        }
        let stamps = Self.book(dives, species: db)
        #expect(Self.stamp("species.1", in: stamps)?.diveID == dives[0].id)
        #expect(Self.stamp("group.sharks", in: stamps)?.diveID == dives[1].id)
        #expect(Self.stamp("group.other", in: stamps) == nil)
        #expect(Self.stamp("species.10", in: stamps)?.progress == StampProgress(current: 2, target: 10))
    }

    @Test func streaksUseEachDivesLocalDay() {
        // Three days in a row, then a gap, then a single day.
        var dives = Self.dives(3)
        dives.append(DiveLog(startTime: Self.start.addingTimeInterval(10 * 86_400), timeZoneIdentifier: "UTC"))
        let stamps = Self.book(dives)
        #expect(Self.stamp("streak.3", in: stamps)?.diveID == dives[2].id)
        #expect(Self.stamp("streak.7", in: stamps)?.progress == StampProgress(current: 3, target: 7))

        // 23:30 and 00:30 local are two days, even though they are an hour apart in UTC.
        let late = DiveLog(startTime: ISO8601DateFormatter().date(from: "2025-03-01T07:30:00Z")!, timeZoneIdentifier: "America/Los_Angeles")
        let early = DiveLog(startTime: ISO8601DateFormatter().date(from: "2025-03-01T08:30:00Z")!, timeZoneIdentifier: "America/Los_Angeles")
        #expect(StampBook.dayNumber(early) == StampBook.dayNumber(late) + 1)
    }

    @Test func everyMonthOfOneYear() {
        let dives = (0..<12).map { m in
            DiveLog(startTime: ISO8601DateFormatter().date(from: String(format: "2025-%02d-15T12:00:00Z", m + 1))!, timeZoneIdentifier: "UTC")
        }
        let stamps = Self.book(dives)
        #expect(Self.stamp("streak.everyMonth", in: stamps)?.diveID == dives[11].id)
        #expect(Self.book(Array(dives.prefix(5))).first { $0.id == "streak.everyMonth" }?.progress == StampProgress(current: 5, target: 12))
    }

    @Test func buddiesNotesAndPhotos() {
        let dives = Self.dives(25) { i, dive in
            dive.people.buddies = i < 10 ? ["Sam Sample", " sam sample "] : []
            dive.notes.text = "Notes"
            if i < 3 { dive.photos = [DivePhoto()] }
        }
        let stamps = Self.book(dives)
        #expect(Self.stamp("people.firstBuddy", in: stamps)?.diveID == dives[0].id)
        // The same buddy twice on one dive counts once.
        #expect(Self.stamp("people.sameBuddy10", in: stamps)?.diveID == dives[9].id)
        #expect(Self.stamp("log.notes25", in: stamps)?.diveID == dives[24].id)
        #expect(Self.stamp("log.photos25", in: stamps)?.progress == StampProgress(current: 3, target: 25))
    }

    @Test func idsAreUnique() {
        let stamps = Self.book(Self.dives(30), certifications: [Certification(course: TrainingCourse(agency: .padi, name: "Sample"))],
                               registry: .bundled, species: .bundled)
        #expect(Set(stamps.map(\.id)).count == stamps.count)
    }

    @Test func titlesNeverSayBadge() {
        let stamps = Self.book(Self.dives(30), registry: .bundled, species: .bundled)
        #expect(stamps.allSatisfy { !$0.title.localizedCaseInsensitiveContains("badge") })
    }

    @Test func summaryCountsAndNext() {
        let summary = StampSummary(Self.book(Self.dives(9)))
        #expect(summary.earned > 0)
        #expect(summary.latest?.isEarned == true)
        // Dive No. 10 is 9/10 of the way there, the closest locked stamp.
        #expect(summary.next?.id == "dives.10")
    }
}
