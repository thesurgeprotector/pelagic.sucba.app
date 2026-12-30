import Foundation

/// A diver-friendly group of species ("Sharks", "Sea Turtles"), backed by
/// scientific groups so the data pipeline can fill it (Serge, 2026-12-12).
public struct SpeciesCategory: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var name: String
    /// SF Symbol for the group's chip.
    public var systemImage: String
    /// Scientific groups the category covers, e.g. ["Selachii"].
    public var taxa: [String]

    public init(id: String, name: String, systemImage: String, taxa: [String] = []) {
        self.id = id
        self.name = name
        self.systemImage = systemImage
        self.taxa = taxa
    }
}

/// IUCN Red List category, as recorded in Wikidata.
public enum IUCNStatus: String, Codable, Sendable, CaseIterable {
    case leastConcern = "LC"
    case nearThreatened = "NT"
    case vulnerable = "VU"
    case endangered = "EN"
    case criticallyEndangered = "CR"
    case extinctInTheWild = "EW"
    case extinct = "EX"
    case dataDeficient = "DD"
    case notEvaluated = "NE"

    public var label: String {
        switch self {
        case .leastConcern: "Least concern"
        case .nearThreatened: "Near threatened"
        case .vulnerable: "Vulnerable"
        case .endangered: "Endangered"
        case .criticallyEndangered: "Critically endangered"
        case .extinctInTheWild: "Extinct in the wild"
        case .extinct: "Extinct"
        case .dataDeficient: "Data deficient"
        case .notEvaluated: "Not evaluated"
        }
    }

    /// Vulnerable, Endangered or Critically endangered.
    public var isThreatened: Bool { [.vulnerable, .endangered, .criticallyEndangered].contains(self) }
}

/// A free-licence photo of a live animal, with its credit.
public struct SpeciesPhoto: Codable, Sendable, Equatable, Hashable {
    public var url: URL
    /// Photographer, or nil when the licence asks for none (CC0).
    public var credit: String?
    /// "CC BY 4.0", "CC0", "Public domain"...
    public var license: String
    public var licenseURL: URL
    /// The photo's own page (iNaturalist).
    public var sourceURL: URL

    public init(url: URL, credit: String?, license: String, licenseURL: URL, sourceURL: URL) {
        self.url = url
        self.credit = credit
        self.license = license
        self.licenseURL = licenseURL
        self.sourceURL = sourceURL
    }

    /// The same photo at full screen size (iNaturalist's "large", 1024 px);
    /// other hosts keep the one URL.
    public var largeURL: URL {
        let text = url.absoluteString
        guard text.contains("inaturalist"), let range = text.range(of: "/medium.", options: .backwards) else { return url }
        return URL(string: text.replacingCharacters(in: range, with: "/large.")) ?? url
    }
}

/// One filled area of a range map, latitude/longitude rings.
public struct RangePolygon: Codable, Sendable, Equatable, Hashable {
    public var outer: [Coordinate] { didSet { bounds = Bounds(outer) } }
    public var holes: [[Coordinate]]
    /// The outer ring's box, so a point far away is ruled out at once
    /// instead of walking every edge (a dive page spent 3 s here on the
    /// phone, 2026-12-23).
    private var bounds: Bounds

    struct Bounds: Sendable, Equatable, Hashable {
        var minLat = 0.0, maxLat = 0.0, minLon = 0.0, maxLon = 0.0
        init(_ ring: [Coordinate]) {
            guard let first = ring.first else { return }
            minLat = first.latitude; maxLat = first.latitude
            minLon = first.longitude; maxLon = first.longitude
            for c in ring {
                minLat = min(minLat, c.latitude); maxLat = max(maxLat, c.latitude)
                minLon = min(minLon, c.longitude); maxLon = max(maxLon, c.longitude)
            }
        }
        func contains(_ p: Coordinate) -> Bool {
            p.latitude >= minLat && p.latitude <= maxLat && p.longitude >= minLon && p.longitude <= maxLon
        }
    }

    public init(outer: [Coordinate], holes: [[Coordinate]] = []) {
        self.outer = outer
        self.holes = holes
        self.bounds = Bounds(outer)
    }

    enum CodingKeys: String, CodingKey { case outer, holes }

    // Stored compactly as [[lat, lon], ...].
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func ring(_ pairs: [[Double]]) -> [Coordinate] {
            pairs.compactMap { $0.count == 2 ? Coordinate(latitude: $0[0], longitude: $0[1]) : nil }
        }
        outer = ring(try c.decode([[Double]].self, forKey: .outer))
        holes = (try c.decodeIfPresent([[[Double]]].self, forKey: .holes) ?? []).map(ring)
        bounds = Bounds(outer)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(outer.map { [$0.latitude, $0.longitude] }, forKey: .outer)
        try c.encode(holes.map { $0.map { [$0.latitude, $0.longitude] } }, forKey: .holes)
    }

    /// Inside the outer ring and outside every hole (even-odd rule).
    public func contains(_ point: Coordinate) -> Bool {
        guard bounds.contains(point), Self.ring(outer, contains: point) else { return false }
        return !holes.contains { Self.ring($0, contains: point) }
    }

    static func ring(_ ring: [Coordinate], contains p: Coordinate) -> Bool {
        guard ring.count >= 3 else { return false }
        var inside = false
        var j = ring.count - 1
        for i in 0..<ring.count {
            let a = ring[i], b = ring[j]
            if (a.latitude > p.latitude) != (b.latitude > p.latitude) {
                let x = (b.longitude - a.longitude) * (p.latitude - a.latitude) / (b.latitude - a.latitude) + a.longitude
                if p.longitude < x { inside.toggle() }
            }
            j = i
        }
        return inside
    }
}

/// Where a species is reported, in three shades (Serge, 2026-12-12: red,
/// light orange, light yellow). Built from survey records by
/// scripts/species/make-species.py.
public struct SpeciesRange: Codable, Sendable, Equatable, Hashable {
    public enum Level: String, Codable, Sendable, CaseIterable {
        case rare, seen, common

        public var label: String {
            switch self {
            case .common: "Commonly reported"
            case .seen: "Reported"
            case .rare: "Rarely reported"
            }
        }
    }

    public var rare: [RangePolygon]
    public var seen: [RangePolygon]
    public var common: [RangePolygon]

    public init(rare: [RangePolygon] = [], seen: [RangePolygon] = [], common: [RangePolygon] = []) {
        self.rare = rare
        self.seen = seen
        self.common = common
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rare = try c.decodeIfPresent([RangePolygon].self, forKey: .rare) ?? []
        seen = try c.decodeIfPresent([RangePolygon].self, forKey: .seen) ?? []
        common = try c.decodeIfPresent([RangePolygon].self, forKey: .common) ?? []
    }

    public func polygons(_ level: Level) -> [RangePolygon] {
        switch level {
        case .rare: rare
        case .seen: seen
        case .common: common
        }
    }

    public var isEmpty: Bool { rare.isEmpty && seen.isEmpty && common.isEmpty }

    /// The strongest level covering a point, or nil outside the range.
    public func level(at point: Coordinate) -> Level? {
        for level in [Level.common, .seen, .rare] where polygons(level).contains(where: { $0.contains(point) }) {
            return level
        }
        return nil
    }

    /// The strongest level within `radiusKm` of a point. Range areas stop at
    /// the coastline, so a pin on an island or a beach looks around it.
    public func level(near point: Coordinate, radiusKm: Double = 10) -> Level? {
        var best = level(at: point)
        for distance in [radiusKm / 2, radiusKm] {
            for bearing in stride(from: 0.0, to: 360.0, by: 45.0) {
                let p = point.offset(km: distance, bearingDegrees: bearing)
                if let found = level(at: p), best.map({ Self.rank(found) > Self.rank($0) }) ?? true { best = found }
            }
        }
        return best
    }

    static func rank(_ level: Level) -> Int {
        switch level {
        case .rare: 0
        case .seen: 1
        case .common: 2
        }
    }

    /// Every point of every outer ring, for framing a map.
    public var allPoints: [Coordinate] { (rare + seen + common).flatMap(\.outer) }

    /// Where to cut the world so the range is drawn in one piece: the middle
    /// of the widest stretch of longitude no area covers. Areas lying west
    /// of the cut are drawn 360° further east, so a Pacific range runs on
    /// across the date line instead of stopping at it (Serge, 2026-12-13).
    /// nil when the widest empty stretch already spans the date line.
    public func dateLineCut(including extra: [Coordinate] = []) -> Double? {
        var spans = (rare + seen + common).compactMap { polygon -> (Double, Double)? in
            let lons = polygon.outer.map(\.longitude)
            guard let lo = lons.min(), let hi = lons.max() else { return nil }
            return (lo, hi)
        }
        spans += extra.map { ($0.longitude, $0.longitude) }
        guard !spans.isEmpty else { return nil }
        spans.sort { $0.0 < $1.0 }
        // Merge overlapping spans, then find the widest gap between them.
        var merged: [(Double, Double)] = []
        for span in spans {
            if let last = merged.last, span.0 <= last.1 {
                merged[merged.count - 1].1 = max(last.1, span.1)
            } else {
                merged.append(span)
            }
        }
        let wrapGap = (merged[0].0 + 360) - merged[merged.count - 1].1
        var best: (gap: Double, cut: Double)?
        for i in merged.indices.dropFirst() {
            let gap = merged[i].0 - merged[i - 1].1
            if gap > (best?.gap ?? 0) { best = (gap, (merged[i].0 + merged[i - 1].1) / 2) }
        }
        guard let best, best.gap > wrapGap else { return nil }
        return best.cut
    }

    /// How far areas cut at the date line reach over it when drawn, so the
    /// two halves overlap a little instead of leaving a hairline between them.
    public static let seamOverlap = 0.08

    /// A polygon moved for drawing with `dateLineCut`. With a cut, edges
    /// lying on the date line reach `seamOverlap` degrees across it.
    public static func shifted(_ polygon: RangePolygon, cut: Double?) -> RangePolygon {
        guard let cut else { return polygon }
        let east = (polygon.outer.map(\.longitude).max() ?? 0) < cut
        func move(_ ring: [Coordinate]) -> [Coordinate] {
            ring.map { c in
                var lon = east ? c.longitude + 360 : c.longitude
                if east, c.longitude <= -180 { lon -= seamOverlap }
                if !east, c.longitude >= 180 { lon += seamOverlap }
                return Coordinate(latitude: c.latitude, longitude: lon)
            }
        }
        return RangePolygon(outer: move(polygon.outer), holes: polygon.holes.map(move))
    }

    /// A point moved for drawing with `dateLineCut`.
    public static func shifted(_ point: Coordinate, cut: Double?) -> Coordinate {
        guard let cut, point.longitude < cut else { return point }
        return Coordinate(latitude: point.latitude, longitude: point.longitude + 360)
    }
}

/// Everything the species page shows. Ids are "worms:<AphiaID>", the World
/// Register of Marine Species number, the same on every platform.
public struct SpeciesProfile: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var scientificName: String
    /// Who named it and when, e.g. "(Girard, 1855)".
    public var authority: String
    public var commonName: String
    public var otherNames: [String]
    /// A `SpeciesCategory` id.
    public var category: String
    public var order: String
    public var family: String
    public var aphiaID: Int
    public var inaturalistTaxonID: Int?
    public var wikidata: String?
    public var iucn: IUCNStatus?
    /// Short description (Wikipedia summary, CC BY-SA 4.0).
    public var description: String
    public var descriptionURL: URL?
    /// Live animals only (Serge, 2026-12-12). Empty when none is usable.
    public var photos: [SpeciesPhoto]
    /// Why there is no photo yet, for the team's "needs photo" list.
    public var needsPhoto: String?
    public var range: SpeciesRange

    public init(id: String, scientificName: String, authority: String = "", commonName: String, otherNames: [String] = [], category: String, order: String = "", family: String = "", aphiaID: Int, inaturalistTaxonID: Int? = nil, wikidata: String? = nil, iucn: IUCNStatus? = nil, description: String = "", descriptionURL: URL? = nil, photos: [SpeciesPhoto] = [], needsPhoto: String? = nil, range: SpeciesRange = SpeciesRange()) {
        self.id = id
        self.scientificName = scientificName
        self.authority = authority
        self.commonName = commonName
        self.otherNames = otherNames
        self.category = category
        self.order = order
        self.family = family
        self.aphiaID = aphiaID
        self.inaturalistTaxonID = inaturalistTaxonID
        self.wikidata = wikidata
        self.iucn = iucn
        self.description = description
        self.descriptionURL = descriptionURL
        self.photos = photos
        self.needsPhoto = needsPhoto
        self.range = range
    }

    public var wormsURL: URL { URL(string: "https://www.marinespecies.org/aphia.php?p=taxdetails&id=\(aphiaID)")! }
    public var obisURL: URL { URL(string: "https://obis.org/taxon/\(aphiaID)")! }
    public var inaturalistURL: URL? { inaturalistTaxonID.map { URL(string: "https://www.inaturalist.org/taxa/\($0)")! } }
    public var wikidataURL: URL? { wikidata.map { URL(string: "https://www.wikidata.org/wiki/\($0)")! } }
}

/// Reports of one species near an area, by month (index 0 = January).
public struct AreaSpeciesReports: Codable, Sendable, Equatable, Hashable {
    /// A `SpeciesProfile` id.
    public var species: String
    /// iNaturalist research-grade sightings.
    public var sightings: [Int]
    /// iNaturalist sightings not yet confirmed.
    public var unconfirmed: [Int]
    /// Historical survey records (OBIS, without its copy of iNaturalist).
    public var survey: [Int]

    public init(species: String, sightings: [Int] = Array(repeating: 0, count: 12), unconfirmed: [Int] = Array(repeating: 0, count: 12), survey: [Int] = Array(repeating: 0, count: 12)) {
        self.species = species
        self.sightings = Self.months(sightings)
        self.unconfirmed = Self.months(unconfirmed)
        self.survey = Self.months(survey)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        species = try c.decode(String.self, forKey: .species)
        sightings = Self.months(try c.decodeIfPresent([Int].self, forKey: .sightings) ?? [])
        unconfirmed = Self.months(try c.decodeIfPresent([Int].self, forKey: .unconfirmed) ?? [])
        survey = Self.months(try c.decodeIfPresent([Int].self, forKey: .survey) ?? [])
    }

    static func months(_ values: [Int]) -> [Int] {
        (0..<12).map { $0 < values.count ? max(0, values[$0]) : 0 }
    }

    /// All sources for one month (1-12).
    public func total(month: Int) -> Int {
        let i = month - 1
        guard (0..<12).contains(i) else { return 0 }
        return sightings[i] + unconfirmed[i] + survey[i]
    }

    public var yearTotal: Int { sightings.reduce(0, +) + unconfirmed.reduce(0, +) + survey.reduce(0, +) }
}

/// A place with species reports: a circle around a centre, plus words that
/// match a dive's typed location when it has no pin.
public struct SpeciesArea: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var center: Coordinate
    public var radiusKm: Double
    /// Lowercase words matched against the dive's site, area and city.
    public var keywords: [String]
    public var countryCode: String?
    /// Category id to reports.
    public var categories: [String: [AreaSpeciesReports]]

    public init(id: String, name: String, center: Coordinate, radiusKm: Double, keywords: [String] = [], countryCode: String? = nil, categories: [String: [AreaSpeciesReports]] = [:]) {
        self.id = id
        self.name = name
        self.center = center
        self.radiusKm = radiusKm
        self.keywords = keywords
        self.countryCode = countryCode
        self.categories = categories
    }

    public func reports(for speciesID: String) -> AreaSpeciesReports? {
        for list in categories.values {
            if let found = list.first(where: { $0.species == speciesID }) { return found }
        }
        return nil
    }
}

/// The species database. The app ships one (Resources/Species.json, built
/// by scripts/species/make-species.py) so the list works with no signal;
/// later it refreshes from Supabase.
public struct SpeciesDatabase: Codable, Sendable, Equatable {
    public var version: Int
    /// When the data was pulled, e.g. "2026-12-12".
    public var pulled: String
    public var categories: [SpeciesCategory]
    public var species: [SpeciesProfile]
    public var areas: [SpeciesArea]
    /// The bundled file keeps its species in separate files, listed here in
    /// load order (Species-<category>.json, so no file passes GitHub's
    /// 100 MB limit). Nil once loaded or when the species are inline.
    public var parts: [String]?

    public init(version: Int = 1, pulled: String = "", categories: [SpeciesCategory] = [], species: [SpeciesProfile] = [], areas: [SpeciesArea] = [], parts: [String]? = nil) {
        self.version = version
        self.pulled = pulled
        self.categories = categories
        self.species = species
        self.areas = areas
        self.parts = parts
    }

    /// One species file: `{"species": [...]}`.
    struct Part: Codable {
        var species: [SpeciesProfile]
    }

    public enum LoadError: Error { case missing, unreadable }

    public static func decode(_ data: Data) throws -> SpeciesDatabase {
        try JSONDecoder().decode(SpeciesDatabase.self, from: data)
    }

    public static func loadBundled() throws -> SpeciesDatabase {
        try load { name in
            guard let url = Bundle.module.url(forResource: name, withExtension: "json") else { throw LoadError.missing }
            guard let data = try? Data(contentsOf: url) else { throw LoadError.unreadable }
            return data
        }
    }

    /// Reads Species.json and then each species file it lists, through
    /// `read` (a file name without ".json" to its bytes).
    public static func load(_ read: (String) throws -> Data) throws -> SpeciesDatabase {
        var db = try decode(read("Species"))
        for name in db.parts ?? [] {
            db.species += try JSONDecoder().decode(Part.self, from: read(name)).species
        }
        db.parts = nil
        return db
    }

    /// The bundled database, loaded once. Empty if the file can't be read.
    public static let bundled: SpeciesDatabase = (try? loadBundled()) ?? SpeciesDatabase()

    // MARK: Lookup

    public func profile(id: String?) -> SpeciesProfile? {
        guard let id else { return nil }
        return species.first { $0.id == id }
    }

    public func category(id: String?) -> SpeciesCategory? {
        guard let id else { return nil }
        return categories.first { $0.id == id }
    }

    /// The species whose common, other or scientific name is exactly `name`
    /// (case and accent insensitive).
    public func profile(named name: String) -> SpeciesProfile? {
        let key = DiveMediaMatching.fold(name)
        guard !key.isEmpty else { return nil }
        return species.first { names(of: $0).contains { DiveMediaMatching.fold($0) == key } }
    }

    func names(of profile: SpeciesProfile) -> [String] {
        [profile.commonName, profile.scientificName] + profile.otherNames
    }

    /// Species whose common, other or scientific name starts with `text`
    /// (any word), optionally in one category. Common names first: an exact
    /// name, then names whose last word is a one-word `text` (so "manatee"
    /// lists West Indian manatee before Manatee grass, and "kelp" lists
    /// kelps before kelp crabs), then names that start with `text`, then
    /// those where a later word does. Then other names, then scientific
    /// names; alphabetical within each.
    public func findSpecies(_ text: String, category: String? = nil, limit: Int = 25) -> [SpeciesProfile] {
        let query = DiveMediaMatching.fold(text)
        guard !query.isEmpty else { return [] }
        let pool = species.filter { category == nil || $0.category == category }
        let ranked = pool.compactMap { profile -> (SpeciesProfile, Int)? in
            // A species with no English name shows its Latin one as its
            // common name; it ranks with the Latin matches.
            if profile.commonName != profile.scientificName {
                let name = DiveMediaMatching.fold(profile.commonName)
                if let rank = DiveMediaMatching.matchRank(name, query) {
                    let nameWords = Self.searchWords(name), queryWords = Self.searchWords(query)
                    if nameWords == queryWords { return (profile, -2) }
                    if queryWords.count == 1, nameWords.last == queryWords[0] { return (profile, -1) }
                    return (profile, rank)
                }
            }
            if profile.otherNames.contains(where: { DiveMediaMatching.matches(DiveMediaMatching.fold($0), query) }) { return (profile, 2) }
            if DiveMediaMatching.matches(DiveMediaMatching.fold(profile.scientificName), query) { return (profile, 3) }
            return nil
        }
        return ranked
            .sorted { a, b in a.1 != b.1 ? a.1 < b.1 : a.0.commonName.localizedStandardCompare(b.0.commonName) == .orderedAscending }
            .prefix(limit)
            .map(\.0)
    }

    private static func searchWords(_ text: String) -> [Substring] {
        text.split(whereSeparator: { $0 == " " || $0 == "-" })
    }

    /// The area a dive location falls in: within the area's radius of its
    /// pin, else a keyword in its typed site, area or city. Nil elsewhere.
    /// Areas made from registry dive sites use the site's id.
    public func area(for location: DiveLocation) -> SpeciesArea? {
        // A dive at a registry site uses that site's own reports.
        if let siteID = location.siteID?.uuidString.lowercased(),
           let area = areas.first(where: { $0.id.lowercased() == siteID }) {
            return area
        }
        if let point = location.coordinate {
            let hits = areas
                .map { ($0, Self.distanceKm($0.center, point)) }
                .filter { $0.1 <= $0.0.radiusKm }
                .sorted { $0.1 < $1.1 }
            if let nearest = hits.first { return nearest.0 }
        }
        let text = DiveMediaMatching.fold([location.siteName, location.region, location.city ?? "", location.stateOrRegion ?? ""].joined(separator: " "))
        guard !text.isEmpty else { return nil }
        return areas.first { area in
            area.keywords.contains { text.contains(DiveMediaMatching.fold($0)) }
                && (location.countryCode == nil || area.countryCode == nil || location.countryCode == area.countryCode)
        }
    }

    /// Great-circle distance in kilometres.
    public static func distanceKm(_ a: Coordinate, _ b: Coordinate) -> Double {
        let r = 6371.0
        let dLat = (b.latitude - a.latitude) * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2)
            + cos(a.latitude * .pi / 180) * cos(b.latitude * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }
}

/// The species database as the dive page's name search.
extension SpeciesDatabase: SpeciesCatalog {
    public func search(_ text: String, limit: Int) -> [String] {
        findSpecies(text, category: nil, limit: limit).map(\.commonName)
    }
}

extension Coordinate {
    /// The point `km` away along a bearing (degrees clockwise from north).
    public func offset(km: Double, bearingDegrees: Double) -> Coordinate {
        let r = 6371.0, d = km / r, b = bearingDegrees * .pi / 180
        let lat1 = latitude * .pi / 180, lon1 = longitude * .pi / 180
        let lat2 = asin(sin(lat1) * cos(d) + cos(lat1) * sin(d) * cos(b))
        let lon2 = lon1 + atan2(sin(b) * sin(d) * cos(lat1), cos(d) - sin(lat1) * sin(lat2))
        return Coordinate(latitude: lat2 * 180 / .pi, longitude: lon2 * 180 / .pi)
    }
}
