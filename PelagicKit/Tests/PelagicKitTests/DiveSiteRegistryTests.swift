import Foundation
import Testing
@testable import PelagicKit

struct DiveSiteRegistryTests {
    let registry = DiveSiteRegistry.bundled
    let english = Locale(identifier: "en_US")

    @Test func bundledStarterListLoads() throws {
        let loaded = try DiveSiteRegistry.loadBundled()
        #expect(loaded.sites.count == 194)
        #expect(loaded.list?.url == "https://scubatravel.co.uk/topdiveslong.html")
        #expect(loaded.lists.map(\.id) == ["top100", "scubadiving100", "natgeo21"])
        #expect(loaded.checkedOn == "2026-12-12")
    }

    @Test func everySiteIsWellFormed() {
        #expect(Set(registry.sites.map(\.id)).count == registry.sites.count)
        for site in registry.sites {
            #expect(!site.name.isEmpty)
            #expect((-90...90).contains(site.latitude) && (-180...180).contains(site.longitude), "\(site.name)")
            #expect(Countries.name(for: site.countryCode, locale: english) != nil, "\(site.name): \(site.countryCode)")
            // Types come from a source; the top 100 list described every site.
            if site.isTop100 { #expect(!site.types.isEmpty, "\(site.name)") }
            // Every site is on a known list, and credits the pin, each list
            // and, for a park border used as the outline, the park's shape.
            #expect(!site.lists.isEmpty && site.lists.allSatisfy { registry.list(id: $0) != nil }, "\(site.name)")
            #expect(site.sources.count == 1 + site.lists.count + (site.outlineArea == nil ? 0 : 1), "\(site.name)")
            #expect(site.sources.allSatisfy { $0.hasPrefix("https://") || PinSource(url: $0) == .editor }, "\(site.name)")
        }
    }

    /// Pins come from OpenStreetMap, Wikipedia or Wikidata, and the first
    /// source names which. Exact OpenStreetMap spots sit on the dive, not the shore.
    @Test func onlyExactPinsAreDrawnAsAPin() throws {
        #expect(PinPrecision.site.isExact && PinPrecision.site.areaRadiusMeters == nil)
        #expect(!PinPrecision.nearby.isExact && PinPrecision.nearby.areaRadiusMeters == 3_000)
        #expect(!PinPrecision.area.isExact && PinPrecision.area.areaRadiusMeters == 12_000)
        // Region-wide coordinates are areas, not sites (they land inland).
        for name in ["Ningaloo Reef", "Raja Ampat", "Puerto Rico"] {
            let site = try #require(registry.sites.first { $0.name == name })
            #expect(site.pin == .area)
        }
        // Published coordinates: NOAA's wreck record for the Caribsea.
        let caribsea = try #require(registry.sites.first { $0.name == "Caribsea" })
        #expect(caribsea.pin == .site && caribsea.pinSource == .published)
        #expect(caribsea.sources.first == "https://www.monitor.noaa.gov/shipwrecks/caribsea.html")
        #expect(PinSource(url: "https://www.padi.com/dive-site/mexico/punta-sur/") == .published)
        #expect(PinSource(url: "http://example.com/") == nil)
        // Darwin Island: OpenStreetMap maps the island, not the dive spot off it.
        let darwin = try #require(registry.sites.first { $0.name == "Darwin Island" })
        #expect(darwin.pin == .nearby && darwin.pinSource == .openStreetMap)
        #expect(abs(darwin.latitude - 1.6779) < 0.001 && abs(darwin.longitude - -92.0037) < 0.001)
        // Split Rock: the team's general location for a spot that isn't public.
        let splitRock = try #require(registry.sites.first { $0.name == "Split Rock" })
        #expect(splitRock.pin == .area && splitRock.pinSource == .editor)
    }

    @Test func pinsComeFromOpenStreetMapWikipediaOrWikidata() throws {
        #expect(registry.sites.allSatisfy { $0.pinSource != nil })
        #expect(registry.sites.filter { $0.pinSource == .openStreetMap }.count == 83)
        let eureka = try #require(registry.sites.first { $0.name == "Eureka Oil Platform" })
        #expect(eureka.pinSource == .openStreetMap && eureka.pin == .site)
        #expect(eureka.sources.first == "https://www.openstreetmap.org/node/369170149")
        #expect(abs(eureka.latitude - 33.5639) < 0.001 && abs(eureka.longitude - -118.1184) < 0.001)
        let thistlegorm = try #require(registry.sites.first { $0.name == "SS Thistlegorm" })
        #expect(thistlegorm.pinSource == .openStreetMap && thistlegorm.pin == .site)
    }

    @Test func sitesListTheirNamedDives() throws {
        let json = #"{"summary":"Sample Reef (placeholder)","spots":[{"name":"North End (placeholder)","depthMinMeters":18,"depthMaxMeters":24,"note":"Wall."},{"name":"Bowl (placeholder)"}]}"#
        let details = try JSONDecoder().decode(SiteDetails.self, from: Data(json.utf8))
        #expect(details.spots == [SiteSpot(name: "North End (placeholder)", depthMinMeters: 18, depthMaxMeters: 24, note: "Wall."), SiteSpot(name: "Bowl (placeholder)")])
        #expect(try JSONDecoder().decode(SiteDetails.self, from: Data(#"{"summary":"x"}"#.utf8)).spots.isEmpty)
        // Seven Mile Reef (Sodwana): four sections Serge listed, inside its drawn outline.
        let seven = try #require(registry.sites.first { $0.name == "Seven Mile Reef" })
        #expect(seven.details?.spots.map(\.name) == ["Northern Wall", "Amphitheatre", "Castle Rock", "Mushroom Rocks"])
        #expect(seven.outline != nil && seven.pin == .area && seven.pinSource == .editor)
    }

    @Test func regionsListTheSitesInsideThem() throws {
        // Raja Ampat (Serge, 2026-12-30): a pin on the map; its page draws the
        // regency border and lists the registry sites inside it.
        let raja = try #require(registry.sites.first { $0.name == "Raja Ampat" })
        #expect(raja.isRegion && raja.outline != nil && raja.outlineArea == "Raja Ampat Regency")
        let inside = registry.sites(inRegion: raja).map(\.name)
        #expect(Set(["Blue Magic", "Magic Mountain", "Arborek Jetty", "Two Tree Rock"]).isSubset(of: Set(inside)))
        #expect(!inside.contains("Raja Ampat") && !inside.contains("Yellow Wall"))
        #expect(inside == inside.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        // Only regions list sites, and divers can't tag their own sites as one.
        let blueMagic = try #require(registry.sites.first { $0.name == "Blue Magic" })
        #expect(registry.sites(inRegion: blueMagic).isEmpty && !blueMagic.isRegion)
        #expect(!SiteType.diverChoices.contains(.region) && SiteType.diverChoices.count == SiteType.allCases.count - 1)
    }

    @Test func locationDisclaimerSaysPinsAreReferenceOnly() {
        let text = PinSource.locationDisclaimer
        #expect(text.contains("reference only") && text.contains("approximate") && text.contains("local dive operator"))
    }

    @Test func editorPinsAreRecognised() throws {
        #expect(PinSource(url: "pelagic:editor/2026-12-12") == .editor)
        let wall = try #require(registry.sites.first { $0.name == "Yellow Wall" })
        // Serge's coordinates off south Rinca (2026-12-12), not the park's centre.
        #expect(wall.pinSource == .editor && wall.pin == .site && wall.outline == nil)
        #expect(abs(wall.latitude - -8.80258) < 0.00001 && abs(wall.longitude - 119.67344) < 0.00001)
    }

    @Test func parkOutlinesNameThePark() throws {
        let json = #"{"id":"00000000-0000-0000-0000-000000000002","name":"Sample Wall (placeholder)","countryCode":"ID","latitude":-8.5,"longitude":119.5,"pin":"area","outline":[[[-9,119],[-9,120],[-8,120],[-8,119],[-9,119]]],"outlineArea":"Sample Marine Park (placeholder)"}"#
        let site = try JSONDecoder().decode(RegistrySite.self, from: Data(json.utf8))
        #expect(site.outlineArea == "Sample Marine Park (placeholder)")
        let again = try JSONDecoder().decode(RegistrySite.self, from: JSONEncoder().encode(site))
        #expect(again.outlineArea == site.outlineArea)
        // A park name without an outline means nothing and is dropped.
        let stray = #"{"id":"00000000-0000-0000-0000-000000000003","name":"Sample Spot (placeholder)","countryCode":"ID","latitude":-8.5,"longitude":119.5,"outlineArea":"Sample Marine Park (placeholder)"}"#
        #expect(try JSONDecoder().decode(RegistrySite.self, from: Data(stray.utf8)).outlineArea == nil)
    }

    @Test func outlinesDecodeAsRingsAndFrameTheSite() throws {
        let json = #"{"id":"00000000-0000-0000-0000-000000000001","name":"Sample Reef (placeholder)","countryCode":"PH","latitude":10.5,"longitude":120.5,"pin":"area","outline":[[[10,120],[10,121],[11,121],[11,120],[10,120]]]}"#
        let site = try JSONDecoder().decode(RegistrySite.self, from: Data(json.utf8))
        #expect(site.outline?.count == 1 && site.outline?.first?.count == 5)
        #expect(site.outline?.first?[1] == Coordinate(latitude: 10, longitude: 121))
        let bounds = try #require(site.outlineBounds)
        #expect(bounds.southWest == Coordinate(latitude: 10, longitude: 120) && bounds.northEast == Coordinate(latitude: 11, longitude: 121))
        // Round trip keeps the outline.
        let again = try JSONDecoder().decode(RegistrySite.self, from: JSONEncoder().encode(site))
        #expect(again == site)
        // No outline: nil, no bounds.
        let plain = RegistrySite(id: UUID(), name: "Sample Wall (placeholder)", countryCode: "PH", latitude: 10, longitude: 120)
        #expect(plain.outline == nil && plain.outlineBounds == nil)
    }

    @Test func pinSourceIsReadFromTheURL() {
        #expect(PinSource(url: "https://www.openstreetmap.org/way/129894734") == .openStreetMap)
        #expect(PinSource(url: "https://en.wikipedia.org/wiki/Silfra") == .wikipedia)
        #expect(PinSource(url: "https://www.wikidata.org/wiki/Q49374579") == .wikidata)
        #expect(PinSource(url: "https://example.com/pin") == .published)
        #expect(PinSource(url: "not a url") == nil)
    }

    /// The same formula as the generator script and the Supabase seed, so
    /// every platform links a dive to the same site.
    @Test func idsAreUUIDv5OfCountryAndName() {
        for site in registry.sites {
            #expect(DiveSiteRegistry.id(countryCode: site.countryCode, name: site.name) == site.id, "\(site.name)")
        }
        #expect(DiveSiteRegistry.id(countryCode: "EG", name: "SS Thistlegorm") == UUID(uuidString: "4f97dab6-e5c2-5f92-9e99-e7f011f31eb2"))
    }

    @Test func searchMatchesNameAreaOrCountryIgnoringAccents() {
        #expect(registry.searchSites("thistlegorm", locale: english).map(\.name) == ["SS Thistlegorm"])
        #expect(registry.searchSites("cirkewwa", locale: english).map(\.name) == ["Ċirkewwa"])
        let galapagos = registry.searchSites("galapagos", locale: english).map(\.name)
        #expect(Set(galapagos) == ["Cabo Douglas", "Darwin Island", "Galápagos Islands", "Gordon Rocks", "Landslide", "Wolf Island"])
        // Every word must match, in any field.
        #expect(registry.searchSites("wall belize", locale: english).map(\.name) == ["Half Moon Wall"])
        // Name matches first.
        #expect(registry.searchSites("sipadan", locale: english).first?.name == "Sipadan Drop Off")
        #expect(registry.searchSites("", locale: english).count == 194)
        #expect(registry.searchSites("nowhere at all", locale: english).isEmpty)
    }

    @Test func nearestSitesToAPin() {
        // Off Sharm El Sheikh: the Straits of Tiran reefs are closest.
        let near = registry.nearestSites(to: Coordinate(latitude: 28.0, longitude: 34.46), limit: 3, radiusMeters: 50_000)
        #expect(near.map(\.site.name).contains("The Canyon (Thomas Reef)"))
        #expect(near.count == 3)
        #expect(near.map(\.meters) == near.map(\.meters).sorted())
        #expect(registry.nearestSites(to: Coordinate(latitude: -60, longitude: 0), limit: 5, radiusMeters: 50_000).isEmpty)
    }

    @Test func choosingASiteFillsTheDiveLocation() throws {
        let site = try #require(registry.searchSites("yongala", locale: english).first)
        let location = site.location(locale: english)
        #expect(location.siteName == "SS Yongala")
        #expect(location.siteID == site.id)
        #expect(location.coordinate == Coordinate(latitude: -19.3073, longitude: 147.6254))
        #expect(location.country == "Australia")
        #expect(location.countryCode == "AU")
        #expect(location.stateOrRegion == "Queensland")
        #expect(location.region == "Cape Bowling Green")
        #expect(location.city == "Ayr")
        #expect(location.operatorName.isEmpty)
        #expect(registry.site(for: location) == site)
    }

    /// Nearest towns from GeoNames; atolls and whole regions have none.
    @Test func mostSitesHaveATown() throws {
        #expect(registry.sites.filter { $0.city != nil }.count >= 145)
        #expect(try #require(registry.sites.first { $0.name == "Bikini Atoll" }).city == nil)
        let site = try #require(registry.sites.first { $0.name == "Spiegel Grove" })
        #expect(site.city == "Key Largo")
        #expect(try JSONDecoder().decode(RegistrySite.self, from: JSONEncoder().encode(site)) == site)
        // A state is always one the state picker offers.
        for site in registry.sites where !site.state.isEmpty && !Subdivisions.list(for: site.countryCode).isEmpty && ["MV", "PW", "BQ", "CY", "BS"].contains(site.countryCode) {
            #expect(Subdivisions.match(site.state, in: site.countryCode) != nil, "\(site.name): \(site.state)")
        }
    }

    @Test func areaThatRepeatsTheNameIsLeftOut() throws {
        let site = try #require(registry.searchSites("bikini atoll", locale: english).first { $0.name == "Bikini Atoll" })
        #expect(site.placeDescription(locale: english) == "Ralik Chain, Marshall Islands")
        #expect(site.location(locale: english).region.isEmpty)
    }

    @Test func registryIsADiveSiteSource() {
        let options = registry.search("blue corner")
        #expect(options.map(\.name) == ["Blue Corner"])
        #expect(options.first?.origin == .registry)
        #expect(options.first?.id == options.first?.location.siteID?.uuidString)
    }

    @Test func divesAtASiteByLinkOrSameName() throws {
        let site = RegistrySite(id: DiveSiteRegistry.id(countryCode: "XX", name: "Sample Reef (placeholder)"), name: "Sample Reef (placeholder)", countryCode: "XX", latitude: 10, longitude: 120)
        var linked = SampleDives.all[0]
        linked.location.siteName = "Renamed by the diver"
        linked.location.siteID = site.id
        var elsewhere = SampleDives.all[1]
        elsewhere.location.siteID = UUID() // Same name, but linked to another site.
        let dives = [linked, elsewhere] + SampleDives.all.dropFirst(2)
        let found = DiveSiteRegistry.dives(at: site, in: dives)
        #expect(found.contains { $0.id == linked.id })
        #expect(!found.contains { $0.id == elsewhere.id })
        #expect(found.allSatisfy { $0.location.siteID == site.id || DiveSites.key($0.location.siteName) == DiveSites.key(site.name) })
        #expect(found.map(\.startTime) == found.map(\.startTime).sorted(by: >))
    }

    @Test func siteForAnUnlinkedDiveNeedsAUniqueName() {
        #expect(registry.site(for: DiveLocation(siteName: "  silfra "))?.name == "Silfra")
        #expect(registry.site(for: DiveLocation(siteName: "Sample Reef (placeholder)")) == nil)
        #expect(registry.site(for: DiveLocation()) == nil)
    }

    @Test func groupsByCountryAlphabetically() {
        let groups = registry.byCountry(locale: english)
        #expect(groups.map(\.country.name) == groups.map(\.country.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        #expect(groups.reduce(0) { $0 + $1.sites.count } == 194)
        #expect(groups.first { $0.country.code == "EG" }?.sites.count == 15)
    }

    @Test func registryRowDecodesFromJSON() throws {
        let json = #"{"version":1,"sites":[{"id":"4f97dab6-e5c2-5f92-9e99-e7f011f31eb2","name":"SS Thistlegorm","area":"Gulf of Suez","state":"South Sinai","countryCode":"EG","latitude":27.8142,"longitude":33.92,"pin":"site","types":["wreck"],"sources":["https://en.wikipedia.org/wiki/SS_Thistlegorm"]}]}"#
        let decoded = try DiveSiteRegistry.decode(Data(json.utf8))
        #expect(decoded.sites.first?.types == [.wreck])
        #expect(decoded.sites.first?.pin == .site)
        #expect(decoded.list == nil)
        #expect(throws: DiveSiteRegistry.LoadError.self) { try DiveSiteRegistry.decode(Data("{}".utf8)) }
    }

    /// A site on several lists is one site with each list, not a copy per
    /// list (Serge, 2026-12-12).
    @Test func listsMergeOverlapsIntoOneSite() throws {
        #expect(registry.sites(inList: "top100").count == 100)
        #expect(registry.sites(inList: "scubadiving100").count == 100) // The Brothers Islands entry covers Big and Little Brother; Humpback Whales (Tonga) was dropped, since diving with them is not allowed there.
        #expect(registry.sites(inList: "natgeo21").count == 21)
        #expect(registry.sites.filter { $0.name == "Silfra" }.count == 1)
        let silfra = try #require(registry.sites.first { $0.name == "Silfra" })
        #expect(registry.lists(for: silfra).map(\.shortTitle) == ["SCUBA Travel Top 100", "Scuba Diving 100 Best", "Nat Geo Best Dive Sites"])
        let norman = try #require(registry.sites.first { $0.name == "Norman" })
        #expect(norman.lists == ["scubadiving100"])
        #expect(!norman.isTop100)
        #expect(registry.list(creditedBy: "https://www.nationalgeographic.com/travel/article/best-dive-sites")?.id == "natgeo21")
    }

    @Test func olderFilesWithoutListsStillLoad() throws {
        let json = #"{"version":1,"list":{"title":"Sample list (placeholder)","url":"https://example.com"},"sites":[{"id":"4f97dab6-e5c2-5f92-9e99-e7f011f31eb2","name":"SS Thistlegorm","countryCode":"EG","latitude":27.8142,"longitude":33.92,"lists":["top100"]}]}"#
        let decoded = try DiveSiteRegistry.decode(Data(json.utf8))
        #expect(decoded.lists.isEmpty)
        #expect(decoded.sites.first?.photoSearch == nil)
        #expect(decoded.sites.first.map(decoded.lists(for:))?.isEmpty == true)
    }
}
