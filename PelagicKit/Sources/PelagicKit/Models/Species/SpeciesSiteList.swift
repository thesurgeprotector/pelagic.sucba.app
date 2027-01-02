import Foundation

/// The "top species here" list for one category at one place and month,
/// with the data steps it took (Serge, 2026-12-12).
///
/// Research-grade sightings come first. While the month has fewer than
/// `thinBelow` reports for the category, the next source joins: all
/// sightings (unconfirmed ones and the diver's own logs), then historical
/// survey records. If the month is still thin, the list covers the whole
/// year instead and each species shows its trend. Places with fewer than
/// `limit` reported species are topped up with species whose range covers
/// the place, marked `inRangeOnly` (Serge, 2026-12-13: every dive site gets
/// the species in its range).
public struct SpeciesSiteList: Sendable, Equatable {
    public enum Step: Int, Sendable, Comparable, CaseIterable {
        /// Research-grade sightings for the month.
        case confirmed = 1
        /// Plus unconfirmed sightings and the diver's own logs.
        case allSightings = 2
        /// Plus historical survey records.
        case survey = 3
        /// All sources, all months.
        case yearRound = 4
        /// No reports near the place: species whose range covers it.
        case range = 5

        public static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
    }

    public struct Entry: Sendable, Equatable, Identifiable {
        public var id: String { profile.id }
        public var profile: SpeciesProfile
        /// Reports counted for the ranking (this month, or the year).
        public var count: Int
        /// All sources, this month.
        public var monthCount: Int
        public var yearCount: Int
        public var likelihood: Likelihood
        /// Where the place sits in the species' range, if inside it.
        public var rangeLevel: SpeciesRange.Level?
        /// No reports near the place; listed because its range covers it.
        public var inRangeOnly: Bool { count == 0 }
    }

    /// The reports area, nil when there are no reports near the place.
    public var area: SpeciesArea?
    /// The place the list is for.
    public var point: Coordinate
    public var category: String
    /// 1-12.
    public var month: Int
    public var step: Step
    /// Category reports after each step that ran, in order.
    public var stepTotals: [Step: Int]
    /// Top species, best first.
    public var entries: [Entry]

    public var isYearRound: Bool { step == .yearRound }

    /// Below this many reports a month counts as thin.
    public static let thinBelow = 10
    /// Serge: show only the top hits (up to 5).
    public static let limit = 5

    /// Builds the list for an area's centre. `ownSightings` are the diver's
    /// own logged counts by species id and month (1-12) in this area; they
    /// join at step 2.
    public static func make(area: SpeciesArea, category: String, month: Int, database: SpeciesDatabase, ownSightings: [String: [Int: Int]] = [:], excluding: Set<String> = [], limit: Int = limit) -> SpeciesSiteList {
        make(area: area, point: area.center, category: category, month: month, database: database, ownSightings: ownSightings, excluding: excluding, limit: limit)
    }

    /// Builds the list for a place: its area's reports (if any), topped up
    /// with species whose range covers `point`. Species in `excluding` (ids
    /// already on the dive) are left out and the next ones move up, so the
    /// top slots always hold species not yet logged (Serge, 2026-12-30);
    /// they still count when choosing how far to fall back.
    public static func make(area: SpeciesArea?, point: Coordinate, category: String, month: Int, database: SpeciesDatabase, ownSightings: [String: [Int: Int]] = [:], excluding: Set<String> = [], limit: Int = limit) -> SpeciesSiteList {
        let rows = (area?.categories[category] ?? []).filter { database.profile(id: $0.species) != nil }
        let i = min(max(month, 1), 12) - 1
        func own(_ id: String) -> Int { ownSightings[id]?[i + 1] ?? 0 }
        func ownYear(_ id: String) -> Int { ownSightings[id]?.values.reduce(0, +) ?? 0 }

        let counts: [Step: [String: Int]] = [
            .confirmed: Dictionary(uniqueKeysWithValues: rows.map { ($0.species, $0.sightings[i]) }),
            .allSightings: Dictionary(uniqueKeysWithValues: rows.map { ($0.species, $0.sightings[i] + $0.unconfirmed[i] + own($0.species)) }),
            .survey: Dictionary(uniqueKeysWithValues: rows.map { ($0.species, $0.total(month: i + 1) + own($0.species)) }),
            .yearRound: Dictionary(uniqueKeysWithValues: rows.map { ($0.species, $0.yearTotal + ownYear($0.species)) }),
        ]
        var totals: [Step: Int] = [:]
        var chosen = Step.yearRound
        for step in Step.allCases where step != .range {
            let total = counts[step]!.values.reduce(0, +)
            totals[step] = total
            if step == .yearRound || total >= thinBelow { chosen = step; break }
        }
        let ranking = counts[chosen]!
        var entries = rows.compactMap { row -> Entry? in
            guard !excluding.contains(row.species), let profile = database.profile(id: row.species) else { return nil }
            let monthCount = row.total(month: i + 1) + own(row.species)
            let count = ranking[row.species] ?? 0
            guard count > 0 else { return nil }
            return Entry(profile: profile, count: count, monthCount: monthCount, yearCount: row.yearTotal + ownYear(row.species),
                         likelihood: Likelihood.at(point, profile: profile, month: i + 1, reports: row, ownReports: own(row.species)),
                         rangeLevel: profile.range.level(near: point))
        }
        .sorted { a, b in
            // Serge (2026-12-15): Likely always first, then Possible, then
            // Unlikely; most reports first within each.
            if a.likelihood != b.likelihood { return a.likelihood.order < b.likelihood.order }
            return Entry.reportOrder(a, b)
        }
        if entries.isEmpty { chosen = .range }
        if entries.count < limit {
            let listed = Set(entries.map(\.id)).union(excluding)
            let inRange = database.species
                .filter { $0.category == category && !listed.contains($0.id) }
                .compactMap { profile -> Entry? in
                    guard let level = profile.range.level(near: point) else { return nil }
                    return Entry(profile: profile, count: 0, monthCount: 0, yearCount: 0, likelihood: level == .rare ? .unlikely : .possible, rangeLevel: level)
                }
                .sorted(by: Entry.reportOrder)
            entries += inRange
            // Range-only species are never Likely; keep them after reported
            // species of the same or a stronger label.
            entries = entries.enumerated()
                .sorted { a, b in
                    a.element.likelihood != b.element.likelihood ? a.element.likelihood.order < b.element.likelihood.order : a.offset < b.offset
                }
                .map(\.element)
        }
        return SpeciesSiteList(area: area, point: point, category: category, month: i + 1, step: chosen, stepTotals: totals, entries: Array(entries.prefix(limit)))
    }
}

/// How likely a species is at a place this month (Serge, 2026-12-13). The
/// range level is the strongest shade within 10 km; reports are this
/// month's, of any kind (confirmed or unconfirmed sightings, survey
/// records, the diver's own logs), and "official" means a confirmed
/// sighting or a survey record.
///
/// * Likely: Reported or Commonly reported range, with 3+ reports or at
///   least 1 official one.
/// * Possible: Reported or Commonly reported range otherwise, or the
///   Rarely reported edge with at least 1 report.
/// * Unlikely: outside the range, or the Rarely reported edge with no
///   reports this month.
public enum Likelihood: String, Sendable, Equatable, CaseIterable {
    case likely
    case possible
    case unlikely

    public static let minimumMonthReports = 3

    /// List order: Likely, then Possible, then Unlikely.
    public var order: Int {
        switch self {
        case .likely: 0
        case .possible: 1
        case .unlikely: 2
        }
    }

    public static func at(_ point: Coordinate, profile: SpeciesProfile, month: Int, reports: AreaSpeciesReports?, ownReports: Int = 0) -> Likelihood {
        guard let level = profile.range.level(near: point) else { return .unlikely }
        let i = month - 1
        let valid = (0..<12).contains(i)
        let official = valid ? reports.map { $0.sightings[i] + $0.survey[i] } ?? 0 : 0
        let all = (valid ? reports?.total(month: month) ?? 0 : 0) + ownReports
        switch level {
        case .common, .seen:
            return official >= 1 || all >= minimumMonthReports ? .likely : .possible
        case .rare:
            return all >= 1 ? .possible : .unlikely
        }
    }

    public var label: String {
        switch self {
        case .likely: "Likely in the area this month"
        case .possible: "Possible in the area this month"
        case .unlikely: "Unlikely in the area"
        }
    }

    public var shortLabel: String {
        switch self {
        case .likely: "Likely"
        case .possible: "Possible"
        case .unlikely: "Unlikely"
        }
    }
}

extension DiveLog {
    /// Month of the dive (1-12) in the dive's own time zone.
    public var localMonth: Int {
        var calendar = Calendar(identifier: .gregorian)
        if let id = timeZoneIdentifier, let zone = TimeZone(identifier: id) { calendar.timeZone = zone }
        return calendar.component(.month, from: startTime)
    }
}

extension SpeciesSiteList.Entry {
    /// The order within one likelihood label, shared by a group's site list
    /// and the mixed likely-species list so that cutting each group to its
    /// top few never changes which species the mixed list shows: most
    /// reports, then most reports all year, then the strongest range, then
    /// English names before Latin-only ones, then by name and id.
    static func reportOrder(_ a: Self, _ b: Self) -> Bool {
        if a.count != b.count { return a.count > b.count }
        if a.yearCount != b.yearCount { return a.yearCount > b.yearCount }
        let ra = a.rangeLevel.map(SpeciesRange.rank) ?? -1, rb = b.rangeLevel.map(SpeciesRange.rank) ?? -1
        if a.count == 0, ra != rb { return ra > rb }
        let la = a.profile.commonName == a.profile.scientificName, lb = b.profile.commonName == b.profile.scientificName
        if la != lb { return lb }
        if a.profile.commonName != b.profile.commonName { return a.profile.commonName < b.profile.commonName }
        return a.id < b.id
    }
}
