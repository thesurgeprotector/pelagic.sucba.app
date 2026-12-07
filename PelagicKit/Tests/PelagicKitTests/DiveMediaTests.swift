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

    private func logged(_ names: [String], at location: DiveLocation, minutes: Double) -> DiveLog {
        var result = dive(startingAfter: minutes)
        result.location = location
        result.species = names.map { SpeciesSighting(name: $0) }
        return result
    }

    private let site = DiveLocation(siteName: "Sample Reef", region: "Sample Bay", countryCode: "PH")
    private let sameArea = DiveLocation(siteName: "Other Reef", region: "sample bay", countryCode: "PH")
    private let sameCountry = DiveLocation(siteName: "Far Reef", region: "Far Bay", countryCode: "PH")
    private let abroad = DiveLocation(siteName: "Abroad Reef", countryCode: "MX")

    @Test func noTextRanksSiteThenAreaThenCountry() {
        let history = [
            logged(["Nudibranch", "Nudibranch"], at: sameCountry, minutes: 0),
            logged(["Frogfish"], at: sameArea, minutes: 100),
            logged(["Sea turtle"], at: site, minutes: 200),
            logged(["Whale shark"], at: abroad, minutes: 300),
        ]
        var current = DiveLog(startTime: t0.addingTimeInterval(9_999))
        current.location = site
        let names = DiveMediaMatching.speciesSuggestions(for: current, from: history)
        #expect(names == ["Sea turtle", "Frogfish", "Nudibranch"])
    }

    @Test func noLocationMeansSearchOnly() {
        let history = [logged(["Sea turtle"], at: site, minutes: 0)]
        let current = DiveLog(startTime: t0.addingTimeInterval(9_999))
        #expect(DiveMediaMatching.speciesSuggestions(for: current, from: history).isEmpty)
        #expect(DiveMediaMatching.speciesSuggestions(for: current, from: history, matching: "tur") == ["Sea turtle"])
    }

    @Test func typingMatchesAnyWordAndAccents() {
        let history = [logged(["Manta ray", "Mérou", "sea Turtle"], at: abroad, minutes: 0), logged(["Sea turtle"], at: abroad, minutes: 100)]
        let current = DiveLog(startTime: t0.addingTimeInterval(9_999))
        #expect(DiveMediaMatching.speciesSuggestions(for: current, from: history, matching: "RAY") == ["Manta ray"])
        #expect(DiveMediaMatching.speciesSuggestions(for: current, from: history, matching: "mer") == ["Mérou"])
        // Latest spelling wins.
        #expect(DiveMediaMatching.speciesSuggestions(for: current, from: history, matching: "tur") == ["Sea turtle"])
    }

    @Test func atMostFiveAndNotAlreadyOnTheDive() {
        let names = ["Angelfish", "Butterflyfish", "Clownfish", "Damselfish", "Eel", "Frogfish", "Goby"]
        let history = [logged(names, at: site, minutes: 0)]
        var current = DiveLog(startTime: t0.addingTimeInterval(9_999))
        current.location = site
        current.species = [SpeciesSighting(name: "angelfish")]
        let result = DiveMediaMatching.speciesSuggestions(for: current, from: history)
        #expect(result.count == 5)
        #expect(!result.contains("Angelfish"))
    }

    @Test func catalogFillsAfterYourOwnLogs() {
        let history = [logged(["Sea turtle"], at: abroad, minutes: 0)]
        let catalog = ListSpeciesCatalog(names: ["Green sea turtle (sample)", "Sea turtle", "Hawksbill turtle (sample)", "Grouper (sample)"])
        let current = DiveLog(startTime: t0.addingTimeInterval(9_999))
        let result = DiveMediaMatching.speciesSuggestions(for: current, from: history, matching: "turt", catalog: catalog)
        // Own name first, catalog duplicates skipped.
        #expect(result == ["Sea turtle", "Green sea turtle (sample)", "Hawksbill turtle (sample)"])
        // No text: the catalog is not used.
        #expect(DiveMediaMatching.speciesSuggestions(for: current, from: history, catalog: catalog).isEmpty)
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

    @Test func photoRecordsWithoutKindReadAsPhotos() throws {
        let json = #"{"id":"00000000-0000-0000-0000-000000000009","caption":"x","addedAt":0}"#
        let photo = try JSONDecoder().decode(DivePhoto.self, from: Data(json.utf8))
        #expect(photo.kind == .photo)
        let video = DivePhoto(kind: .video, libraryAssetID: "a", durationSeconds: 12)
        #expect(try JSONDecoder().decode(DivePhoto.self, from: JSONEncoder().encode(video)) == video)
    }

    @Test func photoSortsByTakenThenAdded() {
        let taken = DivePhoto(takenAt: t0, addedAt: t0.addingTimeInterval(999))
        let untimed = DivePhoto(addedAt: t0.addingTimeInterval(5))
        #expect(taken.sortDate == t0)
        #expect(untimed.sortDate == t0.addingTimeInterval(5))
    }
}
