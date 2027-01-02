import Foundation

/// What kind of dive a site is. Raw values match `site_types` in
/// `public.dive_sites` and the `types` column of scripts/dive-sites/sites.csv.
public enum SiteType: String, Codable, Sendable, CaseIterable {
    case reef, wall, wreck, drift, pinnacle, seamount, cave, cenote
    case blueHole = "blue_hole"
    case fissure
    case freshWater = "fresh_water"
    case night, pelagics, pier, channel, pass, atoll
    case marinePark = "marine_park"
    case sandbar
    /// A whole diving region (Raja Ampat): the map shows its pin only, and
    /// its page draws the outline and lists the registry sites inside it
    /// (Serge, 2026-12-30). Registry only: divers don't tag their own sites with it.
    case region

    /// The kinds a diver can pick for their own site.
    public static var diverChoices: [SiteType] { allCases.filter { $0 != .region } }

    public var title: String {
        switch self {
        case .reef: String(localized: "Reef")
        case .wall: String(localized: "Wall")
        case .wreck: String(localized: "Wreck")
        case .drift: String(localized: "Drift")
        case .pinnacle: String(localized: "Pinnacle")
        case .seamount: String(localized: "Seamount")
        case .cave: String(localized: "Cave")
        case .cenote: String(localized: "Cenote")
        case .blueHole: String(localized: "Blue hole")
        case .fissure: String(localized: "Fissure")
        case .freshWater: String(localized: "Fresh water")
        case .night: String(localized: "Night")
        case .pelagics: String(localized: "Big animals")
        case .pier: String(localized: "Pier")
        case .channel: String(localized: "Channel")
        case .pass: String(localized: "Pass")
        case .atoll: String(localized: "Atoll")
        case .marinePark: String(localized: "Marine park")
        case .sandbar: String(localized: "Sandbar")
        case .region: String(localized: "Dive region")
        }
    }

    /// SF Symbol for the type's pill.
    public var symbol: String {
        switch self {
        case .reef: "leaf"
        case .wall: "arrow.down.to.line"
        case .wreck: "ferry"
        case .drift: "wind"
        case .pinnacle, .seamount: "mountain.2"
        case .cave, .cenote, .fissure: "circle.dotted"
        case .blueHole: "circle.circle"
        case .freshWater: "drop"
        case .night: "moon.stars"
        case .pelagics: "fish"
        case .pier: "building.columns"
        case .channel, .pass: "arrow.left.and.right"
        case .atoll: "circle.dashed"
        case .marinePark: "checkmark.shield"
        case .sandbar: "beach.umbrella"
        case .region: "map"
        }
    }
}

/// How close a registry pin is to where you dive.
public enum PinPrecision: String, Codable, Sendable {
    /// The site's own coordinates.
    case site
    /// The island or reef the site is on.
    case nearby
    /// Only the town, park or region the site is in.
    case area

    public var note: String? {
        switch self {
        case .site: nil
        case .nearby: String(localized: "The shaded circle marks the island or reef this site is on. The exact spot isn't published yet.")
        case .area: String(localized: "The shaded circle marks the area this site is in. The exact spot isn't published yet.")
        }
    }

    /// Whether the map should show a shaded area instead of an exact pin.
    /// Inexact pins sit on an island or town, often on land (Serge, 2026-12-12).
    public var isExact: Bool { self == .site }

    /// Radius of the shaded area drawn for an inexact pin, in meters.
    /// A display choice, not a measured size.
    public var areaRadiusMeters: Double? {
        switch self {
        case .site: nil
        case .nearby: 3_000
        case .area: 12_000
        }
    }
}

/// A site in the shared dive site registry.
public struct RegistrySite: Codable, Sendable, Identifiable, Equatable, Hashable {
    public var id: UUID
    public var name: String
    /// Island, reef system, park or town, e.g. "Sipadan Island".
    public var area: String
    /// State, province or region, e.g. "Sabah" ("" when not set).
    public var state: String
    /// The nearest town (GeoNames), at most 70 km away. Nil when there is
    /// none, or for sites divers added.
    public var city: String?
    /// ISO 3166-1 alpha-2, e.g. "MY".
    public var countryCode: String
    public var latitude: Double
    public var longitude: Double
    public var pin: PinPrecision
    public var types: [SiteType]
    /// URLs backing the pin and the listing.
    public var sources: [String]
    /// Curated lists the site is in (`SiteList.id`), e.g. "top100".
    public var lists: [String]
    /// Description, access, season, level and conditions, when sourced.
    public var details: SiteDetails?
    /// Wikimedia Commons search for the photo slider; nil means photos
    /// geotagged near the pin (`SitePhotoSource`).
    public var photoSearch: String?
    /// The mapped shape of a large site (a reef, atoll, island or bay), as
    /// outer rings of coordinates, from OpenStreetMap. Nil draws a circle.
    public var outline: [[Coordinate]]?
    /// When no shape of the site itself is mapped, the outline is the border
    /// of the park or marine protected area it lies in, named here. Nil when
    /// the outline is the site's own shape.
    public var outlineArea: String?
    /// Who submitted the site, for sites divers added (`SiteCredit`). Nil
    /// for the curated lists' sites, which show no credit line.
    public var credit: SiteCredit?
    /// Photos and videos the submitting diver sent, for divers' sites.
    public var media: [SiteMedia]

    /// The id of the starter list (`lists`).
    public static let top100 = "top100"
    public var isTop100: Bool { lists.contains(Self.top100) }

    /// Where the pin's coordinates come from: the first source.
    public var pinSource: PinSource? { sources.first.flatMap(PinSource.init(url:)) }

    public init(id: UUID, name: String, area: String = "", state: String = "", city: String? = nil, countryCode: String, latitude: Double, longitude: Double, pin: PinPrecision = .site, types: [SiteType] = [], sources: [String] = [], lists: [String] = [], details: SiteDetails? = nil, photoSearch: String? = nil, outline: [[Coordinate]]? = nil, outlineArea: String? = nil, credit: SiteCredit? = nil, media: [SiteMedia] = []) {
        self.id = id
        self.name = name
        self.area = area
        self.state = state
        self.city = city
        self.countryCode = countryCode
        self.latitude = latitude
        self.longitude = longitude
        self.pin = pin
        self.types = types
        self.sources = sources
        self.lists = lists
        self.details = details
        self.photoSearch = photoSearch
        self.outline = outline
        self.outlineArea = outlineArea
        self.credit = credit
        self.media = media
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, area, state, city, countryCode, latitude, longitude, pin, types, sources, lists, details, photoSearch, outline, outlineArea, credit, media
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        area = try c.decodeIfPresent(String.self, forKey: .area) ?? ""
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? ""
        city = try c.decodeIfPresent(String.self, forKey: .city).flatMap { $0.isEmpty ? nil : $0 }
        countryCode = try c.decode(String.self, forKey: .countryCode)
        latitude = try c.decode(Double.self, forKey: .latitude)
        longitude = try c.decode(Double.self, forKey: .longitude)
        pin = try c.decodeIfPresent(PinPrecision.self, forKey: .pin) ?? .site
        types = try c.decodeIfPresent([SiteType].self, forKey: .types) ?? []
        sources = try c.decodeIfPresent([String].self, forKey: .sources) ?? []
        lists = try c.decodeIfPresent([String].self, forKey: .lists) ?? []
        details = try c.decodeIfPresent(SiteDetails.self, forKey: .details)
        photoSearch = try c.decodeIfPresent(String.self, forKey: .photoSearch).flatMap { $0.isEmpty ? nil : $0 }
        // Stored compactly as rings of [latitude, longitude] pairs.
        outline = try c.decodeIfPresent([[[Double]]].self, forKey: .outline).map { rings in
            rings.map { ring in ring.compactMap { $0.count == 2 ? Coordinate(latitude: $0[0], longitude: $0[1]) : nil } }
        }.flatMap { $0.isEmpty ? nil : $0 }
        outlineArea = outline == nil ? nil : try c.decodeIfPresent(String.self, forKey: .outlineArea).flatMap { $0.isEmpty ? nil : $0 }
        credit = try c.decodeIfPresent(SiteCredit.self, forKey: .credit)
        media = try c.decodeMedia(forKey: .media)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(area, forKey: .area)
        try c.encode(state, forKey: .state)
        try c.encodeIfPresent(city, forKey: .city)
        try c.encode(countryCode, forKey: .countryCode)
        try c.encode(latitude, forKey: .latitude)
        try c.encode(longitude, forKey: .longitude)
        try c.encode(pin, forKey: .pin)
        try c.encode(types, forKey: .types)
        try c.encode(sources, forKey: .sources)
        try c.encode(lists, forKey: .lists)
        try c.encodeIfPresent(details, forKey: .details)
        try c.encodeIfPresent(photoSearch, forKey: .photoSearch)
        try c.encodeIfPresent(outline?.map { $0.map { [$0.latitude, $0.longitude] } }, forKey: .outline)
        try c.encodeIfPresent(outlineArea, forKey: .outlineArea)
        try c.encodeIfPresent(credit, forKey: .credit)
        if !media.isEmpty { try c.encode(media, forKey: .media) }
    }

    /// The outline's south-west and north-east corners, for framing a map.
    public var outlineBounds: (southWest: Coordinate, northEast: Coordinate)? {
        guard let points = outline?.flatMap({ $0 }), let first = points.first else { return nil }
        var minLat = first.latitude, maxLat = first.latitude, minLon = first.longitude, maxLon = first.longitude
        for p in points {
            minLat = min(minLat, p.latitude); maxLat = max(maxLat, p.latitude)
            minLon = min(minLon, p.longitude); maxLon = max(maxLon, p.longitude)
        }
        return (Coordinate(latitude: minLat, longitude: minLon), Coordinate(latitude: maxLat, longitude: maxLon))
    }

    public var coordinate: Coordinate { Coordinate(latitude: latitude, longitude: longitude) }

    /// A whole diving region: its outline is drawn on its own page, not on the map.
    public var isRegion: Bool { types.contains(.region) }

    /// Inside any ring of the outline (even-odd rule); false without one.
    public func outlineContains(_ point: Coordinate) -> Bool {
        (outline ?? []).contains { RangePolygon.ring($0, contains: point) }
    }

    public func countryName(locale: Locale = .current) -> String {
        Countries.name(for: countryCode, locale: locale) ?? countryCode
    }

    /// "Area, State, Country", skipping blanks and an area that repeats the name.
    public func placeDescription(locale: Locale = .current) -> String {
        var parts = [area, state, countryName(locale: locale)].filter { !$0.isEmpty }
        if parts.first.map({ DiveSites.key($0) == DiveSites.key(name) }) == true { parts.removeFirst() }
        return parts.joined(separator: ", ")
    }

    /// The dive location a diver gets by choosing this site: name, link,
    /// pin, area, city, state and country.
    public func location(locale: Locale = .current) -> DiveLocation {
        DiveLocation(
            siteName: name,
            siteID: id,
            coordinate: coordinate,
            country: countryName(locale: locale),
            stateOrRegion: state.isEmpty ? nil : state,
            city: city,
            region: area == name ? "" : area,
            countryCode: countryCode
        )
    }
}

/// The shared dive site registry. The app bundles the approved sites
/// (Resources/DiveSites.json, generated by scripts/dive-sites/make-dive-sites.py)
/// so search and site pages work with no signal.
public struct DiveSiteRegistry: DiveSiteSource {
    public struct ListSource: Codable, Sendable, Equatable {
        public var title: String
        public var url: String
    }

    public let sites: [RegistrySite]
    /// Where the starter list came from.
    public let list: ListSource?
    /// The curated lists sites can be in, in display order.
    public let lists: [SiteList]
    /// When the pins and sources were last checked (yyyy-MM-dd).
    public let checkedOn: String?
    /// Goes up each time downloaded sites are added, so caches notice a
    /// change that keeps the number of sites. 0 for the bundled list.
    public let revision: Int
    private let byID: [UUID: RegistrySite]

    public init(sites: [RegistrySite], list: ListSource? = nil, lists: [SiteList] = [], checkedOn: String? = nil, revision: Int = 0) {
        self.revision = revision
        self.sites = sites
        self.list = list
        self.lists = lists
        self.checkedOn = checkedOn
        self.byID = Dictionary(sites.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// This registry with divers' published sites added (`SiteRegistryStore`).
    /// A site already here is kept as it is.
    public func adding(_ published: [RegistrySite], revision: Int) -> DiveSiteRegistry {
        DiveSiteRegistry(sites: sites + published.filter { byID[$0.id] == nil }, list: list, lists: lists, checkedOn: checkedOn, revision: revision)
    }

    /// Sites divers submitted.
    public var submittedSites: [RegistrySite] { sites.filter { $0.credit != nil } }

    // MARK: Loading

    public enum LoadError: Error { case missing, unreadable }

    private struct File: Codable {
        var version: Int
        var checkedOn: String?
        var list: ListSource?
        var lists: [SiteList]?
        var sites: [RegistrySite]
    }

    public static func decode(_ data: Data) throws -> DiveSiteRegistry {
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { throw LoadError.unreadable }
        return DiveSiteRegistry(sites: file.sites, list: file.list, lists: file.lists ?? [], checkedOn: file.checkedOn)
    }

    // MARK: Lists

    public func list(id: String) -> SiteList? { lists.first { $0.id == id } }

    /// The lists a site is in, in display order. Ids this registry doesn't
    /// describe are left out.
    public func lists(for site: RegistrySite) -> [SiteList] {
        lists.filter { site.lists.contains($0.id) }
    }

    /// Sites in a list, alphabetical.
    public func sites(inList id: String) -> [RegistrySite] {
        sites.filter { $0.lists.contains(id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The list a source URL credits, if any.
    public func list(creditedBy url: String) -> SiteList? { lists.first { $0.url == url } }

    public static func loadBundled() throws -> DiveSiteRegistry {
        guard let url = Bundle.module.url(forResource: "DiveSites", withExtension: "json") else { throw LoadError.missing }
        guard let data = try? Data(contentsOf: url) else { throw LoadError.unreadable }
        return try decode(data)
    }

    /// The bundled registry, loaded once. Empty if the file can't be read.
    public static let bundled: DiveSiteRegistry = (try? loadBundled()) ?? DiveSiteRegistry(sites: [])

    // MARK: Ids

    /// Fixed namespace; must match scripts/dive-sites/make-dive-sites.py.
    static let namespace = UUID(uuidString: "0b7e3f52-6c1d-5a4e-9f80-2d6c4b1a7e93")!

    /// UUID v5 of "site|country code|name" lowercased: the id the script
    /// gives the row, on every platform.
    public static func id(countryCode: String, name: String) -> UUID {
        UUIDv5.make(namespace: namespace, name: "site|\(countryCode)|\(name)".lowercased())
    }

    // MARK: Lookup

    public func site(id: UUID) -> RegistrySite? { byID[id] }

    /// Sites whose name, area, state or country matches every word typed,
    /// ignoring case and accents. Name matches come first, then the rest,
    /// each alphabetical. Empty text lists every site.
    public func searchSites(_ text: String, locale: Locale = .current) -> [RegistrySite] {
        let words = Countries.fold(text).split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init)
        let sorted = sites.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        guard !words.isEmpty else { return sorted }
        let matches = sorted.filter { site in
            let haystack = Countries.fold([site.name, site.area, site.state, site.countryName(locale: locale), site.countryCode].joined(separator: " "))
            return words.allSatisfy { haystack.contains($0) }
        }
        let inName = matches.filter { site in words.allSatisfy { Countries.fold(site.name).contains($0) } }
        return inName + matches.filter { !inName.contains($0) }
    }

    /// Sites near a point, nearest first.
    /// The other registry sites inside a region's outline, by name.
    public func sites(inRegion region: RegistrySite) -> [RegistrySite] {
        guard region.isRegion, region.outline != nil else { return [] }
        return sites.filter { $0.id != region.id && !$0.isRegion && region.outlineContains($0.coordinate) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func nearestSites(to point: Coordinate, limit: Int = 5, radiusMeters: Double = 50_000) -> [(site: RegistrySite, meters: Double)] {
        sites.map { ($0, DiveSites.distanceMeters(point, $0.coordinate)) }
            .filter { $0.1 <= radiusMeters }
            .sorted { $0.1 < $1.1 }
            .prefix(limit)
            .map { (site: $0.0, meters: $0.1) }
    }

    /// Sites grouped by country, countries and sites alphabetical.
    public func byCountry(_ sites: [RegistrySite]? = nil, locale: Locale = .current) -> [(country: Country, sites: [RegistrySite])] {
        let groups = Dictionary(grouping: sites ?? self.sites, by: \.countryCode)
        return groups.map { code, list in
            (country: Country(code: code, name: Countries.name(for: code, locale: locale) ?? code),
             sites: list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
        }
        .sorted { $0.country.name.localizedStandardCompare($1.country.name) == .orderedAscending }
    }

    // MARK: DiveSiteSource

    public func search(_ text: String) -> [DiveSiteOption] {
        searchSites(text).map { DiveSiteOption(location: $0.location(), origin: .registry) }
    }

    public func nearest(to point: Coordinate, limit: Int, radiusMeters: Double) -> [(site: DiveSiteOption, meters: Double)] {
        nearestSites(to: point, limit: limit, radiusMeters: radiusMeters)
            .map { (site: DiveSiteOption(location: $0.site.location(), origin: .registry), meters: $0.meters) }
    }

    // MARK: Dives at a site

    /// The diver's dives at a site, newest first: dives linked to it, and
    /// unlinked dives with the same name (ignoring case and spaces).
    public static func dives(at site: RegistrySite, in dives: [DiveLog]) -> [DiveLog] {
        let key = DiveSites.key(site.name)
        return dives.filter { dive in
            if let linked = dive.location.siteID { return linked == site.id }
            return DiveSites.key(dive.location.siteName) == key
        }
        .sorted { $0.startTime > $1.startTime }
    }

    /// The registry site a dive points at, by link, else by an exact name
    /// match when only one site has that name.
    public func site(for location: DiveLocation) -> RegistrySite? {
        if let id = location.siteID, let linked = site(id: id) { return linked }
        let key = DiveSites.key(location.siteName)
        guard !key.isEmpty else { return nil }
        let named = sites.filter { DiveSites.key($0.name) == key }
        return named.count == 1 ? named[0] : nil
    }
}

/// A curated "best dive sites" list a registry site can be in, such as
/// SCUBA Travel's Top 100. The app shows membership, not the ranking.
public struct SiteList: Codable, Sendable, Equatable, Hashable, Identifiable {
    /// Stable id stored in `RegistrySite.lists` and `dive_sites.lists`.
    public var id: String
    /// Full title with the publisher and year.
    public var title: String
    /// Short name for badges and map toggles.
    public var shortTitle: String
    public var url: String

    public init(id: String, title: String, shortTitle: String, url: String) {
        self.id = id
        self.title = title
        self.shortTitle = shortTitle
        self.url = url
    }
}

/// Where a registry pin's coordinates come from. OpenStreetMap data is ODbL:
/// any screen that shows such a pin credits "© OpenStreetMap contributors".
public enum PinSource: String, Sendable, Equatable {
    case openStreetMap, wikipedia, wikidata
    /// A page that publishes the site's coordinates: a wreck record, a park
    /// or county reef list, or a dive site guide (2026-12-12).
    case published
    /// Coordinates the app's own team confirmed ("pelagic:editor/<date>"),
    /// e.g. Serge's fix for Yellow Wall (2026-12-12). Not a link.
    case editor
    /// The pin of the diver who submitted the site, checked by the team
    /// when they published it ("pelagic:diver/<date>"). Not a link.
    case diver

    public static let editorPrefix = "pelagic:editor/"
    public static let diverPrefix = "pelagic:diver/"

    /// Sources that name no web page.
    public var isLink: Bool { self != .editor && self != .diver }

    public init?(url: String) {
        if url.hasPrefix(Self.editorPrefix) { self = .editor; return }
        if url.hasPrefix(Self.diverPrefix) { self = .diver; return }
        guard let parsed = URL(string: url), parsed.scheme == "https", let host = parsed.host()?.lowercased() else { return nil }
        if host == "www.openstreetmap.org" || host == "openstreetmap.org" { self = .openStreetMap }
        else if host.hasSuffix("wikipedia.org") { self = .wikipedia }
        else if host.hasSuffix("wikidata.org") { self = .wikidata }
        else { self = .published }
    }

    public static let openStreetMapAttribution = "© OpenStreetMap contributors"

    /// Shown at the bottom of every dive site page (Serge, 2026-12-27): many
    /// exact spots are never published, so a pin is a reference point only.
    public static let locationDisclaimer = "Locations are for reference only and may be approximate for logistical or safety reasons, or to protect local knowledge. Don't use them to navigate to a dive site. Check with a local dive operator for precise access information."
}
