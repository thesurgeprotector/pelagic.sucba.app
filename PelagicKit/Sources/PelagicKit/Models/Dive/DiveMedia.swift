import Foundation

/// A photo attached to a dive (Pro). The dive keeps this small record; the
/// image itself is a file named by `id` (see `PhotoStore`), uploaded to
/// Supabase Storage once sync exists.
public struct DivePhoto: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: UUID
    /// When the photo was taken (UTC), from its metadata, if known.
    public var takenAt: Date?
    public var caption: String
    /// When it was added to the dive.
    public var addedAt: Date
    /// Pixel size, so grids can lay out before the image loads.
    public var pixelWidth: Int?
    public var pixelHeight: Int?
    /// The photo library's identifier for the original, when it came from
    /// there. Device-specific; only used to avoid suggesting it twice.
    public var libraryAssetID: String?

    public init(id: UUID = UUID(), takenAt: Date? = nil, caption: String = "", addedAt: Date = .now, pixelWidth: Int? = nil, pixelHeight: Int? = nil, libraryAssetID: String? = nil) {
        self.id = id
        self.takenAt = takenAt
        self.caption = caption
        self.addedAt = addedAt
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.libraryAssetID = libraryAssetID
    }

    /// Width over height, or nil when the size is unknown.
    public var aspectRatio: Double? {
        guard let w = pixelWidth, let h = pixelHeight, w > 0, h > 0 else { return nil }
        return Double(w) / Double(h)
    }

    /// Order for display: taken time when known, else when added.
    public var sortDate: Date { takenAt ?? addedAt }
}

/// A species seen on a dive (Pro). Free-text names for now; the v3 catalog
/// will link a catalog id on top without changing this record.
public struct SpeciesSighting: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: UUID
    /// Name as the diver typed it, e.g. "Hawksbill turtle".
    public var name: String
    /// How many were seen, if counted.
    public var count: Int?
    public var note: String

    public init(id: UUID = UUID(), name: String, count: Int? = nil, note: String = "") {
        self.id = id
        self.name = name
        self.count = count.map { max(1, $0) }
        self.note = note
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

    /// Species names logged on other dives, most-logged first, matching
    /// `prefix` (case and accent insensitive, any word). Names already on
    /// the current dive are left out. Spelling of the most recent use wins.
    public static func speciesSuggestions(from dives: [DiveLog], matching prefix: String = "", excluding current: [SpeciesSighting] = [], limit: Int = 8) -> [String] {
        let fold: (String) -> String = { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespaces) }
        let query = fold(prefix)
        let taken = Set(current.map { fold($0.name) })
        var counts: [String: (name: String, count: Int, latest: Date)] = [:]
        for dive in dives {
            for sighting in dive.species {
                let key = fold(sighting.name)
                guard !key.isEmpty, !taken.contains(key) else { continue }
                if var entry = counts[key] {
                    entry.count += 1
                    if dive.startTime > entry.latest { entry.name = sighting.name; entry.latest = dive.startTime }
                    counts[key] = entry
                } else {
                    counts[key] = (sighting.name.trimmingCharacters(in: .whitespaces), 1, dive.startTime)
                }
            }
        }
        return counts
            .filter { key, _ in query.isEmpty || key.hasPrefix(query) || key.split(separator: " ").contains { $0.hasPrefix(query) } }
            .sorted { a, b in a.value.count != b.value.count ? a.value.count > b.value.count : a.key < b.key }
            .prefix(limit)
            .map(\.value.name)
    }
}
