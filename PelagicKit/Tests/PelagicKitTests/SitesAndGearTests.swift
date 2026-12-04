import Foundation
import Testing
@testable import PelagicKit

struct SafetyStopTests {
    @Test func standardStopReadsAsRoundNumber() {
        #expect(SafetyStop.standard(for: .metric) == SafetyStop(depthMeters: 5, durationSeconds: 180))
        let imperial = SafetyStop.standard(for: .imperial)
        #expect(abs(imperial.depthMeters - 4.572) < 1e-9)
        #expect(abs(UnitPreferences.imperial.displayLength(imperial.depthMeters) - 15) < 1e-9)
        // psi with metric depths still uses 5 m.
        #expect(SafetyStop.standard(for: UnitPreferences(system: .metric, pressure: .psi)).depthMeters == 5)
    }
}

struct DiveSitesTests {
    @Test func distance() {
        #expect(abs(DiveSites.distanceMeters(Coordinate(latitude: 0, longitude: 0), Coordinate(latitude: 0, longitude: 1)) - 111_195.08) < 1)
        #expect(abs(DiveSites.distanceMeters(Coordinate(latitude: 10, longitude: 120), Coordinate(latitude: 10.05, longitude: 120.02)) - 5_975.51) < 1)
        #expect(DiveSites.distanceMeters(Coordinate(latitude: 5, longitude: 5), Coordinate(latitude: 5, longitude: 5)) == 0)
    }

    @Test func pastSitesAreUniqueMostRecentFirstWithCounts() {
        let sites = PastDiveSites(dives: SampleDives.all)
        #expect(sites.sites.map(\.name) == ["Sample Jetty (placeholder)", "Sample Reef (placeholder)"])
        #expect(sites.sites[1].origin == .pastDive(count: 2))
        // The operator is a dive detail, not part of the site.
        #expect(sites.sites[1].location.operatorName.isEmpty)
        #expect(sites.sites[1].location.country == "Sampleland (placeholder)")
    }

    @Test func searchMatchesNameOrPlace() {
        let sites = PastDiveSites(dives: SampleDives.all)
        #expect(sites.search("jetty").map(\.name) == ["Sample Jetty (placeholder)"])
        #expect(sites.search("sample bay").map(\.name) == ["Sample Reef (placeholder)"])
        #expect(sites.search("").count == 2)
        #expect(sites.search("nowhere").isEmpty)
    }

    @Test func nearestToAPin() {
        let sites = PastDiveSites(dives: SampleDives.all)
        let near = sites.nearest(to: Coordinate(latitude: 10.049, longitude: 120.02), limit: 5, radiusMeters: 50_000)
        #expect(near.map(\.site.name) == ["Sample Jetty (placeholder)", "Sample Reef (placeholder)"])
        #expect(near[0].meters < 200)
        #expect(sites.nearest(to: Coordinate(latitude: -40, longitude: 0), limit: 5, radiusMeters: 50_000).isEmpty)
    }

    @Test func placeDescriptionSkipsBlanks() {
        let place = DiveLocation(country: "Mexico", stateOrRegion: "Baja California", city: nil, region: "Coronado Islands")
        #expect(place.placeDescription == "Coronado Islands, Baja California, Mexico")
        #expect(DiveLocation().placeDescription.isEmpty)
        #expect(DiveLocation().isEmpty)
    }

    @Test func olderPayloadWithoutNewPlaceFieldsDecodes() throws {
        let json = #"{"siteName":"Old Site","region":"Old Bay","operatorName":""}"#
        let location = try JSONDecoder().decode(DiveLocation.self, from: Data(json.utf8))
        #expect(location.siteName == "Old Site")
        #expect(location.country == nil)
    }
}

struct GearOptionsTests {
    @Test func lockerFirstThenPastDivesByUse() {
        let locker = [
            GearLockerItem(kind: .computer, name: "Zeta Computer"),
            GearLockerItem(kind: .computer, name: "Alpha Computer"),
            GearLockerItem(kind: .bcd, name: "Some BCD"),
        ]
        var dive = SampleDives.blank
        dive.gear.computer = "alpha computer" // same as a locker item, different case
        var other = SampleDives.morningReef
        other.gear.computer = "Old Computer"
        let options = GearOptions.options(for: .computer, locker: locker, dives: [dive, other, SampleDives.afternoonReef])
        // Past dives newest first: "alpha computer" (already in the locker), then Sample, then Old.
        #expect(options.map(\.name) == ["Alpha Computer", "Zeta Computer", "Sample Computer", "Old Computer"])
        #expect(options[0].lockerItemID == locker[1].id)
        #expect(options[3].lockerItemID == nil)
    }

    @Test func otherGearComesFromTheList() {
        let options = GearOptions.options(for: .other, locker: [], dives: SampleDives.all)
        #expect(options.map(\.name) == ["Primary torch", "Backup torch"])
        #expect(GearOptions.options(for: .regulator, locker: [], dives: []).isEmpty)
    }
}

#if canImport(SwiftData)
@MainActor
struct GearLockerStoreTests {
    @Test func addsOnceAndReturnsIDs() throws {
        let store = DiveStore.inMemory()
        let torch = GearLockerItem(kind: .other, name: "Torch")
        let ids = try store.addToLocker([torch])
        #expect(ids == [torch.id])
        let again = try store.addToLocker([GearLockerItem(kind: .other, name: "torch")])
        #expect(again == [torch.id])
        #expect(try store.lockerItems().count == 1)
    }
}
#endif
