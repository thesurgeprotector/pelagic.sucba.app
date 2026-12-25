import Foundation
import Observation

/// Finds the text on a photo of a page. The app uses Apple's on-device
/// reader; tests pass fixed pages.
public protocol PaperPageReader: Sendable {
    func read(_ image: Data) async throws -> PaperPage
}

/// Walks through a logbook scan: read the pages, let the diver check each
/// dive against its page, save. The screens only draw this.
///
/// Rules (the spec other platforms follow):
/// - Only dives the diver has checked are saved.
/// - A dive without a date can't be checked off.
/// - A page that can't be read is counted and skipped; the others go on.
/// - A site name the diver has logged before brings its place and pin, also
///   when one letter was misread (then it is marked).
/// - Page photos are kept in memory for checking and never saved or sent.
@MainActor
@Observable
public final class PaperLogScan {
    public enum Phase: Equatable {
        case choosing
        case reading(done: Int, total: Int)
        case review
        case nothingFound
        case saveFailed(String)
        case saved(Int)
    }

    public private(set) var phase: Phase = .choosing
    public private(set) var pages: [Data] = []
    public var drafts: [PaperLogDraft] = []
    /// Pages with no dive on them, counted from 0.
    public private(set) var emptyPages: [Int] = []

    private let reader: any PaperPageReader
    private let units: UnitPreferences
    private let dayFirst: Bool
    private let existingDives: @MainActor () throws -> [DiveLog]
    private let saveDives: @MainActor ([DiveLog]) throws -> Void
    private let now: @MainActor () -> Date
    @ObservationIgnored private var task: Task<Void, Never>?

    public init(
        reader: any PaperPageReader,
        units: UnitPreferences,
        dayFirst: Bool,
        existingDives: @escaping @MainActor () throws -> [DiveLog],
        saveDives: @escaping @MainActor ([DiveLog]) throws -> Void,
        now: @escaping @MainActor () -> Date = { .now }
    ) {
        self.reader = reader
        self.units = units
        self.dayFirst = dayFirst
        self.existingDives = existingDives
        self.saveDives = saveDives
        self.now = now
    }

    /// For previews: starts in the given state and reads nothing.
    public static func preview(_ phase: Phase, drafts: [PaperLogDraft] = [], pages: [Data] = [], emptyPages: [Int] = []) -> PaperLogScan {
        let scan = PaperLogScan(reader: BlankReader(), units: .metric, dayFirst: true, existingDives: { [] }, saveDives: { _ in })
        scan.phase = phase
        scan.drafts = drafts
        scan.pages = pages
        scan.emptyPages = emptyPages
        return scan
    }

    /// Whether a locale writes 3 April as 03/04.
    public nonisolated static func dayFirst(in locale: Locale) -> Bool {
        let pattern = DateFormatter.dateFormat(fromTemplate: "dMyyyy", options: 0, locale: locale) ?? "d/M/yyyy"
        guard let day = pattern.firstIndex(of: "d"), let month = pattern.firstIndex(of: "M") else { return true }
        return day < month
    }

    /// The order chosen in Settings, else the locale's.
    public nonisolated static func dayFirst(_ preferences: DateTimePreferences, locale: Locale = .current) -> Bool {
        switch preferences.dateOrder {
        case .dayMonthYear: true
        case .monthDayYear: false
        case .system, .yearMonthDay: dayFirst(in: locale)
        }
    }

    // MARK: Steps

    public func read(_ images: [Data]) {
        guard !images.isEmpty else { return }
        cancel()
        pages = images
        phase = .reading(done: 0, total: images.count)
        task = Task { [weak self, reader] in
            var read: [PaperPage] = []
            for (index, image) in images.enumerated() {
                let page = try? await reader.read(image)
                guard !Task.isCancelled else { return }
                read.append(page ?? PaperPage(texts: []))
                self?.phase = .reading(done: index + 1, total: images.count)
            }
            self?.finish(read)
        }
    }

    /// Back to choosing pages.
    public func startOver() {
        cancel()
        pages = []
        drafts = []
        emptyPages = []
        phase = .choosing
    }

    public func cancel() {
        task?.cancel()
        task = nil
    }

    // MARK: Review

    public var checked: [PaperLogDraft] { drafts.filter { $0.status == .checked } }

    /// The next dive to look at after `id`, wrapping round to the first.
    public func nextToCheck(after id: UUID? = nil) -> UUID? {
        let start = id.flatMap { id in drafts.firstIndex { $0.id == id } }.map { $0 + 1 } ?? 0
        return (drafts[start...] + drafts[..<start]).first { $0.status == .toCheck }?.id
    }

    public func draft(_ id: UUID) -> PaperLogDraft? { drafts.first { $0.id == id } }

    public func change(_ id: UUID, _ body: (inout PaperLogDraft) -> Void) {
        guard let index = drafts.firstIndex(where: { $0.id == id }) else { return }
        body(&drafts[index])
    }

    /// Ticks a dive off, unless it still has no date.
    public func markChecked(_ id: UUID) {
        change(id) { if !$0.needsDate { $0.status = .checked } }
    }

    public func skip(_ id: UUID) { change(id) { $0.status = .skipped } }

    /// Adds the checked dives to the log.
    public func save() {
        let dives = checked.map(\.dive)
        guard !dives.isEmpty else { return }
        do {
            try saveDives(DiveImport.forLogging(dives))
            pages = []
            drafts = []
            phase = .saved(dives.count)
        } catch {
            phase = .saveFailed(error.localizedDescription)
        }
    }

    /// After a failed save, back to the list with nothing lost.
    public func backToReview() { phase = .review }

    /// Waits for the running step. For tests.
    func waitUntilIdle() async { await task?.value }

    // MARK: Private

    private func finish(_ read: [PaperPage]) {
        let existing = (try? existingDives()) ?? []
        let sites = PastDiveSites(dives: existing).sites
        drafts = PaperLogParser.drafts(from: read, units: units, dayFirst: dayFirst, now: now()).map { draft in
            var draft = draft
            if let known = sites.first(where: { DiveSites.key($0.name) == DiveSites.key(draft.dive.location.siteName) }) {
                draft.dive.location = known.location
            } else if let name = PaperLogNames.misread(draft.dive.location.siteName, among: sites.map(\.name)),
                      let known = sites.first(where: { $0.name == name }) {
                draft.dive.location = known.location
                draft.doubts[.site] = .corrected
            }
            draft.mayBeLogged = !draft.needsDate && existing.contains {
                PaperLogMatching.looksTheSame(draft.dive, timeKnown: draft.doubts[.time] != .missing, $0)
            }
            return draft
        }
        let used = Set(drafts.map(\.page))
        emptyPages = read.indices.filter { !used.contains($0) }
        phase = drafts.isEmpty ? .nothingFound : .review
    }
}

private struct BlankReader: PaperPageReader {
    func read(_ image: Data) async throws -> PaperPage { PaperPage(texts: []) }
}
