import Foundation

/// A photo or video of a dive site, sent with a submission (Serge,
/// 2026-12-31). Only this small record is in the site; the files are named
/// by the site and media ids in the `site-media` bucket (see `path(site:)`
/// and `supabase/migrations/20261231220000_site_submission_media.sql`).
public struct SiteMedia: Codable, Sendable, Equatable, Hashable, Identifiable {
    public enum Kind: String, Codable, Sendable { case photo, video }

    /// Per site. A guess that keeps a submission quick to send and review.
    public static let maxCount = 10
    /// Longest video; the rest is cut off.
    public static let maxVideoSeconds: Double = 60
    /// The bucket's limit for one file.
    public static let maxBytes = 50 * 1024 * 1024
    /// Longest side of a photo, pixels.
    public static let maxPixels = 2560

    public var id: UUID
    public var kind: Kind
    public var pixelWidth: Int?
    public var pixelHeight: Int?
    public var durationSeconds: Double?
    public var addedAt: Date

    public init(id: UUID = UUID(), kind: Kind = .photo, pixelWidth: Int? = nil, pixelHeight: Int? = nil, durationSeconds: Double? = nil, addedAt: Date = .now) {
        self.id = id
        self.kind = kind
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.durationSeconds = durationSeconds
        self.addedAt = addedAt
    }

    private enum CodingKeys: String, CodingKey { case id, kind, pixelWidth, pixelHeight, durationSeconds, addedAt }

    /// A kind this app doesn't know fails, so the item is left out.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(Kind.self, forKey: .kind)
        pixelWidth = try c.decodeIfPresent(Int.self, forKey: .pixelWidth)
        pixelHeight = try c.decodeIfPresent(Int.self, forKey: .pixelHeight)
        durationSeconds = try c.decodeIfPresent(Double.self, forKey: .durationSeconds)
        // The public list is read by a decoder without the date format.
        addedAt = (try? c.decodeIfPresent(Date.self, forKey: .addedAt)) ?? .distantPast
    }

    // MARK: Files

    public var fileName: String { "\(id.uuidString.lowercased()).\(kind == .video ? "mp4" : "jpg")" }
    public var thumbnailName: String { "\(id.uuidString.lowercased())-thumb.jpg" }
    public var contentType: String { kind == .video ? "video/mp4" : "image/jpeg" }

    /// The file's path in the bucket. No account id in it, so a site
    /// submitted anonymously stays anonymous.
    public func path(site: UUID) -> String { "\(site.uuidString.lowercased())/\(fileName)" }
    public func thumbnailPath(site: UUID) -> String { "\(site.uuidString.lowercased())/\(thumbnailName)" }
}

extension KeyedDecodingContainer {
    /// Media items this app can read; missing or odd ones are left out.
    func decodeMedia(forKey key: Key) throws -> [SiteMedia] {
        (try decodeIfPresent([Lossy<SiteMedia>].self, forKey: key) ?? []).compactMap(\.value)
    }
}
