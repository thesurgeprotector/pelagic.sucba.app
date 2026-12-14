import Foundation

/// Every species a diver has logged, once each (Serge, 2026-12-12). Pure
/// logic over the diver's dives, shared by every platform.
public struct LifeListEntry: Sendable, Equatable, Identifiable {
    /// The species id, or "name:<folded name>" for a hand-typed one.
    public var id: String
    public var name: String
    public var speciesID: String?
    public var firstSeen: Date
    public var lastSeen: Date
    /// Dives it was logged on.
    public var diveCount: Int
    /// Animals counted across those dives (1 when a dive has no count).
    public var animalCount: Int
    /// Dive where it was first logged.
    public var firstDiveID: UUID
    /// Where it was last logged: the species page shows reports there.
    public var lastLocation: DiveLocation? = nil
}

public enum LifeList {
    /// One entry per species, newest first sighting first. Sightings with a
    /// species id group by it; hand-typed names group by name.
    public static func entries(from dives: [DiveLog], database: SpeciesDatabase = .bundled) -> [LifeListEntry] {
        var byKey: [String: LifeListEntry] = [:]
        for dive in dives.sorted(by: { $0.startTime < $1.startTime }) {
            var seenOnDive = Set<String>()
            for sighting in dive.species {
                let folded = DiveMediaMatching.fold(sighting.name)
                let profile = database.profile(id: sighting.speciesID)
                guard profile != nil || !folded.isEmpty else { continue }
                let key = profile?.id ?? "name:\(folded)"
                let animals = sighting.count ?? 1
                if var entry = byKey[key] {
                    entry.lastSeen = dive.startTime
                    if !dive.location.isEmpty { entry.lastLocation = dive.location }
                    entry.animalCount += animals
                    if seenOnDive.insert(key).inserted { entry.diveCount += 1 }
                    byKey[key] = entry
                } else {
                    seenOnDive.insert(key)
                    byKey[key] = LifeListEntry(id: key, name: profile?.commonName ?? sighting.name.trimmingCharacters(in: .whitespaces),
                                               speciesID: profile?.id, firstSeen: dive.startTime, lastSeen: dive.startTime,
                                               diveCount: 1, animalCount: animals, firstDiveID: dive.id,
                                               lastLocation: dive.location.isEmpty ? nil : dive.location)
                }
            }
        }
        return byKey.values.sorted { a, b in
            a.firstSeen != b.firstSeen ? a.firstSeen > b.firstSeen : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    /// Entries grouped by species category, in the database's category
    /// order; hand-typed names go under "Other".
    public static func grouped(_ entries: [LifeListEntry], database: SpeciesDatabase = .bundled) -> [(category: SpeciesCategory, entries: [LifeListEntry])] {
        let other = database.category(id: "other") ?? SpeciesCategory(id: "other", name: "Other", systemImage: "questionmark.circle")
        var groups: [String: [LifeListEntry]] = [:]
        for entry in entries {
            let category = database.profile(id: entry.speciesID)?.category ?? other.id
            groups[category, default: []].append(entry)
        }
        var ordered = database.categories.filter { $0.id != other.id }
        ordered.append(other)
        return ordered.compactMap { category in groups[category.id].map { (category, $0) } }
    }

    /// The diver's own logged counts by species id and month (1-12) in an
    /// area, for `SpeciesSiteList.make(ownSightings:)`.
    public static func ownSightings(in area: SpeciesArea, dives: [DiveLog], database: SpeciesDatabase = .bundled) -> [String: [Int: Int]] {
        var result: [String: [Int: Int]] = [:]
        for dive in dives where database.area(for: dive.location)?.id == area.id {
            for sighting in dive.species {
                guard let id = sighting.speciesID else { continue }
                result[id, default: [:]][dive.localMonth, default: 0] += 1
            }
        }
        return result
    }
}
