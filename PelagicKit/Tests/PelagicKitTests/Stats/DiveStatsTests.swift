import Foundation
import Testing
@testable import PelagicKit

/// The Stats page numbers (docs/feature-plan.md, "Stats page layout").
/// Other platforms follow these tests.
struct DiveStatsTests {
    static let empty = SpeciesDatabase()
    static let world = WorldMap(land: [], continents: ["MX": "North America", "EG": "Africa", "US": "North America"])

    static func dive(_ iso: String, zone: String = "UTC", minutes: Double = 45, depth: Double? = 12, _ edit: (inout DiveLog) -> Void = { _ in }) -> DiveLog {
        var dive = DiveLog(startTime: ISO8601DateFormatter().date(from: iso)!, timeZoneIdentifier: zone,
                           details: DiveDetails(durationSeconds: minutes * 60, maxDepthMeters: depth))
        edit(&dive)
        return dive
    }

    static func stats(_ dives: [DiveLog], _ period: StatsPeriod = .allTime) -> DiveStats {
        DiveStats(dives: dives, period: period, database: empty, world: world)
    }

    @Test func periodsAreAllTimeThenYearsNewestFirst() {
        let dives = [Self.dive("2024-05-01T10:00:00Z"), Self.dive("2026-02-01T10:00:00Z"), Self.dive("2024-06-01T10:00:00Z")]
        #expect(DiveStats.periods(for: dives) == [.allTime, .year(2026), .year(2024)])
        #expect(DiveStats.periods(for: []) == [.allTime])
    }

    @Test func yearFollowsTheDivesOwnTimeZone() {
        // 31 Dec 2025, 22:00 in Honolulu is already 2026 in UTC.
        let dive = Self.dive("2026-01-01T08:00:00Z", zone: "Pacific/Honolulu")
        #expect(DiveStats.year(of: dive) == 2025)
        #expect(Self.stats([dive], .year(2025)).diveCount == 1)
        #expect(Self.stats([dive], .year(2026)).diveCount == 0)
    }

    @Test func totalsAndAverages() {
        let dives = [Self.dive("2026-01-01T10:00:00Z", minutes: 40, depth: 10),
                     Self.dive("2026-01-02T10:00:00Z", minutes: 60, depth: 30),
                     Self.dive("2026-01-03T10:00:00Z", minutes: 50, depth: nil)]
        let s = Self.stats(dives)
        #expect(s.diveCount == 3)
        #expect(s.totalSeconds == 150 * 60)
        #expect(s.averageSeconds == TimeInterval(50 * 60))
        #expect(s.shortestSeconds == TimeInterval(40 * 60))
        #expect(s.deepestMeters == 30)
        #expect(s.averageMaxDepthMeters == 20)
        #expect(s.longest?.diveID == dives[1].id)
    }

    @Test func emptyPeriodHasZerosNotCrashes() {
        let s = Self.stats([])
        #expect(s.diveCount == 0)
        #expect(s.averageSeconds == nil)
        #expect(s.records.isEmpty)
        #expect(s.byMonth == Array(repeating: 0, count: 12))
        #expect(s.waterTemperatureRange == nil)
    }

    @Test func sitesAndCountriesInFirstDivedOrder() {
        let dives = [
            Self.dive("2026-01-01T10:00:00Z") { $0.location = DiveLocation(siteName: "Reef A", countryCode: "MX") },
            Self.dive("2026-01-02T10:00:00Z") { $0.location = DiveLocation(siteName: "reef a", countryCode: "MX") },
            Self.dive("2026-01-03T10:00:00Z") { $0.location = DiveLocation(siteName: "Wreck B", countryCode: "EG") },
            Self.dive("2026-01-04T10:00:00Z") { $0.location = DiveLocation(siteName: "Reef C", countryCode: "us") },
        ]
        let s = Self.stats(dives)
        #expect(s.siteCount == 3)
        #expect(s.countryCodes == ["MX", "EG", "US"])
        #expect(s.topSites.first?.name == "Reef A")
        #expect(s.topSites.first?.dives == 2)
        #expect(s.countries.map(\.id) == ["MX", "EG", "US"])
        #expect(s.continents.first?.name == "North America")
        #expect(s.continents.first?.dives == 3)
    }

    @Test func monthAndWeekdayUseLocalTime() {
        // Monday 5 Jan 2026, 23:30 in Cairo (UTC+2) is 21:30 UTC.
        let dive = Self.dive("2026-01-05T21:30:00Z", zone: "Africa/Cairo")
        let s = Self.stats([dive])
        #expect(s.byMonth[0] == 1)
        #expect(s.byWeekday[0] == 1) // Monday first
        #expect(s.byYear.first?.year == 2026)
    }

    @Test func depthBands() {
        let dives = [5.0, 12, 18, 29.9, 30, 45].enumerated().map { i, d in Self.dive("2026-01-0\(i + 1)T10:00:00Z", depth: d) }
        let s = Self.stats(dives)
        #expect(s.depthBands.map(\.dives) == [1, 1, 2, 1, 1])
        #expect(s.depthBands.last?.upper == nil)
    }

    @Test func timeAtDepthFromTheProfile() {
        // 10 minutes at 15 m, logged by a computer: all of it in 10–18 m,
        // apart from the minute going down from and up to the surface.
        let samples = [DiveSample(timeSeconds: 0, depthMeters: 0), DiveSample(timeSeconds: 60, depthMeters: 15),
                       DiveSample(timeSeconds: 660, depthMeters: 15), DiveSample(timeSeconds: 720, depthMeters: 0)]
        let dive = Self.dive("2026-01-01T10:00:00Z", minutes: 12, depth: 15) { $0.samples = samples }
        let bands = Self.stats([dive]).depthBands
        #expect(bands[1].seconds == 600)
        #expect(bands[0].seconds == 120) // the 0–15 m legs average 7.5 m
        #expect(bands.map(\.seconds).reduce(0, +) == 720)
        // A hand-logged dive uses its estimated shape: its time still adds up.
        let manual = Self.dive("2026-01-02T10:00:00Z", minutes: 40, depth: 20)
        let total = Self.stats([manual]).depthBands.map(\.seconds).reduce(0, +)
        #expect(total > 0)
    }

    @Test func recordsPointAtTheirDives() {
        let cold = Self.dive("2026-03-01T09:00:00Z", depth: 20) { $0.environment.bottomTemperatureCelsius = 8 }
        let warm = Self.dive("2026-03-02T09:00:00Z", depth: 15) { $0.environment.surfaceTemperatureCelsius = 30 }
        let deep = Self.dive("2026-03-03T09:00:00Z", minutes: 70, depth: 38)
        let sameDay = Self.dive("2026-03-03T14:00:00Z", minutes: 50, depth: 10)
        let s = Self.stats([cold, warm, deep, sameDay])
        func record(_ kind: StatRecord.Kind) -> StatRecord? { s.records.first { $0.kind == kind } }
        #expect(record(.deepest)?.diveID == deep.id)
        #expect(record(.deepest)?.value == 38)
        #expect(record(.longestDive)?.diveID == deep.id)
        #expect(record(.coldestWater)?.diveID == cold.id)
        #expect(record(.warmestWater)?.value == 30)
        #expect(record(.mostDivesInADay)?.value == 2)
        #expect(record(.mostDivesInADay)?.diveID == deep.id)
        #expect(record(.longestDayUnderwater)?.value == Double(120 * 60))
        #expect(record(.bestSAC) == nil) // no tank data logged
    }

    @Test func oneDiveADayHasNoMostDivesRecord() {
        let s = Self.stats([Self.dive("2026-03-01T09:00:00Z"), Self.dive("2026-03-02T09:00:00Z")])
        #expect(!s.records.contains { $0.kind == .mostDivesInADay })
    }

    @Test func typeWaterAndGasSplits() {
        let dives = [
            Self.dive("2026-01-01T10:00:00Z") { $0.details.diveTypes = [.boat, .night]; $0.environment.water = .salt },
            Self.dive("2026-01-02T10:00:00Z") { $0.details.diveTypes = [.shore]; $0.environment.water = .fresh },
            Self.dive("2026-01-03T10:00:00Z") {
                $0.gas.tanks = [TankUse(tank: TankSpec(), mix: GasMix(oxygen: 0.32, helium: 0))]
            },
        ]
        let s = Self.stats(dives)
        #expect(s.boatDives == 1)
        #expect(s.shoreDives == 1)
        #expect(s.nightDives == 1)
        #expect(s.dayDives == 2)
        #expect(s.saltDives == 1)
        #expect(s.freshDives == 1)
        #expect(s.nitroxDives == 1)
        #expect(s.airDives == 2)
    }

    @Test func buddiesAndCentresRanked() {
        let dives = (0..<3).map { i in
            Self.dive("2026-01-0\(i + 1)T10:00:00Z") {
                $0.people.buddies = i < 2 ? ["Sam", "Alex"] : ["sam "]
                $0.location.operatorName = "Sample Divers (placeholder)"
            }
        }
        let s = Self.stats(dives)
        #expect(s.buddies.first?.name == "Sam")
        #expect(s.buddies.first?.dives == 3)
        #expect(s.buddies.count == 2)
        #expect(s.operators.first?.dives == 3)
    }

    @Test func waterTemperatureAndVisibility() {
        let dives = [
            Self.dive("2026-01-01T10:00:00Z") { $0.environment.bottomTemperatureCelsius = 22; $0.environment.visibilityMeters = 10 },
            Self.dive("2026-01-02T10:00:00Z") { $0.environment.surfaceTemperatureCelsius = 27; $0.environment.visibilityMeters = 30 },
        ]
        let s = Self.stats(dives)
        #expect(s.waterTemperatureRange == 22...27)
        // The range runs to the warmest surface reading, like the records.
        let both = Self.dive("2026-01-03T10:00:00Z") { $0.environment.bottomTemperatureCelsius = 20; $0.environment.surfaceTemperatureCelsius = 29 }
        #expect(Self.stats([both]).waterTemperatureRange == 20...29)
        #expect(s.waterTemperatures.count == 2)
        #expect(s.averageVisibilityMeters == 20)
        #expect(s.bestVisibilityMeters == 30)
    }

    @Test func speciesNewThisYearCountsOnlyFirstSightings() {
        let shark = SpeciesSighting(name: "Sample shark (placeholder)")
        let ray = SpeciesSighting(name: "Sample ray (placeholder)")
        let dives = [
            Self.dive("2025-06-01T10:00:00Z") { $0.species = [shark] },
            Self.dive("2026-06-01T10:00:00Z") { $0.species = [shark, ray] },
        ]
        let s = Self.stats(dives, .year(2026))
        #expect(s.speciesSeen == 2)
        #expect(s.newSpecies == 1)
        #expect(Self.stats(dives).newSpecies == 2)
    }

    @Test func gearUseByLoggedName() {
        let dives = (0..<2).map { i in
            Self.dive("2026-01-0\(i + 1)T10:00:00Z", minutes: 30) {
                $0.gear.computers = ["Sample Computer"]
                $0.gear.regulator = i == 0 ? "Sample Reg" : ""
                $0.gear.suit = ExposureSuit(kind: .wetsuit, thicknessMillimeters: 5)
            }
        }
        let s = Self.stats(dives)
        let computer = s.gear.first { $0.role == .computer }
        #expect(computer?.dives == 2)
        #expect(computer?.seconds == TimeInterval(60 * 60))
        #expect(s.gear.first { $0.role == .regulator }?.dives == 1)
        #expect(s.gear.first { $0.role == .suit }?.name == "Wetsuit 5 mm")
    }

    @Test func cumulativeRunsThroughTheYear() {
        let dives = [
            Self.dive("2026-01-10T10:00:00Z", minutes: 60) { $0.location = DiveLocation(siteName: "A", countryCode: "MX") },
            Self.dive("2026-02-10T10:00:00Z", minutes: 30) { $0.location = DiveLocation(siteName: "A", countryCode: "MX") },
            Self.dive("2026-03-10T10:00:00Z", minutes: 30) { $0.location = DiveLocation(siteName: "B", countryCode: "MX") },
            Self.dive("2025-03-10T10:00:00Z"),
        ]
        #expect(DiveStats.cumulative(dives, year: 2026, metric: .dives, database: Self.empty).map(\.value) == [1, 2, 3])
        #expect(DiveStats.cumulative(dives, year: 2026, metric: .hours, database: Self.empty).map(\.value) == [1, 1.5, 2])
        #expect(DiveStats.cumulative(dives, year: 2026, metric: .sites, database: Self.empty).map(\.value) == [1, 2])
        #expect(DiveStats.cumulative(dives, year: 2024, metric: .dives, database: Self.empty).isEmpty)
    }

    @Test func bundledWorldMapHasLandAndContinents() {
        let map = WorldMap.bundled
        #expect(map.land.count > 100)
        #expect(map.continent(for: "mx") == "North America")
        #expect(map.continent(for: "EG") == "Africa")
        #expect(map.continent(for: nil) == nil)
        #expect(map.land.allSatisfy { ring in ring.allSatisfy { (-180...180).contains($0.longitude) && (-90...90).contains($0.latitude) } })
    }
}

struct DiveSearchTests {
    static let dive = DiveStatsTests.dive("2026-01-01T10:00:00Z") {
        $0.title = "Morning dive"
        $0.location = DiveLocation(siteName: "Sample Reef (placeholder)", countryCode: "MX")
        $0.location.operatorName = "Blue Sample Divers"
        $0.people.buddies = ["Zoë"]
        $0.notes.text = "Saw a turtle at the end"
        $0.notes.tags = ["macro"]
        $0.species = [SpeciesSighting(name: "Sample nudibranch")]
        $0.gear.computers = ["Sample Peregrine"]
        $0.details.diveTypes = [.night]
    }

    @Test func anyTermMatches() {
        for query in ["reef", "mexico", "MX", "blue sample", "zoe", "TURTLE", "macro", "nudibranch", "peregrine", "night", "morning"] {
            #expect(DiveSearch.matches(Self.dive, query: query), "\(query) should match")
        }
    }

    @Test func everyWordMustMatch() {
        #expect(DiveSearch.matches(Self.dive, query: "turtle zoe"))
        #expect(!DiveSearch.matches(Self.dive, query: "turtle shark"))
    }

    @Test func blankQueryKeepsEverything() {
        let other = DiveStatsTests.dive("2026-01-02T10:00:00Z")
        #expect(DiveSearch.filter([Self.dive, other], query: "  ").count == 2)
        #expect(DiveSearch.filter([Self.dive, other], query: "turtle").map(\.id) == [Self.dive.id])
    }
}
