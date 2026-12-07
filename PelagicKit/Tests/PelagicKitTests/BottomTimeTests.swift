import Foundation
import Testing
@testable import PelagicKit

struct BottomTimeTests {
    private func samples(_ points: [(Double, Double)]) -> [DiveSample] {
        points.map { DiveSample(timeSeconds: $0.0, depthMeters: $0.1) }
    }

    @Test func startsAtDeepestEarlyPointAndEndsLastTimeWithinTenFeet() throws {
        // Deepest in the first 5 min: 18 m at 4:00. Within 10 ft (3.048 m)
        // means 14.952 m or deeper; the last such sample is at 30:00.
        let dive = samples([(0, 0), (120, 12), (240, 18), (600, 22), (1200, 16), (1800, 15), (1900, 12), (2400, 5), (2700, 0)])
        let bottom = try #require(BottomTime.fromSamples(dive))
        #expect(abs(bottom - 1560) < 0.001)
    }

    @Test func ignoresDepthsAfterFiveMinutesForTheStart() throws {
        // 30 m comes at 10 min; the start is the 12 m point at 5:00.
        let dive = samples([(0, 0), (300, 12), (600, 30), (900, 9.5), (1000, 8.9), (1500, 0)])
        let bottom = try #require(BottomTime.fromSamples(dive))
        #expect(abs(bottom - 600) < 0.001)
    }

    @Test func nilForShallowOrTooFewSamples() {
        #expect(BottomTime.fromSamples(samples([(0, 0), (60, 2), (120, 0)])) == nil)
        #expect(BottomTime.fromSamples(samples([(0, 10)])) == nil)
    }

    @Test func importFillsBottomTimeFromTheProfile() throws {
        let dive = try #require(try DiveImport.parse(Data(ImportFixtures.shearwaterUDDF.utf8), fileName: "dive.uddf").dives.first)
        // Deepest in the first 5 min is 14 m at 2:00, also the last within 10 ft.
        #expect(dive.details.bottomTimeSeconds == 0)
    }
}

struct DiverProfileTests {
    private func cert(_ agency: TrainingAgency, _ name: String, year: Int? = nil) -> Certification {
        Certification(course: TrainingCourse(agency: agency, name: name), issuedOn: year.map { Calendar(identifier: .gregorian).date(from: DateComponents(year: $0))! })
    }

    @Test func highestIsTheFurthestCoreCourse() {
        let profile = DiverProfile(certifications: [
            cert(.padi, "Open Water Diver", year: 2018),
            cert(.padi, "Deep Diver", year: 2022),
            cert(.padi, "Rescue Diver", year: 2020),
            cert(.padi, "Advanced Open Water Diver", year: 2019),
        ])
        #expect(profile.highestCertification?.course.name == "Rescue Diver")
        #expect(profile.sortedCertifications.map(\.course.name) == ["Rescue Diver", "Advanced Open Water Diver", "Open Water Diver", "Deep Diver"])
    }

    @Test func techRanksAboveRescueButBelowDivemaster() {
        let tec = cert(.padi, "Tec 45")
        #expect(tec.levelRank > cert(.padi, "Rescue Diver").levelRank)
        #expect(tec.levelRank < cert(.padi, "Master Scuba Diver").levelRank)
        #expect(cert(.other, "Anything").levelRank == 0)
    }

    @Test func newestWinsAmongEqualLevels() {
        let profile = DiverProfile(certifications: [cert(.padi, "Deep Diver", year: 2019), cert(.ssi, "Night Diving & Limited Visibility", year: 2023)])
        #expect(profile.highestCertification?.course.agency == .ssi)
    }

    @Test func decodesOlderOrPartialData() throws {
        let profile = try JSONDecoder().decode(DiverProfile.self, from: Data(#"{"name":"Sam"}"#.utf8))
        #expect(profile.name == "Sam")
        #expect(profile.certifications.isEmpty)
        #expect(!profile.hasPhoto)
    }

    @MainActor
    @Test func storeSavesAndReloads() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "profile-test-\(UUID().uuidString)")
        let store = DiverProfileStore(directory: folder)
        store.update { $0.name = "Sam Sample" }
        let card = cert(.gue, "GUE Fundamentals")
        store.upsert(card)
        var edited = card
        edited.number = "123"
        store.upsert(edited)
        let reloaded = DiverProfileStore(directory: folder)
        #expect(reloaded.profile.name == "Sam Sample")
        #expect(reloaded.profile.certifications == [edited])
        reloaded.deleteCertification(id: card.id)
        #expect(DiverProfileStore(directory: folder).profile.certifications.isEmpty)
    }
}
