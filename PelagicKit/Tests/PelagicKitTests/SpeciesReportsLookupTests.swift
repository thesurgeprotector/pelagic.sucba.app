import Foundation
import Testing
@testable import PelagicKit

/// Live month reports for places outside the bundled list, the date-line
/// cut for range maps and full-size photos (Serge, 2026-12-13).
struct SpeciesReportsLookupTests {
    let monterey = Coordinate(latitude: 36.6, longitude: -121.9)

    // MARK: Requests

    @Test func inaturalistRequestMatchesThePullScript() throws {
        let url = SpeciesReportsLookup.inaturalistURL(taxonID: 47149, near: monterey, researchOnly: true)
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let q = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        #expect(url.path == "/v1/observations/histogram")
        #expect(q["taxon_id"] == "47149")
        #expect(q["radius"] == "20")
        #expect(q["interval"] == "month_of_year")
        #expect(q["date_field"] == "observed")
        #expect(q["quality_grade"] == "research")
        #expect(q["verifiable"] == nil)
        let all = SpeciesReportsLookup.inaturalistURL(taxonID: 47149, near: monterey, researchOnly: false)
        #expect(all.absoluteString.contains("verifiable=true"))
        #expect(!all.absoluteString.contains("quality_grade"))
    }

    @Test func obisRequestUsesACircle() throws {
        let url = SpeciesReportsLookup.obisURL(aphiaID: 276694, near: monterey)
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let geometry = try #require(items.first { $0.name == "geometry" }?.value)
        #expect(geometry.hasPrefix("POLYGON(("))
        // 25 points, closed, longitude first.
        let points = geometry.dropFirst(9).dropLast(2).split(separator: ",")
        #expect(points.count == 25)
        #expect(points.first == points.last)
        let first = points[0].split(separator: " ").compactMap { Double($0) }
        #expect(abs(first[0] - -121.9) < 0.01)
        #expect(abs(first[1] - (36.6 + 20 / 111.2)) < 0.01)
    }

    // MARK: Parsing

    @Test func histogramParsesTwelveMonths() throws {
        let json = #"{"total_results":12,"results":{"month_of_year":{"1":3,"2":0,"7":12,"12":5}}}"#
        let months = try SpeciesReportsLookup.parseHistogram(Data(json.utf8))
        #expect(months == [3, 0, 0, 0, 0, 0, 12, 0, 0, 0, 0, 5])
    }

    @Test func obisSkipsINaturalistAndReadsDates() throws {
        let json = """
        {"total":5,"results":[
          {"month":"3","datasetName":"Reef Check"},
          {"month":3},
          {"eventDate":"2019-08-14T10:00:00Z","datasetName":"A survey"},
          {"month":5,"datasetName":"iNaturalist research-grade observations"},
          {"eventDate":"unknown"}
        ]}
        """
        let months = try SpeciesReportsLookup.parseOBIS(Data(json.utf8))
        #expect(months == [0, 0, 2, 0, 0, 0, 0, 1, 0, 0, 0, 0])
        #expect(try SpeciesReportsLookup.parseOBIS(Data(#"{"total":0}"#.utf8)) == Array(repeating: 0, count: 12))
    }

    @Test func unconfirmedIsVerifiableMinusResearch() {
        let r = SpeciesReportsLookup.reports(species: "worms:1", research: [2, 0, 1], verifiable: [3, 1, 1], survey: [0, 4])
        #expect(r.sightings.prefix(3) == [2, 0, 1])
        #expect(r.unconfirmed.prefix(3) == [1, 1, 0])
        #expect(r.survey.prefix(2) == [0, 4])
        #expect(r.yearTotal == 9)
        #expect(r.total(month: 2) == 5)
    }

    // MARK: Service

    @Test func serviceFetchesThenUsesTheCache() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("species-reports-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fetcher = FakeFetcher()
        let service = SpeciesReportsService(fetcher: fetcher, cacheDirectory: dir)
        let profile = SpeciesProfile(id: "worms:276694", scientificName: "Heterodontus francisci", commonName: "Horn shark",
                                     category: "sharks", aphiaID: 276694, inaturalistTaxonID: 47149)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let first = try await service.reports(for: profile, near: monterey, now: now)
        #expect(first.sightings[11] == 4)
        #expect(first.unconfirmed[11] == 2)
        #expect(first.survey[2] == 1)
        #expect(await fetcher.calls == 3)
        // Within 30 days: no new requests.
        _ = try await service.reports(for: profile, near: monterey, now: now.addingTimeInterval(86_400))
        #expect(await fetcher.calls == 3)
        // Old cache and offline: the old answer is still shown.
        await fetcher.goOffline()
        let offline = try await service.reports(for: profile, near: monterey, now: now.addingTimeInterval(60 * 86_400))
        #expect(offline == first)
        // Nothing cached and offline: an error.
        await #expect(throws: (any Error).self) {
            try await service.reports(for: profile, near: Coordinate(latitude: 0, longitude: 0), now: now)
        }
    }

    @Test func noINaturalistTaxonStillAsksOBIS() async throws {
        let fetcher = FakeFetcher()
        let service = SpeciesReportsService(fetcher: fetcher, cacheDirectory: nil)
        let profile = SpeciesProfile(id: "worms:1", scientificName: "X y", commonName: "X", category: "sharks", aphiaID: 1)
        let r = try await service.reports(for: profile, near: monterey)
        #expect(r.sightings == Array(repeating: 0, count: 12))
        #expect(r.survey[2] == 1)
        #expect(await fetcher.calls == 1)
    }

    // MARK: Date line

    @Test func rangeAcrossTheDateLineIsDrawnInOnePiece() throws {
        // Fiji-side and Samoa-side areas, nothing in the Atlantic.
        let west = RangePolygon(outer: [.init(latitude: -20, longitude: 170), .init(latitude: -10, longitude: 170), .init(latitude: -10, longitude: 180), .init(latitude: -20, longitude: 180)])
        let east = RangePolygon(outer: [.init(latitude: -20, longitude: -180), .init(latitude: -10, longitude: -180), .init(latitude: -10, longitude: -170), .init(latitude: -20, longitude: -170)])
        let asia = RangePolygon(outer: [.init(latitude: 0, longitude: 100), .init(latitude: 10, longitude: 100), .init(latitude: 10, longitude: 120)])
        let range = SpeciesRange(seen: [west, east, asia])
        let cut = try #require(range.dateLineCut())
        #expect(cut > -170 && cut < 100)
        let moved = SpeciesRange.shifted(east, cut: cut)
        // The halves overlap a little at 180° so no hairline shows.
        let o = SpeciesRange.seamOverlap
        #expect(moved.outer.map(\.longitude) == [180 - o, 180 - o, 190, 190])
        #expect(SpeciesRange.shifted(west, cut: cut).outer.map(\.longitude) == [170, 170, 180 + o, 180 + o])
        #expect(SpeciesRange.shifted(asia, cut: cut) == asia)
        #expect(SpeciesRange.shifted(east, cut: nil) == east)
        #expect(SpeciesRange.shifted(Coordinate(latitude: -14, longitude: -171), cut: cut).longitude == 189)
    }

    @Test func rangeAwayFromTheDateLineIsLeftAlone() {
        let caribbean = RangePolygon(outer: [.init(latitude: 10, longitude: -90), .init(latitude: 25, longitude: -90), .init(latitude: 25, longitude: -60)])
        let range = SpeciesRange(common: [caribbean])
        #expect(range.dateLineCut() == nil)
        #expect(range.dateLineCut(including: [Coordinate(latitude: 20, longitude: -80)]) == nil)
    }

    @Test func bundledPacificRangesGetACut() throws {
        let db = SpeciesDatabase.bundled
        let greyReef = try #require(db.findSpecies("grey reef").first)
        let cut = try #require(greyReef.range.dateLineCut())
        // The empty stretch is the Atlantic, not the Pacific.
        #expect(cut > -80 && cut < 0)
    }

    // MARK: Photos and life list

    @Test func largePhotoURL() {
        let photo = SpeciesPhoto(url: URL(string: "https://inaturalist-open-data.s3.amazonaws.com/photos/89423513/medium.jpg")!, credit: nil,
                                 license: "CC0", licenseURL: URL(string: "https://creativecommons.org/publicdomain/zero/1.0/")!,
                                 sourceURL: URL(string: "https://www.inaturalist.org/photos/89423513")!)
        #expect(photo.largeURL.absoluteString == "https://inaturalist-open-data.s3.amazonaws.com/photos/89423513/large.jpg")
        let other = SpeciesPhoto(url: URL(string: "https://example.org/medium.jpg")!, credit: nil, license: "CC0",
                                 licenseURL: photo.licenseURL, sourceURL: photo.sourceURL)
        #expect(other.largeURL == other.url)
    }

    @Test func lifeListRemembersTheLastPlace() {
        let early = DiveLog(id: UUID(), startTime: Date(timeIntervalSince1970: 1_700_000_000), timeZoneIdentifier: "UTC",
                            location: DiveLocation(siteName: "Catalina", coordinate: Coordinate(latitude: 33.39, longitude: -118.42)))
        var late = DiveLog(id: UUID(), startTime: Date(timeIntervalSince1970: 1_710_000_000), timeZoneIdentifier: "UTC",
                           location: DiveLocation(siteName: "Monterey", coordinate: monterey))
        var first = early
        first.species = [SpeciesSighting(name: "Horn shark", speciesID: "worms:276694")]
        late.species = [SpeciesSighting(name: "Horn shark", speciesID: "worms:276694")]
        let entry = LifeList.entries(from: [first, late]).first
        #expect(entry?.lastLocation?.siteName == "Monterey")
    }
}

private actor FakeFetcher: SpeciesReportsFetching {
    var calls = 0
    var offline = false

    func goOffline() { offline = true }

    func data(from url: URL) async throws -> Data {
        calls += 1
        if offline { throw URLError(.notConnectedToInternet) }
        let text = url.absoluteString
        if text.contains("quality_grade=research") {
            return Data(#"{"results":{"month_of_year":{"12":4}}}"#.utf8)
        }
        if text.contains("verifiable=true") {
            return Data(#"{"results":{"month_of_year":{"12":6}}}"#.utf8)
        }
        return Data(#"{"results":[{"month":3,"datasetName":"Survey"}]}"#.utf8)
    }
}

@Suite struct RangePolygonBoundsTests {
    let square = RangePolygon(outer: [.init(latitude: 0, longitude: 0), .init(latitude: 10, longitude: 0), .init(latitude: 10, longitude: 10), .init(latitude: 0, longitude: 10)],
                              holes: [[.init(latitude: 4, longitude: 4), .init(latitude: 6, longitude: 4), .init(latitude: 6, longitude: 6), .init(latitude: 4, longitude: 6)]])

    @Test func pointsOutsideTheBoxAreOutside() {
        #expect(!square.contains(.init(latitude: 20, longitude: 5)))
        #expect(!square.contains(.init(latitude: 5, longitude: -1)))
    }

    @Test func boxCheckKeepsInsideAndHoles() {
        #expect(square.contains(.init(latitude: 2, longitude: 2)))
        #expect(!square.contains(.init(latitude: 5, longitude: 5)))
    }

    @Test func boxFollowsAnEditedRing() {
        var moved = square
        moved.outer = moved.outer.map { .init(latitude: $0.latitude + 50, longitude: $0.longitude) }
        moved.holes = []
        #expect(moved.contains(.init(latitude: 52, longitude: 2)))
        #expect(!moved.contains(.init(latitude: 2, longitude: 2)))
    }

    @Test func decodedPolygonsGetTheirBox() throws {
        let data = Data(#"{"outer":[[0,0],[10,0],[10,10],[0,10]]}"#.utf8)
        let decoded = try JSONDecoder().decode(RangePolygon.self, from: data)
        #expect(decoded.contains(.init(latitude: 5, longitude: 5)))
        #expect(!decoded.contains(.init(latitude: 15, longitude: 5)))
    }
}
