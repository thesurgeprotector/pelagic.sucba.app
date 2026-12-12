import Foundation
import Testing
@testable import PelagicKit

@Suite("Site photos (Wikimedia Commons)")
struct SitePhotosTests {
    /// Shaped like a real answer (formatversion 2, checked 2026-12-12);
    /// titles, people and URLs are placeholders.
    let fixture = #"""
    {"batchcomplete":true,"query":{"pages":[
      {"pageid":3,"ns":6,"title":"File:Sample wreck stern (placeholder).jpg","index":2,"imageinfo":[{
        "thumburl":"https://upload.wikimedia.org/thumb/stern-640px.jpg","url":"https://upload.wikimedia.org/stern.jpg",
        "descriptionurl":"https://commons.wikimedia.org/wiki/File:Sample_wreck_stern_(placeholder).jpg","mime":"image/jpeg",
        "extmetadata":{"Artist":{"value":"<a href=\"//commons.wikimedia.org/wiki/User:Sample\">Sample Diver</a>, edited by <a href=\"#\">Second&nbsp;Editor</a>"},"LicenseShortName":{"value":"CC BY-SA 3.0"}}}]},
      {"pageid":1,"ns":6,"title":"File:Sample wreck bow (placeholder).jpg","index":1,"imageinfo":[{
        "thumburl":"https://upload.wikimedia.org/thumb/bow-640px.jpg","url":"https://upload.wikimedia.org/bow.jpg",
        "descriptionurl":"https://commons.wikimedia.org/wiki/File:Sample_wreck_bow_(placeholder).jpg","mime":"image/jpeg",
        "extmetadata":{"LicenseShortName":{"value":"Public domain"}}}]},
      {"pageid":2,"ns":6,"title":"File:Sample reef map (placeholder).svg","index":3,"imageinfo":[{
        "thumburl":"https://upload.wikimedia.org/thumb/map-640px.png","descriptionurl":"https://commons.wikimedia.org/wiki/File:Map.svg","mime":"image/svg+xml"}]},
      {"pageid":4,"ns":6,"title":"File:Sample scan (placeholder).pdf","index":4,"imageinfo":[{"mime":"application/pdf"}]}
    ]}}
    """#

    @Test func parsesPhotosInCommonsOrderAndSkipsMapsAndDocuments() throws {
        let photos = try CommonsPhotos.parse(Data(fixture.utf8))
        #expect(photos.map(\.title) == ["File:Sample wreck bow (placeholder).jpg", "File:Sample wreck stern (placeholder).jpg"])
        #expect(photos[0].thumbnailURL.absoluteString == "https://upload.wikimedia.org/thumb/bow-640px.jpg")
        #expect(photos[0].pageURL.absoluteString == "https://commons.wikimedia.org/wiki/File:Sample_wreck_bow_(placeholder).jpg")
        #expect(photos[0].author == "")
        #expect(photos[0].credit == "Public domain")
        #expect(photos[1].author == "Sample Diver, edited by Second Editor")
        #expect(photos[1].license == "CC BY-SA 3.0")
    }

    @Test func noResultsIsEmptyAndJunkIsAnError() throws {
        #expect(try CommonsPhotos.parse(Data(#"{"batchcomplete":true}"#.utf8)).isEmpty)
        #expect(throws: CommonsPhotos.ParseError.self) { try CommonsPhotos.parse(Data("<html>".utf8)) }
    }

    @Test func photosFromOrbitAreSkipped() throws {
        for title in ["File:ISS006-E-43189 - View of Egypt.jpg", "File:ISS-38 Great Lakes at night.jpg", "File:Great Blue Hole, Belize (ASTER).jpg",
                      "File:STS-41 Earth view.jpg", "File:PIA17942-Sample.jpg", "File:Belize reef from Sentinel-2C ESA501418.jpg",
                      "File:Lake Erie satellite photo.jpg", "File:Sample reef from space (placeholder).jpg"] {
            #expect(CommonsPhotos.isSpaceOrSatelliteImage(title), "\(title)")
        }
        for title in ["File:Thistlegorm train parts.jpg", "File:Sample wreck stern (placeholder).jpg", "File:Missile on the Thistlegorm.jpg", "File:Asteroid sea star.jpg"] {
            #expect(!CommonsPhotos.isSpaceOrSatelliteImage(title), "\(title)")
        }
        let orbit = #"{"query":{"pages":[{"title":"File:ISS030-E-27 Gulf.jpg","index":1,"imageinfo":[{"thumburl":"https://example.com/a.jpg","descriptionurl":"https://example.com/a","mime":"image/jpeg"}]}]}}"#
        #expect(try CommonsPhotos.parse(Data(orbit.utf8)).isEmpty)
    }

    @Test func creditHTMLBecomesText() {
        #expect(CommonsPhotos.plainText(#"<a href="x">Jo &amp; Sam</a>"#) == "Jo & Sam")
        #expect(CommonsPhotos.plainText("  Plain   name ") == "Plain name")
    }

    @Test func sourceFollowsTheSite() {
        let point = Coordinate(latitude: 10, longitude: 120)
        let searched = RegistrySite(id: UUID(), name: "Sample Reef (placeholder)", countryCode: "PH", latitude: 10, longitude: 120, photoSearch: "\"Sample Reef\"")
        #expect(SitePhotoSource(site: searched) == .search("\"Sample Reef\""))
        let island = RegistrySite(id: UUID(), name: "Sample Island (placeholder)", countryCode: "PH", latitude: 10, longitude: 120, pin: .nearby)
        #expect(SitePhotoSource(site: island) == .nearby(point, radiusMeters: 5_000))
        let town = RegistrySite(id: UUID(), name: "Sample Town (placeholder)", countryCode: "PH", latitude: 10, longitude: 120, pin: .area)
        #expect(SitePhotoSource(site: town) == .nearby(point, radiusMeters: 10_000))
    }

    @Test func requestsAskForImageInfoInOneCall() throws {
        let search = try #require(URLComponents(url: CommonsPhotos.requestURL(for: .search("Thistlegorm"), limit: 12), resolvingAgainstBaseURL: false))
        let s = Dictionary(uniqueKeysWithValues: (search.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(search.host == "commons.wikimedia.org")
        #expect(s["generator"] == "search")
        #expect(s["gsrsearch"] == "Thistlegorm filetype:bitmap")
        #expect(s["gsrnamespace"] == "6")
        #expect(s["gsrlimit"] == "12")
        #expect(s["prop"] == "imageinfo")
        #expect(s["formatversion"] == "2")

        let near = try #require(URLComponents(url: CommonsPhotos.requestURL(for: .nearby(Coordinate(latitude: 27.8142, longitude: 33.92), radiusMeters: 50_000)), resolvingAgainstBaseURL: false))
        let n = Dictionary(uniqueKeysWithValues: (near.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(n["generator"] == "geosearch")
        #expect(n["ggscoord"] == "27.8142|33.92")
        #expect(n["ggsradius"] == "10000") // Commons' widest radius.
    }

    @Test func browseLinks() {
        #expect(CommonsPhotos.browseURL(for: .search("Silfra")).absoluteString
                == "https://commons.wikimedia.org/w/index.php?title=Special:MediaSearch&type=image&search=Silfra")
        #expect(CommonsPhotos.browseURL(for: .nearby(Coordinate(latitude: 1.5, longitude: -2.25), radiusMeters: 5_000)).absoluteString
                == "https://commons.wikimedia.org/wiki/Special:Nearby#/coord/1.5,-2.25")
    }

    @Test func everyBundledSiteHasAPhotoSource() {
        let registry = DiveSiteRegistry.bundled
        let searched = registry.sites.filter { $0.photoSearch != nil }
        #expect(searched.count >= 60)
        #expect(registry.sites.first { $0.name == "SS Thistlegorm" }?.photoSearch == "Thistlegorm")
    }
}
