import Foundation

/// Reports of one species by month near any place, fetched live.
///
/// The bundled species list carries reports for its own places (Catalina
/// and every registry dive site). A dive anywhere else asks the same
/// sources the bundled pull uses (scripts/species/pull-group.py), for that
/// one species, while the page is open: iNaturalist sightings and OBIS
/// survey records within the radius. Answers are cached on the device so
/// the chart still shows offline once it has been seen.
///
/// Request building and parsing are pure so every platform follows the
/// same rules and tests need no network.
public enum SpeciesReportsLookup {
    public static let radiusKm: Double = 20

    /// iNaturalist month-of-year histogram. `researchOnly` true gives
    /// confirmed sightings; false gives every verifiable sighting.
    public static func inaturalistURL(taxonID: Int, near point: Coordinate, radiusKm: Double = radiusKm, researchOnly: Bool) -> URL {
        var c = URLComponents(string: "https://api.inaturalist.org/v1/observations/histogram")!
        c.queryItems = [
            .init(name: "taxon_id", value: String(taxonID)),
            .init(name: "lat", value: String(format: "%.4f", point.latitude)),
            .init(name: "lng", value: String(format: "%.4f", point.longitude)),
            .init(name: "radius", value: String(Int(radiusKm))),
            .init(name: "interval", value: "month_of_year"),
            .init(name: "date_field", value: "observed"),
            researchOnly ? .init(name: "quality_grade", value: "research") : .init(name: "verifiable", value: "true"),
        ]
        return c.url!
    }

    /// OBIS records of the species inside a circle around the point.
    public static func obisURL(aphiaID: Int, near point: Coordinate, radiusKm: Double = radiusKm, limit: Int = 10_000) -> URL {
        var c = URLComponents(string: "https://api.obis.org/v3/occurrence")!
        c.queryItems = [
            .init(name: "taxonid", value: String(aphiaID)),
            .init(name: "geometry", value: circleWKT(point, radiusKm: radiusKm)),
            .init(name: "size", value: String(limit)),
            .init(name: "fields", value: "month,eventDate,datasetName"),
        ]
        return c.url!
    }

    /// A 24-sided circle as WKT, longitude first, like the pull script.
    public static func circleWKT(_ center: Coordinate, radiusKm: Double) -> String {
        let points = (0...24).map { i -> String in
            let p = center.offset(km: radiusKm, bearingDegrees: Double(i) / 24 * 360)
            return String(format: "%.3f %.3f", p.longitude, p.latitude)
        }
        return "POLYGON((" + points.joined(separator: ",") + "))"
    }

    /// Twelve counts (January first) from an iNaturalist histogram answer.
    public static func parseHistogram(_ data: Data) throws -> [Int] {
        struct Answer: Decodable {
            struct Results: Decodable { let month_of_year: [String: Int] }
            let results: Results
        }
        let months = try JSONDecoder().decode(Answer.self, from: data).results.month_of_year
        return (1...12).map { max(0, months[String($0)] ?? 0) }
    }

    /// Twelve counts from an OBIS answer. Records from OBIS's copy of
    /// iNaturalist are skipped so a sighting is never counted twice; the
    /// month comes from `month`, else from `eventDate`.
    public static func parseOBIS(_ data: Data) throws -> [Int] {
        struct Answer: Decodable {
            struct Record: Decodable {
                let month: FlexibleInt?
                let eventDate: String?
                let datasetName: String?
            }
            let results: [Record]?
        }
        var counts = Array(repeating: 0, count: 12)
        for record in try JSONDecoder().decode(Answer.self, from: data).results ?? [] {
            if record.datasetName?.range(of: "inaturalist", options: .caseInsensitive) != nil { continue }
            var month = record.month?.value ?? 0
            if !(1...12).contains(month), let date = record.eventDate, date.count >= 7,
               date.prefix(4).allSatisfy(\.isNumber), date[date.index(date.startIndex, offsetBy: 4)] == "-" {
                month = Int(date.dropFirst(5).prefix(2)) ?? 0
            }
            if (1...12).contains(month) { counts[month - 1] += 1 }
        }
        return counts
    }

    /// Combines the three answers like the bundled data: confirmed
    /// sightings, the rest of the verifiable sightings as unconfirmed, and
    /// survey records.
    public static func reports(species: String, research: [Int], verifiable: [Int], survey: [Int]) -> AreaSpeciesReports {
        let unconfirmed = (0..<12).map { i in max(0, value(verifiable, i) - value(research, i)) }
        return AreaSpeciesReports(species: species, sightings: research, unconfirmed: unconfirmed, survey: survey)
    }

    private static func value(_ list: [Int], _ i: Int) -> Int { i < list.count ? list[i] : 0 }

    /// The cache key for a species near a point: about 1 km precision, so
    /// dives at the same spot share one answer.
    public static func cacheKey(species: String, near point: Coordinate) -> String {
        let safe = species.replacingOccurrences(of: ":", with: "-")
        return String(format: "%@_%.2f_%.2f", safe, point.latitude, point.longitude)
    }
}

/// OBIS sometimes sends the month as a string.
struct FlexibleInt: Decodable {
    let value: Int?
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let i = try? c.decode(Int.self) { value = i }
        else if let s = try? c.decode(String.self) { value = Int(s) }
        else { value = nil }
    }
}

/// Where the live reports come from; tests pass a fake.
public protocol SpeciesReportsFetching: Sendable {
    func data(from url: URL) async throws -> Data
}

public struct URLSessionSpeciesReportsFetcher: SpeciesReportsFetching {
    public init() {}
    public func data(from url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return data
    }
}

/// Fetches and caches live reports for one species near a place.
public struct SpeciesReportsService: Sendable {
    public struct Cached: Codable, Sendable, Equatable {
        public var fetched: Date
        public var reports: AreaSpeciesReports
    }

    public var fetcher: any SpeciesReportsFetching
    /// Folder for cached answers; nil keeps nothing.
    public var cacheDirectory: URL?
    /// Cached answers younger than this are used without asking again.
    public var maxAge: TimeInterval = 30 * 24 * 3600

    public init(fetcher: any SpeciesReportsFetching = URLSessionSpeciesReportsFetcher(), cacheDirectory: URL? = Self.defaultCacheDirectory) {
        self.fetcher = fetcher
        self.cacheDirectory = cacheDirectory
    }

    public static var defaultCacheDirectory: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("SpeciesReports", isDirectory: true)
    }

    /// A cached answer of any age, for showing while offline.
    public func cached(for profile: SpeciesProfile, near point: Coordinate) -> Cached? {
        guard let file = cacheFile(profile, point), let data = try? Data(contentsOf: file) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(Cached.self, from: data)
    }

    /// Fresh enough cached reports, else a live fetch (then cached).
    /// Throws when offline and nothing is cached.
    public func reports(for profile: SpeciesProfile, near point: Coordinate, now: Date = .now) async throws -> AreaSpeciesReports {
        let old = cached(for: profile, near: point)
        if let old, now.timeIntervalSince(old.fetched) < maxAge { return old.reports }
        do {
            let fresh = try await fetch(profile, point)
            store(Cached(fetched: now, reports: fresh), profile, point)
            return fresh
        } catch {
            if let old { return old.reports }
            throw error
        }
    }

    func fetch(_ profile: SpeciesProfile, _ point: Coordinate) async throws -> AreaSpeciesReports {
        var research = Array(repeating: 0, count: 12)
        var verifiable = research
        if let taxon = profile.inaturalistTaxonID {
            async let r = fetcher.data(from: SpeciesReportsLookup.inaturalistURL(taxonID: taxon, near: point, researchOnly: true))
            async let v = fetcher.data(from: SpeciesReportsLookup.inaturalistURL(taxonID: taxon, near: point, researchOnly: false))
            research = try SpeciesReportsLookup.parseHistogram(try await r)
            verifiable = try SpeciesReportsLookup.parseHistogram(try await v)
        }
        let survey = try SpeciesReportsLookup.parseOBIS(try await fetcher.data(from: SpeciesReportsLookup.obisURL(aphiaID: profile.aphiaID, near: point)))
        return SpeciesReportsLookup.reports(species: profile.id, research: research, verifiable: verifiable, survey: survey)
    }

    private func cacheFile(_ profile: SpeciesProfile, _ point: Coordinate) -> URL? {
        cacheDirectory?.appendingPathComponent(SpeciesReportsLookup.cacheKey(species: profile.id, near: point) + ".json")
    }

    private func store(_ cached: Cached, _ profile: SpeciesProfile, _ point: Coordinate) {
        guard let dir = cacheDirectory, let file = cacheFile(profile, point) else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? encoder.encode(cached).write(to: file, options: .atomic)
    }
}
