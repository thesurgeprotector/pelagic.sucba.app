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

    @Test func addingSeveralKeepsTheListFull() throws {
        // Each species added leaves and a new one fills the last slot, over
        // and over (Serge, 2026-12-30).
        var dive = Self.catalinaDive()
        var shown = Set<String>()
        for _ in 0..<4 {
            let list = LikelySpecies.list(for: dive, otherDives: [], database: db)
            #expect(list.count == LikelySpecies.limit)
            let first = try #require(list.first)
            shown.insert(first.id)
            dive = LikelySpecies.toggling(first.profile, on: dive)
            #expect(!LikelySpecies.list(for: dive, otherDives: [], database: db).contains { shown.contains($0.id) })
        }
    }

    @Test func aTypedNameLeavesTheListToo() throws {
        // A sighting typed by name, with no link, still counts as on the dive.
        var dive = Self.catalinaDive()
        let first = try #require(LikelySpecies.list(for: dive, otherDives: [], database: db).first)
        dive.species = [SpeciesSighting(name: first.profile.commonName.uppercased())]
        #expect(!LikelySpecies.list(for: dive, otherDives: [], database: db).contains { $0.id == first.id })
    }

    @Test func onlyThatDiveDropsIt() throws {
        var dive = Self.catalinaDive()
        let first = try #require(LikelySpecies.list(for: dive, otherDives: [], database: db).first)
        dive = LikelySpecies.toggling(first.profile, on: dive)
        // Another dive at the same place still suggests it.
        var other = Self.catalinaDive()
        other.id = UUID()
        #expect(LikelySpecies.list(for: other, otherDives: [dive], database: db).contains { $0.id == first.id })
    }

    @Test func groupListSkipsLoggedSpecies() throws {
        // The top 5 in a group (the Sharks, Fish… lists) leave out what's
        // already on the dive and the next ones move up.
        let area = try #require(db.areas.first { $0.id == "catalina-island-ca" })
        let before = SpeciesSiteList.make(area: area, category: "fish", month: 12, database: db)
        let first = try #require(before.entries.first)
        let after = SpeciesSiteList.make(area: area, category: "fish", month: 12, database: db, excluding: [first.id])
        #expect(!after.entries.contains { $0.id == first.id })
        #expect(after.entries.count == before.entries.count)
        #expect(Array(after.entries.prefix(before.entries.count - 1)).map(\.id) == Array(before.entries.dropFirst()).map(\.id))
        #expect(after.step == before.step)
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
