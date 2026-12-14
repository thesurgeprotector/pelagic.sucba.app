import Foundation
import Testing
@testable import PelagicKit

/// "Likely here this month": the tick-off list on the dive page.
struct LikelySpeciesTests {
    let db = SpeciesDatabase.bundled

    static func catalinaDive(month: Int = 12) -> DiveLog {
        var dive = DiveLog(startTime: ISO8601DateFormatter().date(from: String(format: "2024-%02d-15T18:00:00Z", month))!, timeZoneIdentifier: "America/Los_Angeles")
        dive.location.coordinate = Coordinate(latitude: 33.39, longitude: -118.42)
        return dive
    }

    @Test func listsLikelyThenPossibleAcrossGroups() {
        let list = LikelySpecies.list(for: Self.catalinaDive(), otherDives: [], database: db)
        #expect(!list.isEmpty)
        #expect(list.count <= LikelySpecies.limit)
        #expect(list.allSatisfy { $0.likelihood != .unlikely })
        // Likely ones come first.
        let ranks = list.map { $0.likelihood == .likely ? 0 : 1 }
        #expect(ranks == ranks.sorted())
        // No species twice.
        #expect(Set(list.map(\.id)).count == list.count)
        // More than one group when the place has them.
        #expect(Set(list.map(\.profile.category)).count > 1)
    }

    @Test func tickedSpeciesLeaveAndTheNextMovesUp() throws {
        var dive = Self.catalinaDive()
        let before = LikelySpecies.list(for: dive, otherDives: [], database: db)
        let first = try #require(before.first)
        dive = LikelySpecies.toggling(first.profile, on: dive)
        let after = LikelySpecies.list(for: dive, otherDives: [], database: db)
        #expect(!after.contains { $0.id == first.id })
        #expect(Array(after.prefix(before.count - 1)).map(\.id) == Array(before.dropFirst()).map(\.id))
        if before.count == LikelySpecies.limit { #expect(after.count == LikelySpecies.limit) }
    }

    @Test func noPlaceNoList() {
        #expect(LikelySpecies.list(for: DiveLog(startTime: .now), otherDives: [], database: db).isEmpty)
    }

    @Test func tickingAddsAndUntickingRemoves() throws {
        let profile = try #require(db.species.first)
        let dive = Self.catalinaDive()
        let ticked = LikelySpecies.toggling(profile, on: dive)
        #expect(ticked.species.count == 1)
        #expect(ticked.species.first?.speciesID == profile.id)
        #expect(ticked.species.first?.name == profile.commonName)
        #expect(LikelySpecies.toggling(profile, on: ticked).species.isEmpty)
    }

    @Test func untickingKeepsASightingTheDiverAddedTo() throws {
        let profile = try #require(db.species.first)
        var dive = Self.catalinaDive()
        dive.species = [SpeciesSighting(name: profile.commonName, count: 3, speciesID: profile.id)]
        #expect(LikelySpecies.toggling(profile, on: dive) == dive)
        dive.species = [SpeciesSighting(name: profile.commonName, note: "Under the ledge", speciesID: profile.id)]
        #expect(LikelySpecies.toggling(profile, on: dive) == dive)
    }
}
