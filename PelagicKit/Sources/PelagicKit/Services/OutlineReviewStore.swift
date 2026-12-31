import Foundation
import Observation

/// What the team decided about one dive site's outline.
public struct OutlineDecision: Codable, Sendable, Equatable {
    public enum Verdict: String, Codable, Sendable {
        /// The outline is right as it is.
        case approved
        /// A new or adjusted outline.
        case changed
        /// No outline: the site goes back to a pin or circle.
        case removed
    }

    public var siteID: UUID
    public var countryCode: String
    public var name: String
    public var verdict: Verdict
    /// The outline wanted, in the stored form (closed rings). Empty when removed.
    public var rings: [[Coordinate]]
    /// The outline the app showed at the time, so an old decision never
    /// overwrites an outline that changed since. Empty when there was none.
    public var basis: [[Coordinate]]
    public var note: String
    public var decidedAt: Date
    /// When it went out in a submission file. Nil: not yet.
    public var submittedAt: Date?

    /// Works out the verdict from what was on screen.
    public init(site: RegistrySite, shape: OutlineShape, note: String = "", decidedAt: Date = .now) {
        let current = OutlineShape(site.outline)
        siteID = site.id
        countryCode = site.countryCode
        name = site.name
        verdict = shape.matches(current) ? .approved : shape.isEmpty ? .removed : .changed
        rings = shape.closedRings
        basis = current.closedRings
        self.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        self.decidedAt = decidedAt
    }

    private enum CodingKeys: String, CodingKey {
        case siteID, countryCode, name, rings, basis, note, decidedAt, submittedAt
        case verdict = "decision"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        siteID = try c.decode(UUID.self, forKey: .siteID)
        countryCode = try c.decode(String.self, forKey: .countryCode)
        name = try c.decode(String.self, forKey: .name)
        verdict = try c.decode(Verdict.self, forKey: .verdict)
        rings = try Self.coordinates(c.decode([[[Double]]].self, forKey: .rings))
        basis = try Self.coordinates(c.decode([[[Double]]].self, forKey: .basis))
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        decidedAt = try c.decode(Date.self, forKey: .decidedAt)
        submittedAt = try c.decodeIfPresent(Date.self, forKey: .submittedAt)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(siteID, forKey: .siteID)
        try c.encode(countryCode, forKey: .countryCode)
        try c.encode(name, forKey: .name)
        try c.encode(verdict, forKey: .verdict)
        try c.encode(Self.pairs(rings), forKey: .rings)
        try c.encode(Self.pairs(basis), forKey: .basis)
        try c.encode(note, forKey: .note)
        try c.encode(decidedAt, forKey: .decidedAt)
        try c.encodeIfPresent(submittedAt, forKey: .submittedAt)
    }

    /// [latitude, longitude] pairs, as in `RegistrySite.outline`.
    private static func pairs(_ rings: [[Coordinate]]) -> [[[Double]]] { rings.map { $0.map { [$0.latitude, $0.longitude] } } }
    private static func coordinates(_ rings: [[[Double]]]) -> [[Coordinate]] {
        rings.map { $0.compactMap { $0.count == 2 ? Coordinate(latitude: $0[0], longitude: $0[1]) : nil } }
    }
}

/// A file of outline decisions, read by
/// scripts/dive-sites/apply-outline-submission.py.
public struct OutlineSubmission: Codable, Sendable, Equatable {
    public static let formatName = "pelagic-outlines"
    public var format = Self.formatName
    public var version = 1
    public var createdAt: Date
    public var outlines: [OutlineDecision]

    public init(createdAt: Date, outlines: [OutlineDecision]) {
        self.createdAt = createdAt
        self.outlines = outlines
    }

    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> OutlineSubmission {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(OutlineSubmission.self, from: data)
    }
}

/// Where a site stands in the outline review.
public enum OutlineStatus: Sendable, Equatable {
    /// Has an outline nobody looked at yet, or it changed since.
    case toCheck
    /// No outline, and none drawn.
    case noOutline
    case approved
    /// Drawn, adjusted or removed; waiting to be in the app.
    case changed
    /// The app now shows the outline that was drawn.
    case added

    public var isChecked: Bool { self == .approved || self == .changed || self == .added }
}

/// The team's outline decisions, kept on this device until they are
/// submitted as a file (Serge, 2026-12-31). Needs no account or signal.
@MainActor
@Observable
public final class OutlineReviewStore {
    private struct Saved: Codable {
        var decisions: [OutlineDecision]
        var lastFile: String?
    }

    public private(set) var decisions: [UUID: OutlineDecision] = [:]
    /// The last file `submit` wrote.
    public private(set) var lastSubmission: URL?
    /// The last read or write error. Decisions stay in memory either way.
    public private(set) var saveError: String?

    private let fileURL: URL
    private let submissionsFolder: URL

    /// - Parameters:
    ///   - directory: keeps `decisions.json`.
    ///   - submissionsFolder: gets one file per submission.
    public init(directory: URL, submissionsFolder: URL) {
        fileURL = directory.appending(path: "decisions.json")
        self.submissionsFolder = submissionsFolder
        guard let data = try? Data(contentsOf: fileURL) else { return }
        do {
            let saved = try JSONDecoder().decode(Saved.self, from: data)
            decisions = Dictionary(saved.decisions.map { ($0.siteID, $0) }, uniquingKeysWith: { _, last in last })
            lastSubmission = saved.lastFile.map { submissionsFolder.appending(path: $0) }
                .flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
        } catch {
            // Set aside, not overwritten: it may hold hours of drawing.
            let aside = directory.appending(path: "decisions-unreadable-\(Int(Date.now.timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: fileURL, to: aside)
            saveError = String(localized: "Your earlier outline work couldn't be read. A copy was kept.")
        }
    }

    public static func live() -> OutlineReviewStore {
        let files = FileManager.default
        let support = (try? files.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)) ?? files.temporaryDirectory
        let documents = (try? files.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)) ?? files.temporaryDirectory
        return OutlineReviewStore(directory: support.appending(path: "OutlineReview", directoryHint: .isDirectory),
                                  submissionsFolder: documents.appending(path: "Outline Submissions", directoryHint: .isDirectory))
    }

    /// A fresh empty folder, for previews and tests.
    public static func temporary(_ decisions: [OutlineDecision] = []) -> OutlineReviewStore {
        let folder = FileManager.default.temporaryDirectory.appending(path: "OutlineReview-\(UUID().uuidString)", directoryHint: .isDirectory)
        let store = OutlineReviewStore(directory: folder, submissionsFolder: folder.appending(path: "Submissions", directoryHint: .isDirectory))
        for decision in decisions { store.save(decision) }
        return store
    }

    public func status(of site: RegistrySite) -> OutlineStatus {
        let current = OutlineShape(site.outline)
        let open: OutlineStatus = current.isEmpty ? .noOutline : .toCheck
        guard let decision = decisions[site.id] else { return open }
        if OutlineShape(decision.rings).matches(current) { return decision.verdict == .approved ? .approved : .added }
        return OutlineShape(decision.basis).matches(current) ? .changed : open
    }

    /// Where editing a site starts: the outline drawn earlier if it still
    /// waits to be added, else what the app shows.
    public func edit(for site: RegistrySite) -> OutlineEdit {
        let original = OutlineShape(site.outline)
        guard status(of: site) == .changed, let decision = decisions[site.id] else { return OutlineEdit(original: original) }
        return OutlineEdit(original: original, shape: OutlineShape(decision.rings))
    }

    /// Decisions not sent yet, by site name.
    public var unsubmitted: [OutlineDecision] {
        decisions.values.filter { $0.submittedAt == nil }.sorted { ($0.name, $0.countryCode) < ($1.name, $1.countryCode) }
    }

    public func save(_ decision: OutlineDecision) {
        decisions[decision.siteID] = decision
        write()
    }

    /// Forgets what was decided, as if the site was never opened.
    public func discard(siteID: UUID) {
        decisions[siteID] = nil
        write()
    }

    /// Writes everything new to a file and marks it as sent.
    /// - Returns: the file, or nil when there was nothing to send or it
    ///   couldn't be written (`saveError`).
    @discardableResult
    public func submit(now: Date = .now) -> URL? {
        let waiting = unsubmitted
        guard !waiting.isEmpty else { return nil }
        let stamp = now.formatted(.iso8601.timeSeparator(.omitted).dateSeparator(.dash))
        let url = submissionsFolder.appending(path: "outlines-\(stamp).json")
        do {
            try FileManager.default.createDirectory(at: submissionsFolder, withIntermediateDirectories: true)
            try OutlineSubmission(createdAt: now, outlines: waiting).data().write(to: url, options: .atomic)
        } catch {
            saveError = String(localized: "The outlines couldn't be saved to a file. \(error.localizedDescription)")
            return nil
        }
        for decision in waiting { decisions[decision.siteID]?.submittedAt = now }
        lastSubmission = url
        write()
        return url
    }

    private func write() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let saved = Saved(decisions: decisions.values.sorted { $0.siteID.uuidString < $1.siteID.uuidString }, lastFile: lastSubmission?.lastPathComponent)
            try JSONEncoder().encode(saved).write(to: fileURL, options: .atomic)
            saveError = nil
        } catch {
            saveError = String(localized: "Your outline work couldn't be saved. \(error.localizedDescription)")
        }
    }
}
