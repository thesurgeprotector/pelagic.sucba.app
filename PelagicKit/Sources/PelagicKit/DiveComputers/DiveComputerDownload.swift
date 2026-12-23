import Foundation
import Observation

/// Walks through a dive computer download: find the computer, download,
/// show what's new, save. The screen only draws `phase`.
///
/// Rules (the spec other platforms follow):
/// - Nothing is saved until the diver confirms.
/// - Dives already in the log are skipped (`ImportDeduplication`).
/// - The computer's newest dive is remembered only after the download
///   finished *and* the dives are safely in the log. Computers send the
///   newest dive first, so remembering it any earlier would lose the older
///   dives behind an interrupted download for good.
/// - If the connection drops partway, the dives that arrived can still be
///   saved, and the next download starts over and skips them.
@MainActor
@Observable
public final class DiveComputerDownload {
    public enum Phase: Equatable {
        case idle
        case searching([NearbyDiveComputer])
        case connecting(NearbyDiveComputer)
        case downloading(NearbyDiveComputer, progress: Double, dives: Int)
        case review(Review)
        case failed(DiveComputerError)
        /// Saving to the log failed; the message is the store's own.
        case saveFailed(String)
        case saved(Int)
    }

    public struct Review: Equatable, Sendable {
        public var computer: NearbyDiveComputer
        public var info: DiveComputerInfo
        public var new: [DiveLog]
        public var duplicates: Int
        /// Dives the computer sent that couldn't be read.
        public var unreadable: Int
        /// Set when the connection dropped before every dive arrived.
        public var interruption: DiveComputerError?
        /// The newest dive the computer sent.
        var newestFingerprint: String?

        public init(computer: NearbyDiveComputer, info: DiveComputerInfo, new: [DiveLog], duplicates: Int = 0, unreadable: Int = 0, interruption: DiveComputerError? = nil, newestFingerprint: String? = nil) {
            self.computer = computer
            self.info = info
            self.new = new
            self.duplicates = duplicates
            self.unreadable = unreadable
            self.interruption = interruption
            self.newestFingerprint = newestFingerprint
        }
    }

    public private(set) var phase: Phase = .idle

    private let connector: any DiveComputerConnector
    private let known: KnownDiveComputers
    private let existingDives: @MainActor () throws -> [DiveLog]
    private let saveDives: @MainActor ([DiveLog]) throws -> Void
    private let now: @MainActor () -> Date
    @ObservationIgnored private var task: Task<Void, Never>?

    public init(
        connector: any DiveComputerConnector,
        known: KnownDiveComputers,
        existingDives: @escaping @MainActor () throws -> [DiveLog],
        saveDives: @escaping @MainActor ([DiveLog]) throws -> Void,
        now: @escaping @MainActor () -> Date = { .now }
    ) {
        self.connector = connector
        self.known = known
        self.existingDives = existingDives
        self.saveDives = saveDives
        self.now = now
    }

    /// For previews: starts in the given phase and never touches Bluetooth.
    public static func preview(_ phase: Phase) -> DiveComputerDownload {
        let download = DiveComputerDownload(connector: SilentConnector(), known: KnownDiveComputers(defaults: UserDefaults(suiteName: "preview") ?? .standard), existingDives: { [] }, saveDives: { _ in })
        download.phase = phase
        return download
    }

    // MARK: Steps

    public func search() {
        stop()
        phase = .searching([])
        let stream = connector.nearbyComputers()
        task = Task { [weak self] in
            do {
                for try await computers in stream {
                    guard !Task.isCancelled else { return }
                    self?.phase = .searching(computers)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.phase = .failed(Self.problem(error))
            }
        }
    }

    /// - Parameter everything: also ask for dives sent before (a dive was
    ///   deleted here, or an earlier download was discarded).
    public func download(from computer: NearbyDiveComputer, everything: Bool = false) {
        stop()
        phase = .connecting(computer)
        let stream = connector.download(from: computer, after: everything ? nil : known[computer.id]?.lastFingerprint)
        task = Task { [weak self] in await self?.receive(stream, from: computer) }
    }

    /// Saves the new dives.
    public func save(_ review: Review) {
        do {
            if !review.new.isEmpty { try saveDives(DiveImport.forLogging(review.new)) }
            rememberIfComplete(review)
            phase = .saved(review.new.count)
        } catch {
            phase = .saveFailed(error.localizedDescription)
        }
    }

    /// Stops searching or downloading and disconnects.
    public func stop() {
        task?.cancel()
        task = nil
    }

    /// Whether a download from this computer would only ask for newer dives.
    public func hasDownloaded(from computer: NearbyDiveComputer) -> Bool {
        known[computer.id]?.lastFingerprint != nil
    }

    /// Waits for the running step. For tests.
    func waitUntilIdle() async { await task?.value }

    // MARK: Private

    private func receive(_ stream: AsyncThrowingStream<DiveComputerEvent, any Error>, from computer: NearbyDiveComputer) async {
        var info = DiveComputerInfo(vendor: computer.vendor, model: computer.model)
        var received: [DownloadedDive] = []
        var unreadable = 0
        var progress = 0.0
        var interruption: DiveComputerError?
        do {
            for try await event in stream {
                guard !Task.isCancelled else { return }
                switch event {
                case .identified(let identified): info = identified
                case .progress(let value): progress = max(progress, min(1, max(0, value)))
                case .dive(let dive): received.append(dive)
                case .unreadableDive: unreadable += 1
                }
                phase = .downloading(computer, progress: progress, dives: received.count)
            }
        } catch {
            interruption = Self.problem(error)
        }
        guard !Task.isCancelled else { return }
        if let interruption, received.isEmpty {
            phase = .failed(interruption)
            return
        }

        let dives = received.compactMap { DownloadedDiveConversion.diveLog(from: $0, computer: info) }
        unreadable += received.count - dives.count
        do {
            let split = ImportDeduplication.split(dives, existing: try existingDives())
            let review = Review(
                computer: computer,
                info: info,
                new: split.new.sorted { $0.startTime < $1.startTime },
                duplicates: split.duplicates.count,
                unreadable: unreadable,
                interruption: interruption,
                newestFingerprint: received.first?.fingerprint
            )
            // Nothing to confirm: every dive is already in the log.
            if review.new.isEmpty { rememberIfComplete(review) }
            phase = .review(review)
        } catch {
            phase = .saveFailed(error.localizedDescription)
        }
    }

    private func rememberIfComplete(_ review: Review) {
        // Unreadable dives don't hold this back, or every later download would
        // start from scratch. The diver is told, and can download everything again.
        guard review.interruption == nil else { return }
        known.remember(KnownDiveComputer(
            id: review.computer.id,
            info: review.info,
            lastFingerprint: review.newestFingerprint ?? known[review.computer.id]?.lastFingerprint,
            lastDownload: now()
        ))
    }

    private static func problem(_ error: any Error) -> DiveComputerError {
        error as? DiveComputerError ?? .connectionLost
    }
}

/// Finds nothing. For previews.
private struct SilentConnector: DiveComputerConnector {
    func nearbyComputers() -> AsyncThrowingStream<[NearbyDiveComputer], any Error> { AsyncThrowingStream { _ in } }
    func download(from computer: NearbyDiveComputer, after knownFingerprint: String?) -> AsyncThrowingStream<DiveComputerEvent, any Error> { AsyncThrowingStream { _ in } }
}
