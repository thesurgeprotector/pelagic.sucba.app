import Foundation

/// A photo or video attached to a dive (Pro). The dive keeps this small
/// record. A photo's image is a file named by `id` (see `PhotoStore`),
/// uploaded to Supabase Storage once sync exists. A video is not copied: it
/// links to the clip in the phone's photo library (`libraryAssetID`) and
/// keeps only a poster thumbnail.
public struct DivePhoto: Codable, Sendable, Equatable, Identifiable, Hashable {
    public enum Kind: String, Codable, Sendable {
        case photo
        /// Linked from the photo library, not copied.
        case video
    }

    public var id: UUID
    public var kind: Kind
    /// When the photo was taken (UTC), from its metadata, if known.
    public var takenAt: Date?
    public var caption: String
    /// When it was added to the dive.
    public var addedAt: Date
    /// Pixel size, so grids can lay out before the image loads.
    public var pixelWidth: Int?
    public var pixelHeight: Int?
    /// The photo library's identifier for the original, when it came from
    /// there. Device-specific. Required for videos (it is how they play);
    /// for photos it only avoids suggesting the same one twice.
    public var libraryAssetID: String?
    /// Video length in seconds.
    public var durationSeconds: Double?

    public init(id: UUID = UUID(), kind: Kind = .photo, takenAt: Date? = nil, caption: String = "", addedAt: Date = .now, pixelWidth: Int? = nil, pixelHeight: Int? = nil, libraryAssetID: String? = nil, durationSeconds: Double? = nil) {
        self.id = id
        self.kind = kind
        self.takenAt = takenAt
        self.caption = caption
        self.addedAt = addedAt
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.libraryAssetID = libraryAssetID
        self.durationSeconds = durationSeconds
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, takenAt, caption, addedAt, pixelWidth, pixelHeight, libraryAssetID, durationSeconds
    }

    /// Lenient: a missing or unknown kind reads as a photo.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            kind: (try? c.decodeIfPresent(Kind.self, forKey: .kind)) ?? .photo,
            takenAt: try c.decodeIfPresent(Date.self, forKey: .takenAt),
            caption: try c.decodeIfPresent(String.self, forKey: .caption) ?? "",
            addedAt: try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? .distantPast,
            pixelWidth: try c.decodeIfPresent(Int.self, forKey: .pixelWidth),
            pixelHeight: try c.decodeIfPresent(Int.self, forKey: .pixelHeight),
            libraryAssetID: try c.decodeIfPresent(String.self, forKey: .libraryAssetID),
            durationSeconds: try c.decodeIfPresent(Double.self, forKey: .durationSeconds)
        )
    }

    /// Width over height, or nil when the size is unknown.
    public var aspectRatio: Double? {
        guard let w = pixelWidth, let h = pixelHeight, w > 0, h > 0 else { return nil }
        return Double(w) / Double(h)
    }

    /// Order for display: taken time when known, else when added.
    public var sortDate: Date { takenAt ?? addedAt }
}

/// A species seen on a dive. Free for everyone (Serge, 2026-12-12).
/// `name` is what the diver sees; `speciesID` links the species database
/// when the species came from it.
public struct SpeciesSighting: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: UUID
    /// Name as shown, e.g. "Horn shark", or as the diver typed it.
    public var name: String
    /// How many were seen, if counted.
    public var count: Int?
    public var note: String
    /// A `SpeciesProfile` id ("worms:<AphiaID>"), nil for a hand-typed name.
    public var speciesID: String?
    /// A hand-entered species the diver sent for review, so the team can
    /// check it and list it as a public sighting.
    public var submitForReview: Bool

    public init(id: UUID = UUID(), name: String, count: Int? = nil, note: String = "", speciesID: String? = nil, submitForReview: Bool = false) {
        self.id = id
        self.name = name
        self.count = count.map { max(1, $0) }
        self.note = note
        self.speciesID = speciesID
        self.submitForReview = submitForReview
    }

    enum CodingKeys: String, CodingKey { case id, name, count, note, speciesID, submitForReview }

    // Older logs have no speciesID or submitForReview.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        count = try c.decodeIfPresent(Int.self, forKey: .count)
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        speciesID = try c.decodeIfPresent(String.self, forKey: .speciesID)
        submitForReview = try c.decodeIfPresent(Bool.self, forKey: .submitForReview) ?? false
    }
}

/// Matching photos and species names to dives. Pure logic, shared by every
/// platform.
public enum DiveMediaMatching {
    /// Photos taken this long before entry or after exit still count as
    /// "from this dive" (kitting up, surfacing, the boat ride back).
    public static let photoMarginSeconds: TimeInterval = 30 * 60

    /// Time window in which a photo belongs to the dive. Nil when the dive
    /// has no duration (then there is no sensible window).
    public static func photoWindow(for dive: DiveLog, margin: TimeInterval = photoMarginSeconds) -> DateInterval? {
        guard let end = dive.endTime else { return nil }
        return DateInterval(start: dive.startTime.addingTimeInterval(-margin), end: end.addingTimeInterval(margin))
    }

    /// Of `dives`, the one a photo taken at `date` belongs to: the dive whose
    /// window holds it, preferring the dive in progress, else the nearest one.
    public static func dive(forPhotoTakenAt date: Date, in dives: [DiveLog], margin: TimeInterval = photoMarginSeconds) -> DiveLog? {
        let candidates = dives.filter { photoWindow(for: $0, margin: margin)?.contains(date) == true }
        if let during = candidates.first(where: { dive in dive.endTime.map { date >= dive.startTime && date <= $0 } ?? false }) {
            return during
        }
        return candidates.min { distance(date, $0) < distance(date, $1) }
    }

    private static func distance(_ date: Date, _ dive: DiveLog) -> TimeInterval {
        let end = dive.endTime ?? dive.startTime
        if date < dive.startTime { return dive.startTime.timeIntervalSince(date) }
        return max(0, date.timeIntervalSince(end))
    }

    /// Up to `limit` species to offer on a dive's species field.
    ///
    /// - With nothing typed: the species most logged at this dive's site,
    ///   then its area (region, city, state), then its country. Empty when
    ///   the dive has no location, so the field is search only.
    /// - While typing: names matching the text (any word, case and accent
    ///   insensitive) from the diver's own logs, nearby ones first, then
    ///   from the species catalog.
    ///
    /// Names already on the dive are left out; the spelling of the most
    /// recent use wins.
    public static func speciesSuggestions(for dive: DiveLog, from dives: [DiveLog], matching text: String = "", catalog: any SpeciesCatalog = EmptySpeciesCatalog(), limit: Int = 5) -> [String] {
        let query = fold(text)
        let taken = Set(dive.species.map { fold($0.name) })
        var entries: [String: (name: String, score: Int, count: Int, latest: Date)] = [:]
        for other in dives where other.id != dive.id {
            let score = placeScore(other.location, dive.location)
            for sighting in other.species {
                let key = fold(sighting.name)
                guard !key.isEmpty, !taken.contains(key) else { continue }
                var entry = entries[key] ?? (name: sighting.name.trimmingCharacters(in: .whitespaces), score: score, count: 0, latest: other.startTime)
                entry.count += 1
                entry.score = max(entry.score, score)
                if other.startTime > entry.latest { entry.name = sighting.name.trimmingCharacters(in: .whitespaces); entry.latest = other.startTime }
                entries[key] = entry
            }
        }
        let ranked = entries
            .filter { key, value in query.isEmpty ? value.score > 0 : matches(key, query) }
            .sorted { a, b in
                if a.value.score != b.value.score { return a.value.score > b.value.score }
                if a.value.count != b.value.count { return a.value.count > b.value.count }
                return a.key < b.key
            }
            .map(\.value.name)
        var result = Array(ranked.prefix(limit))
        if !query.isEmpty, result.count < limit {
            var seen = taken.union(result.map(fold))
            for name in catalog.search(text, limit: limit) where result.count < limit {
                if seen.insert(fold(name)).inserted { result.append(name) }
            }
        }
        return result
    }

    /// 3: same site, 2: same area, 1: same country, 0: elsewhere or unknown.
    static func placeScore(_ a: DiveLocation, _ b: DiveLocation) -> Int {
        func same(_ x: String?, _ y: String?) -> Bool {
            let fx = fold(x ?? ""), fy = fold(y ?? "")
            return !fx.isEmpty && fx == fy
        }
        if let ia = a.siteID, ia == b.siteID { return 3 }
        if same(a.siteName, b.siteName) { return 3 }
        if same(a.region, b.region) || same(a.city, b.city) || same(a.stateOrRegion, b.stateOrRegion) { return 2 }
        if let ca = a.countryCode, ca == b.countryCode { return 1 }
        if same(a.country, b.country) { return 1 }
        return 0
    }

    public static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespaces)
    }

    /// Whole name or any word starts with the query. Hyphens count as
    /// spaces on both sides, so "blue ringed" and "blue-ringed" both find
    /// "Greater blue-ringed octopus".
    public static func matches(_ folded: String, _ query: String) -> Bool {
        matchRank(folded, query) != nil
    }

    /// 0 when the name itself starts with the query, 1 when a later word
    /// does, nil when neither.
    public static func matchRank(_ folded: String, _ query: String) -> Int? {
        let name = words(folded), q = words(query).joined(separator: " ")
        guard !q.isEmpty else { return nil }
        if name.joined(separator: " ").hasPrefix(q) { return 0 }
        for start in name.indices.dropFirst() where name[start...].joined(separator: " ").hasPrefix(q) { return 1 }
        return nil
    }

    private static func words(_ text: String) -> [Substring] {
        text.split(whereSeparator: { $0 == " " || $0 == "-" })
    }
}

/// A searchable list of species. The app ships with none yet; a regional
/// species database plugs in here (v3) without changing the dive page.
public protocol SpeciesCatalog: Sendable {
    /// Common names matching `text`, best first.
    func search(_ text: String, limit: Int) -> [String]
}

/// No catalog: suggestions come only from the diver's own logs.
public struct EmptySpeciesCatalog: SpeciesCatalog {
    public init() {}
    public func search(_ text: String, limit: Int) -> [String] { [] }
}

/// A fixed list of names, for tests, previews and trial databases.
public struct ListSpeciesCatalog: SpeciesCatalog {
    public let names: [String]
    public init(names: [String]) { self.names = names }

    public func search(_ text: String, limit: Int) -> [String] {
        let query = DiveMediaMatching.fold(text)
        guard !query.isEmpty else { return [] }
        return Array(names.filter { DiveMediaMatching.matches(DiveMediaMatching.fold($0), query) }.prefix(limit))
    }
}
