import Foundation

/// Where a dive site's photo slider looks for pictures. Photos come from
/// Wikimedia Commons (free licences) while the page is open and are never
/// stored by the app (Serge, 2026-12-12).
///
/// Only photos of the dive itself: a site gets a slider only when it has a
/// Commons search checked by hand to return photos of that site. Photos
/// merely taken nearby (land, towns, aerials) are not used (Serge,
/// 2026-12-12). Divers' own uploads will join later.
public enum SitePhotoSource: Sendable, Equatable {
    /// A Commons file search picked for the site (`RegistrySite.photoSearch`).
    case search(String)

    /// The site's checked search, or nil: no slider.
    public init?(site: RegistrySite) {
        guard let search = site.photoSearch?.trimmingCharacters(in: .whitespaces), !search.isEmpty else { return nil }
        self = .search(search)
    }
}

/// One photo for the slider, with the credit its licence asks for.
public struct SitePhoto: Sendable, Equatable, Identifiable, Hashable {
    /// The Commons file title, e.g. "File:Thistlegorm bow.jpg".
    public var id: String { title }
    public var title: String
    public var thumbnailURL: URL
    /// The file's page on Commons: full size, licence and author.
    public var pageURL: URL
    /// Plain text; "" when Commons gives none.
    public var author: String
    /// Short licence name, e.g. "CC BY-SA 4.0" ("" when not given).
    public var license: String

    public init(title: String, thumbnailURL: URL, pageURL: URL, author: String, license: String) {
        self.title = title
        self.thumbnailURL = thumbnailURL
        self.pageURL = pageURL
        self.author = author
        self.license = license
    }

    /// "Author · Licence", skipping blanks.
    public var credit: String {
        [author, license].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// Builds Wikimedia Commons API requests and reads the answers. Pure, so
/// every platform can follow the same rules and tests need no network.
public enum CommonsPhotos {
    public static let apiURL = URL(string: "https://commons.wikimedia.org/w/api.php")!

    /// One request that returns the files and their image info together.
    public static func requestURL(for source: SitePhotoSource, limit: Int = 20, thumbnailWidth: Int = 640) -> URL {
        var items: [URLQueryItem] = [
            .init(name: "action", value: "query"),
            .init(name: "format", value: "json"),
            .init(name: "formatversion", value: "2"),
            .init(name: "prop", value: "imageinfo"),
            .init(name: "iiprop", value: "url|mime|extmetadata"),
            .init(name: "iiurlwidth", value: String(thumbnailWidth)),
            .init(name: "iiextmetadatafilter", value: "Artist|LicenseShortName"),
        ]
        switch source {
        case .search(let text):
            items += [
                .init(name: "generator", value: "search"),
                .init(name: "gsrsearch", value: "\(text) filetype:bitmap"),
                .init(name: "gsrnamespace", value: "6"),
                .init(name: "gsrlimit", value: String(limit)),
            ]
        }
        var components = URLComponents(url: apiURL, resolvingAgainstBaseURL: false)!
        components.queryItems = items
        return components.url!
    }

    /// Commons' own page for browsing more of the search.
    public static func browseURL(for source: SitePhotoSource) -> URL {
        switch source {
        case .search(let text):
            var components = URLComponents(string: "https://commons.wikimedia.org/w/index.php")!
            components.queryItems = [
                .init(name: "title", value: "Special:MediaSearch"),
                .init(name: "type", value: "image"),
                .init(name: "search", value: text),
            ]
            return components.url!
        }
    }

    /// Photos only: maps (SVG), PDFs, TIFF scans and video are skipped.
    static let photoTypes: Set<String> = ["image/jpeg", "image/png", "image/webp"]

    public enum ParseError: Error { case unreadable }

    /// Reads an answer to `requestURL`. Results keep Commons' order (best
    /// match, or nearest first). No results is an empty list, not an error.
    public static func parse(_ data: Data) throws -> [SitePhoto] {
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else { throw ParseError.unreadable }
        let pages = (response.query?.pages ?? []).enumerated()
            .sorted { ($0.element.index ?? $0.offset) < ($1.element.index ?? $1.offset) }
            .map(\.element)
        return pages.compactMap { page in
            guard !isSpaceOrSatelliteImage(page.title), !isMapOrDiagram(page.title),
                  let info = page.imageinfo?.first,
                  let mime = info.mime, photoTypes.contains(mime),
                  let thumb = info.thumburl.flatMap(URL.init(string:)),
                  let pageURL = info.descriptionurl.flatMap(URL.init(string:)) else { return nil }
            return SitePhoto(
                title: page.title,
                thumbnailURL: thumb,
                pageURL: pageURL,
                author: plainText(info.extmetadata?["Artist"]?.value ?? ""),
                license: plainText(info.extmetadata?["LicenseShortName"]?.value ?? "")
            )
        }
    }

    /// Photos from orbit (space station, shuttle, satellites) are geotagged
    /// at the point below them, so they turn up "near" open-water pins.
    /// They aren't dive photos, so the slider skips them (Mac test, round 6).
    public static func isSpaceOrSatelliteImage(_ title: String) -> Bool {
        title.range(of: #"\bISS-?\d|\bSTS-?\d|\bPIA\d|Sentinel-?\d|Landsat|MODIS|ASTER\)|Terra \(|Aqua \(|from space|from orbit|satellite|Space Station|Expedition \d"#,
                    options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Maps and diagrams of a site are not photos of the dive.
    public static func isMapOrDiagram(_ title: String) -> Bool {
        title.range(of: #"\bmaps?\b|\bkarte\b|\bmapa\b|\bcarte\b|sch[ée]ma|diagram|\bchart\b"#,
                    options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Commons credits are HTML ("<a href=…>Jane Diver</a>"): keep the text.
    public static func plainText(_ html: String) -> String {
        var text = html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (entity, character) in [("&nbsp;", " "), ("&quot;", "\""), ("&#39;", "'"), ("&#039;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private struct Response: Decodable {
        struct Query: Decodable { var pages: [Page]? }
        struct Page: Decodable {
            var title: String
            var index: Int?
            var imageinfo: [Info]?
        }
        struct Info: Decodable {
            var thumburl: String?
            var descriptionurl: String?
            var mime: String?
            var extmetadata: [String: Meta]?
        }
        struct Meta: Decodable { var value: String? }
        var query: Query?
    }
}

/// Fetches a site's photos. A protocol so previews and tests can stand in
/// for the network.
public protocol SitePhotoFetching: Sendable {
    func photos(for source: SitePhotoSource) async throws -> [SitePhoto]
}

/// The live fetcher: one Commons API call per site page.
public struct CommonsPhotoFetcher: SitePhotoFetching {
    private let session: URLSession
    private let userAgent: String

    /// `appName` goes in the User-Agent, as Wikimedia asks of API clients.
    public init(appName: String, session: URLSession = .shared) {
        self.session = session
        self.userAgent = "\(appName.isEmpty ? "DiveLog" : appName)/1.0 (iOS dive log; photo slider)"
    }

    public func photos(for source: SitePhotoSource) async throws -> [SitePhoto] {
        var request = URLRequest(url: CommonsPhotos.requestURL(for: source), timeoutInterval: 20)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return try CommonsPhotos.parse(data)
    }
}
