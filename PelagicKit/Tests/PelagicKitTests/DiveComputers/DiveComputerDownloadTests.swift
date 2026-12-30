import Foundation
import Testing
@testable import PelagicKit

/// Plays back events instead of using a radio.
private final class ScriptedConnector: DiveComputerConnector, @unchecked Sendable {
    var nearby: [[NearbyDiveComputer]] = []
    var events: [DiveComputerEvent] = []
    var error: DiveComputerError?
    private(set) var askedAfter: [String?] = []

    func nearbyComputers() -> AsyncThrowingStream<[NearbyDiveComputer], any Error> {
        AsyncThrowingStream { stream in
            nearby.forEach { stream.yield($0) }
            stream.finish(throwing: error)
        }
    }

    func download(from computer: NearbyDiveComputer, after knownFingerprint: String?) -> AsyncThrowingStream<DiveComputerEvent, any Error> {
        askedAfter.append(knownFingerprint)
        return AsyncThrowingStream { stream in
            events.forEach { stream.yield($0) }
            stream.finish(throwing: error)
        }
    }
}

private let computer = NearbyDiveComputer(id: "peripheral-1", vendor: "Shearwater", model: "Peregrine TX")
private let info = DiveComputerInfo(vendor: "Shearwater", model: "Peregrine TX", serialNumber: "SAMPLE01")

private func dive(_ fingerprint: String, day: Int) -> DownloadedDive {
    DownloadedDive(fingerprint: fingerprint, start: .clockTime(year: 2026, month: 5, day: day, hour: 9, minute: 0, second: 0), maxDepthMeters: 18)
}

@MainActor
private final class Harness {
    let connector = ScriptedConnector()
    let known: KnownDiveComputers
    var log: [DiveLog] = []
    var saveError: (any Error)?
    private(set) var download: DiveComputerDownload!

    init() {
        let suite = "DiveComputerDownloadTests.\(UUID().uuidString)"
        known = KnownDiveComputers(defaults: UserDefaults(suiteName: suite)!)
        download = DiveComputerDownload(
            connector: connector, known: known,
            existingDives: { [unowned self] in log },
            saveDives: { [unowned self] dives in
                if let saveError { throw saveError }
                log += dives
            },
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
    }

    func run(_ events: [DiveComputerEvent], error: DiveComputerError? = nil, everything: Bool = false) async {
        connector.events = events
        connector.error = error
        download.download(from: computer, everything: everything)
        await download.waitUntilIdle()
    }

    func review() throws -> DiveComputerDownload.Review {
        guard case .review(let review) = download.phase else {
            Issue.record("Expected a review, got \(download.phase)")
            throw CancellationError()
        }
        return review
    }
}

@MainActor
struct DiveComputerDownloadTests {
    @Test func listsNearbyComputers() async {
        let h = Harness()
        h.connector.nearby = [[], [computer]]
        h.download.search()
        await h.download.waitUntilIdle()
        #expect(h.download.phase == .searching([computer]))
    }

    @Test func saysWhenBluetoothIsOff() async {
        let h = Harness()
        h.connector.error = .bluetoothOff
        h.download.search()
        await h.download.waitUntilIdle()
        #expect(h.download.phase == .failed(.bluetoothOff))
    }

    @Test func savesNothingUntilConfirmed() async throws {
        let h = Harness()
        await h.run([.identified(info), .progress(0.5), .dive(dive("02", day: 2)), .dive(dive("01", day: 1)), .progress(1)])
        let review = try h.review()
        #expect(review.info == info)
        #expect(review.new.map { $0.source.computer?.fingerprint } == ["01", "02"]) // oldest first
        #expect(h.log.isEmpty)
        #expect(h.known[computer.id] == nil)

        h.download.save(review)
        #expect(h.download.phase == .saved(2))
        #expect(h.log.count == 2)
        #expect(h.known[computer.id]?.lastFingerprint == "02") // the newest
    }

    @Test func nextDownloadAsksOnlyForNewerDives() async throws {
        let h = Harness()
        #expect(!h.download.hasDownloaded(from: computer))
        await h.run([.identified(info), .dive(dive("01", day: 1))])
        h.download.save(try h.review())
        #expect(h.download.hasDownloaded(from: computer))

        await h.run([.identified(info)])
        #expect(try h.review().new.isEmpty)
        #expect(h.known[computer.id]?.lastFingerprint == "01") // kept when nothing new came

        await h.run([.identified(info), .dive(dive("01", day: 1))], everything: true)
        #expect(try h.review().duplicates == 1)
        #expect(h.connector.askedAfter == [nil, "01", nil])
    }

    @Test func aDroppedConnectionKeepsTheDivesButStartsOverNextTime() async throws {
        let h = Harness()
        await h.run([.identified(info), .dive(dive("03", day: 3))], error: .connectionLost)
        let review = try h.review()
        #expect(review.interruption == .connectionLost)
        h.download.save(review)
        #expect(h.log.count == 1)
        #expect(h.known[computer.id] == nil) // older dives are still waiting

        await h.run([.identified(info), .dive(dive("03", day: 3)), .dive(dive("02", day: 2))])
        let second = try h.review()
        #expect(second.new.map { $0.source.computer?.fingerprint } == ["02"])
        #expect(second.duplicates == 1)
        #expect(h.connector.askedAfter == [nil, nil])
    }

    @Test func failsWhenNothingArrived() async {
        let h = Harness()
        await h.run([.identified(info)], error: .protocolProblem)
        #expect(h.download.phase == .failed(.protocolProblem))
    }

    @Test func aFailedSaveIsNotRemembered() async throws {
        let h = Harness()
        await h.run([.identified(info), .dive(dive("01", day: 1))])
        h.saveError = CocoaError(.fileWriteOutOfSpace)
        h.download.save(try h.review())
        guard case .saveFailed = h.download.phase else { Issue.record("Expected saveFailed"); return }
        #expect(h.known[computer.id] == nil)
    }

    @Test func countsUnreadableDives() async throws {
        let h = Harness()
        let noClock = DownloadedDive(fingerprint: "02", start: .clockTime(year: 2026, month: 0, day: 0, hour: 0, minute: 0, second: 0))
        await h.run([.identified(info), .unreadableDive, .dive(noClock), .dive(dive("01", day: 1))])
        let review = try h.review()
        #expect(review.unreadable == 2)
        #expect(review.new.count == 1)
    }

    @Test func remembersComputersAcrossLaunches() {
        let defaults = UserDefaults(suiteName: "KnownDiveComputersTests.\(UUID().uuidString)")!
        let entry = KnownDiveComputer(id: "p", info: info, lastFingerprint: "01", lastDownload: Date(timeIntervalSince1970: 0))
        KnownDiveComputers(defaults: defaults).remember(entry)
        var newer = entry
        newer.lastFingerprint = "02"
        KnownDiveComputers(defaults: defaults).remember(newer)
        #expect(KnownDiveComputers(defaults: defaults).all == [newer])
    }
}
