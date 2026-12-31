import Foundation
import Testing
@testable import PelagicKit

struct MapLayersTests {
    let reef = SampleDives.all[0]
    let reefAgain = SampleDives.all[1]
    let jetty = SampleDives.all[2]

    private func withGearAndTags() -> (gear: UUID, dives: [DiveLog]) {
        let camera = UUID()
        var a = reef
        a.gear.lockerItemIDs = [camera]
        a.notes.tags = ["Night"]
        var b = reefAgain
        b.notes.tags = ["  night "]
        var c = jetty
        c.notes.tags = ["Macro"]
        return (camera, [a, b, c])
    }

    @Test func listContainsPickedGearOrTaggedDives() {
        let (camera, dives) = withGearAndTags()
        #expect(MapList(name: "Picked", diveIDs: [jetty.id]).dives(from: dives).map(\.id) == [jetty.id])
        #expect(MapList(name: "Camera", gearIDs: [camera]).dives(from: dives).map(\.id) == [reef.id])
        // Tags match ignoring case and spaces.
        #expect(MapList(name: "Night", tags: ["NIGHT"]).dives(from: dives).map(\.id) == [reef.id, reefAgain.id])
        // Any rule is enough.
        #expect(MapList(name: "Mixed", diveIDs: [jetty.id], gearIDs: [camera]).dives(from: dives).count == 2)
        #expect(MapList(name: "Empty").isEmpty)
        #expect(MapList(name: "Empty").dives(from: dives).isEmpty)
    }

    @Test func divePinsTakeTheFirstShownListElseMyDives() {
        let (_, dives) = withGearAndTags()
        let night = MapList(name: "Night", tags: ["night"], color: .indigo)
        let hidden = MapList(name: "Macro", tags: ["macro"], color: .green, isShown: false)
        var layers = MapLayers(lists: [night, hidden])
        let pins = layers.divePins(from: dives)
        #expect(pins.count == 3)
        #expect(pins.first { $0.dive.id == reef.id }?.list?.id == night.id)
        // A hidden list's dive falls back to My Dives.
        #expect(pins.first { $0.dive.id == jetty.id }?.list == nil)

        layers.showMyDives = false
        #expect(layers.divePins(from: dives).map(\.dive.id) == [reef.id, reefAgain.id])

        var noPin = reef
        noPin.location.coordinate = nil
        #expect(MapLayers().divePins(from: [noPin]).isEmpty)
    }

    @Test func sitesShownByToggle() {
        let top = RegistrySite(id: UUID(), name: "A", countryCode: "AU", latitude: 0, longitude: 0, lists: [RegistrySite.top100])
        let other = RegistrySite(id: UUID(), name: "B", countryCode: "AU", latitude: 0, longitude: 0)
        let registry = DiveSiteRegistry(sites: [top, other])
        #expect(MapLayers().sites(from: registry) == [top])
        #expect(MapLayers(showAllSites: true).sites(from: registry) == [top, other])
        #expect(MapLayers(hiddenSiteLists: [RegistrySite.top100]).sites(from: registry).isEmpty)
    }

    @Test func aSearchedSiteShowsEvenWhenItsListIsOff() {
        let hidden = RegistrySite(id: UUID(), name: "A", countryCode: "AU", latitude: 0, longitude: 0, lists: [RegistrySite.top100])
        let other = RegistrySite(id: UUID(), name: "B", countryCode: "AU", latitude: 0, longitude: 0)
        let registry = DiveSiteRegistry(sites: [hidden, other])
        let layers = MapLayers(hiddenSiteLists: [RegistrySite.top100])
        #expect(layers.sites(from: registry, found: hidden.id) == [hidden])
        #expect(MapLayers().sites(from: registry, found: hidden.id) == [hidden]) // Not drawn twice.
        #expect(MapLayers().sites(from: registry, found: other.id) == [hidden, other])
        #expect(layers.sites(from: registry, found: UUID()).isEmpty)
    }

    @Test func eachListHasItsOwnToggle() {
        let both = RegistrySite(id: UUID(), name: "A", countryCode: "IS", latitude: 0, longitude: 0, lists: ["top100", "natgeo21"])
        let magazine = RegistrySite(id: UUID(), name: "B", countryCode: "US", latitude: 0, longitude: 0, lists: ["scubadiving100"])
        let registry = DiveSiteRegistry(sites: [both, magazine])
        var layers = MapLayers()
        #expect(layers.sites(from: registry) == [both, magazine]) // A list starts shown.
        layers.setSiteList("top100", shown: false)
        #expect(layers.sites(from: registry) == [both, magazine]) // Still on Nat Geo's list.
        layers.setSiteList("natgeo21", shown: false)
        #expect(layers.sites(from: registry) == [magazine])
        #expect(!layers.showsSiteList("natgeo21") && layers.showsSiteList("scubadiving100"))
        layers.setSiteList("natgeo21", shown: true)
        #expect(layers.hiddenSiteLists == ["top100"])
    }

    @Test func savesFromBeforeListsKeepTheTop100Switch() throws {
        let off = try JSONDecoder().decode(MapLayers.self, from: Data(#"{"showMyDives":true,"showTop100":false,"showAllSites":false,"lists":[]}"#.utf8))
        #expect(off.hiddenSiteLists == [RegistrySite.top100])
        let on = try JSONDecoder().decode(MapLayers.self, from: Data(#"{"showTop100":true}"#.utf8))
        #expect(on.hiddenSiteLists.isEmpty)
    }

    @Test func layersRoundTripAndOlderSavesDecode() throws {
        let layers = MapLayers(showMyDives: false, showAllSites: true, lists: [MapList(name: "Trip", tags: ["egypt"], color: .red)])
        let data = try JSONEncoder().encode(layers)
        #expect(try JSONDecoder().decode(MapLayers.self, from: data) == layers)
        #expect(try JSONDecoder().decode(MapLayers.self, from: Data("{}".utf8)) == MapLayers())
    }

    @MainActor
    @Test func preferencesKeepMapLayers() {
        let defaults = UserDefaults(suiteName: "map-layers-test-\(UUID())")!
        let store = PreferencesStore(defaults: defaults)
        #expect(store.mapLayers == MapLayers())
        store.mapLayers.lists = [MapList(name: "Trip")]
        #expect(PreferencesStore(defaults: defaults).mapLayers.lists.map(\.name) == ["Trip"])
    }

    @Test func choicesListTagsOnceAndCountGearDives() {
        let (camera, dives) = withGearAndTags()
        #expect(MapListChoices.tags(in: dives) == ["Macro", "Night"])
        let item = GearLockerItem(kind: .camera, name: "Camera")
        var withItem = dives
        withItem[2].gear.lockerItemIDs = [item.id, item.id]
        let counts = MapListChoices.diveCounts(for: [item], in: withItem)
        #expect(counts[item.id] == 1)
        #expect(counts[camera] == nil)
    }
}

struct SiteDetailsTests {
    let english = Locale(identifier: "en_US")

    @Test func seasonText() {
        #expect(SiteDetails(bestMonths: [4, 5, 6]).seasonText(locale: english) == "Apr–Jun")
        #expect(SiteDetails(bestMonths: [3, 4, 5, 9, 10, 11]).seasonText(locale: english) == "Mar–May, Sep–Nov")
        // Runs wrap past December.
        #expect(SiteDetails(bestMonths: [11, 12, 1, 2]).seasonText(locale: english) == "Nov–Feb")
        #expect(SiteDetails(bestMonths: [7]).seasonText(locale: english) == "Jul")
        #expect(SiteDetails(yearRound: true).seasonText(locale: english) == "Year round")
        #expect(SiteDetails(bestMonths: [4, 5], yearRound: true).seasonText(locale: english) == "Year round, best Apr–May")
        #expect(SiteDetails(bestMonths: Array(1...12)).seasonText(locale: english) == "Year round")
        #expect(SiteDetails().seasonText(locale: english) == nil)
    }

    @Test func rangesInTheDivers_units() {
        let metric = UnitPreferences.metric
        let imperial = UnitPreferences.imperial
        #expect(metric.lengthRangeText(min: 5, max: 30) == "5–30 m")
        #expect(imperial.lengthRangeText(min: 5, max: 30) == "16–98 ft")
        #expect(metric.lengthRangeText(min: nil, max: 40) == "up to 40 m")
        #expect(metric.lengthRangeText(min: 12, max: nil) == "from 12 m")
        #expect(metric.lengthRangeText(min: 18, max: 18) == "18 m")
        #expect(metric.lengthRangeText(min: nil, max: nil) == nil)
        #expect(metric.temperatureRangeText(min: 22, max: 28) == "22–28 °C")
        #expect(UnitPreferences(system: .imperial, pressure: .psi).temperatureRangeText(min: 22, max: 28) == "72–82 °F")
    }

    @Test func partialDetailsDecode() throws {
        let json = #"{"summary":"A wreck.","access":["boat"],"level":"advanced","sources":["https://example.com"]}"#
        let details = try JSONDecoder().decode(SiteDetails.self, from: Data(json.utf8))
        #expect(details.access == [.boat])
        #expect(details.level == .advanced)
        #expect(details.commonlySeen.isEmpty)
        #expect(!details.isEmpty)
        #expect(SiteDetails().isEmpty)
    }

    @Test func bundledDetailsAreSourced() {
        for site in DiveSiteRegistry.bundled.sites {
            guard let details = site.details else { continue }
            #expect(!details.sources.isEmpty, "\(site.name)")
            #expect(details.bestMonths.allSatisfy { (1...12).contains($0) }, "\(site.name)")
            if let low = details.depthMinMeters, let high = details.depthMaxMeters { #expect(low <= high, "\(site.name)") }
        }
    }
}

@Suite("Measurements in site text")
struct SiteTextUnitsTests {
    private let metric = UnitPreferences.metric
    private var imperial: UnitPreferences {
        var units = UnitPreferences.metric
        units.depth = .imperial
        units.temperature = .fahrenheit
        return units
    }

    @Test func metricTextIsUnchanged() {
        let text = "Rim at about 10 m, 70 km offshore, 20–22 °C."
        #expect(metric.localizingMeasurements(in: text) == text)
    }

    @Test func depthsBecomeFeet() {
        #expect(imperial.localizingMeasurements(in: "rim at about 10 m") == "rim at about 33 ft")
        // 30 m and deeper round to the nearest 10 ft.
        #expect(imperial.localizingMeasurements(in: "down to 122 m") == "down to 400 ft")
        #expect(imperial.localizingMeasurements(in: "swim-throughs at about 18–24 m") == "swim-throughs at about 59–79 ft")
    }

    @Test func distancesAndAreasBecomeMiles() {
        #expect(imperial.localizingMeasurements(in: "70 km offshore") == "43 mi offshore")
        #expect(imperial.localizingMeasurements(in: "1 km north") == "0.6 mi north")
        #expect(imperial.localizingMeasurements(in: "about 673 km².") == "about 260 mi².")
    }

    @Test func temperaturesBecomeFahrenheit() {
        #expect(imperial.localizingMeasurements(in: "warmer (20–22 °C)") == "warmer (68–72 °F)")
    }

    @Test func groupedNumbersAndWordsAreHandled() {
        let drop = imperial.localizingMeasurements(in: "drops about 2,000 m")
        #expect(drop.hasSuffix(" ft") && drop.contains("560"))
        // "min", "mm" and plain numbers are not measurements.
        let text = "a 3 min stop with 5 mm suits and 100 trucks"
        #expect(imperial.localizingMeasurements(in: text) == text)
    }

    @Test func eachUnitFollowsItsOwnSetting() {
        var feetAndCelsius = UnitPreferences.metric
        feetAndCelsius.depth = .imperial
        #expect(feetAndCelsius.localizingMeasurements(in: "10 m at 25 °C") == "33 ft at 25 °C")
    }
}

@Suite("Map viewport")
struct MapViewportTests {
    @Test func validViewports() {
        #expect(MapViewport(latitude: 17.3, longitude: -87.5, distanceMeters: 5_000).isValid)
        #expect(!MapViewport(latitude: 95, longitude: 0, distanceMeters: 5_000).isValid)
        #expect(!MapViewport(latitude: 0, longitude: 0, distanceMeters: 0).isValid)
        #expect(!MapViewport(latitude: .nan, longitude: 0, distanceMeters: 10).isValid)
    }

    @MainActor @Test func preferencesKeepTheViewport() throws {
        let defaults = try #require(UserDefaults(suiteName: "MapViewportTests"))
        defaults.removePersistentDomain(forName: "MapViewportTests")
        let store = PreferencesStore(defaults: defaults)
        #expect(store.mapViewport == nil)
        store.mapViewport = MapViewport(latitude: -16.5, longitude: 145.8, distanceMeters: 120_000, heading: 10, pitch: 30)
        let reopened = PreferencesStore(defaults: defaults)
        #expect(reopened.mapViewport == MapViewport(latitude: -16.5, longitude: 145.8, distanceMeters: 120_000, heading: 10, pitch: 30))
    }

    // MARK: Globe settings (Serge, 2026-12-18)

    @Test func globeDefaultsToDaytimeOnTheLatestDive() throws {
        let layers = MapLayers()
        #expect(layers.appearance == .day)
        #expect(layers.start == .latestDive)
        // Settings saved before these existed decode to the defaults.
        let old = try JSONDecoder().decode(MapLayers.self, from: Data(#"{"showMyDives":true,"hiddenSiteLists":[],"showAllSites":false,"lists":[]}"#.utf8))
        #expect(old.appearance == .day && old.start == .latestDive)
        var night = MapLayers(appearance: .night, start: .indianOcean)
        night.showMyDives = false
        let round = try JSONDecoder().decode(MapLayers.self, from: JSONEncoder().encode(night))
        #expect(round == night)
    }

    @Test func latestDiveStartUsesTheNewestPastDiveWithAPin() {
        var old = SampleDives.all[0]
        old.startTime = Date(timeIntervalSince1970: 1_000_000)
        old.location.coordinate = Coordinate(latitude: 10, longitude: 20)
        var newer = SampleDives.all[2]
        newer.startTime = Date(timeIntervalSince1970: 2_000_000)
        newer.location.coordinate = Coordinate(latitude: -5, longitude: 30)
        var planned = SampleDives.all[1]
        planned.startTime = Date().addingTimeInterval(86_400 * 30)
        planned.location.coordinate = Coordinate(latitude: 60, longitude: 60)
        #expect(GlobeStart.latestDive.target(dives: [old, planned, newer]) == Coordinate(latitude: -5, longitude: 30))
        #expect(GlobeStart.indianOcean.target(dives: [old]) == GlobeStart.indianOcean.center)
        // Every start but the latest dive has a fixed centre; ten of them.
        #expect(GlobeStart.allCases.filter { $0.center != nil }.count == 10)
    }

    @Test func pinKindsColourLogbookListAndPlannedDives() {
        let list = MapList(name: "Night", tags: ["x"], color: .indigo)
        var future = SampleDives.all[0]
        future.startTime = Date().addingTimeInterval(3_600)
        #expect(MapLayers.DivePin(dive: SampleDives.all[2], list: nil).kind() == .logbook)
        #expect(MapLayers.DivePin(dive: SampleDives.all[2], list: list).kind() == .list(.indigo))
        #expect(MapLayers.DivePin(dive: future, list: list).kind() == .planned)
    }
}
