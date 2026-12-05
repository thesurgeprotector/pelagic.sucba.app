import Foundation
import Testing
@testable import PelagicKit

struct DiveMediaTests {
    private let t0 = ISO8601DateFormatter().date(from: "2026-03-14T01:00:00Z")!

    private func dive(startingAfter minutes: Double, duration: Double? = 50) -> DiveLog {
        DiveLog(startTime: t0.addingTimeInterval(minutes * 60), details: DiveDetails(durationSeconds: duration.map { $0 * 60 }))
    }

    // MARK: Photo window

    @Test func photoWindowAddsHalfAnHourEachSide() throws {
        let window = try #require(DiveMediaMatching.photoWindow(for: dive(startingAfter: 0)))
        #expect(window.start == t0.addingTimeInterval(-30 * 60))
        #expect(window.end == t0.addingTimeInterval(80 * 60))
    }

    @Test func noWindowWithoutDuration() {
        #expect(DiveMediaMatching.photoWindow(for: dive(startingAfter: 0, duration: nil)) == nil)
    }

    @Test func photoGoesToTheDiveInProgress() {
        // Two dives 70 min apart: windows overlap between them.
        let first = dive(startingAfter: 0)        // 0–50 min
        let second = dive(startingAfter: 70)      // 70–120 min
        let during = t0.addingTimeInterval(75 * 60)
        #expect(DiveMediaMatching.dive(forPhotoTakenAt: during, in: [first, second])?.id == second.id)
        // Between the dives, nearer the first one's exit.
        let between = t0.addingTimeInterval(55 * 60)
        #expect(DiveMediaMatching.dive(forPhotoTakenAt: between, in: [first, second])?.id == first.id)
        // Hours later: no dive.
        #expect(DiveMediaMatching.dive(forPhotoTakenAt: t0.addingTimeInterval(5 * 3600), in: [first, second]) == nil)
    }

    // MARK: Species suggestions

    @Test func speciesSuggestionsRankByUseAndFilter() {
        var a = dive(startingAfter: 0)
        a.species = [SpeciesSighting(name: "Sea turtle"), SpeciesSighting(name: "Manta ray")]
        var b = dive(startingAfter: 100)
        b.species = [SpeciesSighting(name: "sea Turtle"), SpeciesSighting(name: "Nudibranch")]

        let all = DiveMediaMatching.speciesSuggestions(from: [a, b])
        #expect(all.first == "sea Turtle") // used twice; latest spelling wins
        #expect(all.count == 3)

        // Prefix matches any word, ignoring case.
        #expect(DiveMediaMatching.speciesSuggestions(from: [a, b], matching: "ray") == ["Manta ray"])
        #expect(DiveMediaMatching.speciesSuggestions(from: [a, b], matching: "TUR") == ["sea Turtle"])

        // Already on this dive: left out.
        let current = [SpeciesSighting(name: "Sea Turtle")]
        #expect(!DiveMediaMatching.speciesSuggestions(from: [a, b], excluding: current).contains("sea Turtle"))
    }

    @Test func speciesSuggestionsIgnoreAccents() {
        var a = dive(startingAfter: 0)
        a.species = [SpeciesSighting(name: "Mérou")]
        #expect(DiveMediaMatching.speciesSuggestions(from: [a], matching: "mer") == ["Mérou"])
    }

    @Test func sightingCountIsAtLeastOne() {
        #expect(SpeciesSighting(name: "x", count: 0).count == 1)
        #expect(SpeciesSighting(name: "x").count == nil)
    }

    // MARK: Dive JSON

    @Test func photosAndSpeciesRoundTrip() throws {
        var dive = SampleDives.morningReef
        dive.photos = [DivePhoto(takenAt: t0, caption: "Turtle", addedAt: t0, pixelWidth: 4000, pixelHeight: 3000)]
        let data = try JSONEncoder().encode(dive)
        let back = try JSONDecoder().decode(DiveLog.self, from: data)
        #expect(back == dive)
        #expect(back.photos.first?.aspectRatio == 4.0 / 3.0)
        #expect(back.species.count == 3)
    }

    @Test func olderDiveJSONWithoutMediaStillDecodes() throws {
        let json = #"{"id":"00000000-0000-0000-0000-000000000001","startTime":0}"#
        let dive = try JSONDecoder().decode(DiveLog.self, from: Data(json.utf8))
        #expect(dive.photos.isEmpty)
        #expect(dive.species.isEmpty)
    }

    @Test func photoSortsByTakenThenAdded() {
        let taken = DivePhoto(takenAt: t0, addedAt: t0.addingTimeInterval(999))
        let untimed = DivePhoto(addedAt: t0.addingTimeInterval(5))
        #expect(taken.sortDate == t0)
        #expect(untimed.sortDate == t0.addingTimeInterval(5))
    }
}
