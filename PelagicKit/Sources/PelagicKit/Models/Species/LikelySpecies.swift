import Foundation

/// A tick-off list of the species likely at a dive's place in its month,
/// across every group, so the diver just taps what they saw (Serge,
/// 2026-12-14).
///
/// Rules (the spec other platforms follow):
/// - The place is the dive's pin, else its reports area's centre. No
///   place, no list.
/// - Each group's site list (`SpeciesSiteList`, the diver's own logs
///   included) gives its entries; only Likely and Possible ones are kept,
///   never Unlikely.
/// - Likely comes before Possible; then more reports this month first,
///   then more this year, then species with an English name before
///   Latin-only ones, then name. Top 10.
/// - Species already on the dive leave the list, however they were added
///   (tick, group list, typed name), so adding one brings in the next. Only
///   on that dive: other dives still suggest it (Serge, 2026-12-14 and
///   2026-12-30).
public enum LikelySpecies {
    public static let limit = 10

    public static func list(for dive: DiveLog, otherDives: [DiveLog], database: SpeciesDatabase = .bundled, limit: Int = limit) -> [SpeciesSiteList.Entry] {
        let area = database.area(for: dive.location)
        guard let point = dive.location.coordinate ?? area?.center else { return [] }
        let own = area.map { LifeList.ownSightings(in: $0, dives: otherDives.filter { $0.id != dive.id }, database: database) } ?? [:]
        let logged = loggedIDs(on: dive, database: database)
        var seen = logged
        var entries: [SpeciesSiteList.Entry] = []
        for category in database.categories {
            let list = SpeciesSiteList.make(area: area, point: point, category: category.id, month: dive.localMonth, database: database, ownSightings: own, excluding: logged, limit: limit)
            for entry in list.entries where entry.likelihood != .unlikely && seen.insert(entry.id).inserted {
                entries.append(entry)
            }
        }
        return Array(entries.sorted(by: order).prefix(limit))
    }

    /// Species ids already on the dive: linked sightings, and names typed
    /// without a link that match a species' common, other or Latin name.
    public static func loggedIDs(on dive: DiveLog, database: SpeciesDatabase = .bundled) -> Set<String> {
        Set(dive.species.compactMap { $0.speciesID ?? database.profile(named: $0.name)?.id })
    }

    static func order(_ a: SpeciesSiteList.Entry, _ b: SpeciesSiteList.Entry) -> Bool {
        let ra = rank(a.likelihood), rb = rank(b.likelihood)
        if ra != rb { return ra < rb }
        // The same order as each group's own list, so a group cut to its
        // top few still holds every species this list would show.
        return SpeciesSiteList.Entry.reportOrder(a, b)
    }

    private static func rank(_ l: Likelihood) -> Int {
        switch l {
        case .likely: 0
        case .possible: 1
        case .unlikely: 2
        }
    }

    /// Ticks or unticks a species on the dive. Ticking adds a linked
    /// sighting; unticking removes the sighting only if it has no count,
    /// note or review request the diver added, so nothing typed is lost.
    public static func toggling(_ profile: SpeciesProfile, on dive: DiveLog) -> DiveLog {
        var result = dive
        if let index = result.species.firstIndex(where: { $0.speciesID == profile.id }) {
            let sighting = result.species[index]
            guard sighting.count == nil, sighting.note.isEmpty, !sighting.submitForReview else { return dive }
            result.species.remove(at: index)
        } else {
            result.species.append(SpeciesSighting(name: profile.commonName, speciesID: profile.id))
        }
        return result
    }
}
