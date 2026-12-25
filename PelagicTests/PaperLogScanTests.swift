import Foundation
import Testing
import PelagicKit
@testable import Pelagic

/// The whole way through: a drawn page, Apple's text recognition, the parser.
struct PaperLogScanTests {
    private func drafts(_ page: SamplePaperPages.Page) async throws -> [PaperLogDraft] {
        let image = try #require(VisionPageReader.prepared(SamplePaperPages.draw(page)))
        let read = try await VisionPageReader().read(image)
        return PaperLogParser.drafts(from: [read], units: .imperial, dayFirst: false)
    }

    private func close(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 0.1 } ?? false }

    @Test func readsBoxesWithValuesUnderLabels() async throws {
        let draft = try #require(try await drafts(SamplePaperPages.boxes).first)
        let dive = draft.dive
        #expect(dive.startTime == ISO8601DateFormatter().date(from: "2015-06-14T09:40:00Z"))
        #expect(dive.location.siteName == "Sample Wall")
        #expect(dive.details.durationSeconds == 2700)
        #expect(close(dive.details.maxDepthMeters, 21.9))
        #expect(close(dive.gas.primary?.startPressureBar, 206.8))
        #expect(close(dive.gas.primary?.endPressureBar, 48.3))
        #expect(close(dive.gear.weightKilograms, 6.35))
        #expect(draft.doubts[.weight] == nil)
        #expect(dive.people.buddies == ["Alex Sample"])
        #expect(dive.notes.text.contains("turtles"))
    }

    @Test func readsTwoFormsOnAPage() async throws {
        let dives = try await drafts(SamplePaperPages.twoForms).map(\.dive)
        #expect(dives.map(\.location.siteName) == ["Sample Reef", "Sample Arch"])
        #expect(dives.map(\.details.maxDepthMeters) == [18.5, 24])
        #expect(dives.map(\.details.durationSeconds) == [2820, 2340])
        #expect(dives.map(\.gas.primary?.endPressureBar) == [60, 50])
    }

    /// Pages in, checked dives in the log.
    @MainActor
    @Test func addsCheckedDivesToTheLog() async throws {
        let env = AppEnvironment.preview(dives: [])
        let scan = PaperLogScan(reader: VisionPageReader(), units: .imperial, dayFirst: false,
                                existingDives: { try env.dives.allDives() }, saveDives: { try env.saveImported($0) })
        scan.read(SamplePaperPages.all)
        while case .reading = scan.phase { try await Task.sleep(for: .milliseconds(100)) }
        #expect(scan.drafts.count == 6)
        scan.drafts.map(\.id).forEach(scan.markChecked)
        scan.save()
        #expect(scan.phase == .saved(6))
        #expect(try env.dives.allDives().count == 6)
    }

    @Test func readsATable() async throws {
        let dives = try await drafts(SamplePaperPages.table).map(\.dive)
        #expect(dives.map(\.details.maxDepthMeters) == [18, 12, 31])
        #expect(dives.map(\.details.durationSeconds) == [2700, 3120, 2280])
    }
}
