#if canImport(ImageIO)
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Keeps dive photo files on the device: the original as picked, plus a
/// small JPEG thumbnail for grids. Files are named by `DivePhoto.id`, so the
/// dive's JSON only needs the id. Sync will upload these to Supabase Storage.
public struct PhotoStore: Sendable {
    public let directory: URL
    /// Longest side of a thumbnail, pixels.
    public static let thumbnailMaxPixels = 640

    public init(directory: URL) {
        self.directory = directory
    }

    /// The app's photo folder in Application Support.
    public static func live() throws -> PhotoStore {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return PhotoStore(directory: base.appendingPathComponent("DivePhotos", isDirectory: true))
    }

    public enum StoreError: Error, Equatable {
        /// The data is not an image ImageIO can read.
        case unreadableImage
    }

    /// Saves an image and returns the record to attach to a dive. The taken
    /// time comes from the photo's metadata; when it has no time zone the
    /// clock time is read in `timeZone` (the dive's).
    public func add(imageData: Data, libraryAssetID: String? = nil, timeZone: TimeZone = .current, now: Date = .now) throws -> DivePhoto {
        guard let info = Self.metadata(of: imageData, timeZone: timeZone) else { throw StoreError.unreadableImage }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let photo = DivePhoto(takenAt: info.takenAt, addedAt: now, pixelWidth: info.pixelWidth, pixelHeight: info.pixelHeight, libraryAssetID: libraryAssetID)
        try imageData.write(to: imageURL(for: photo.id), options: .atomic)
        if let thumbnail = Self.thumbnail(of: imageData, maxPixels: Self.thumbnailMaxPixels) {
            try thumbnail.write(to: thumbnailURL(for: photo.id), options: .atomic)
        }
        return photo
    }

    /// Links a video from the photo library: keeps a poster thumbnail made
    /// from `posterImageData` (any image ImageIO reads) and the details the
    /// library gave. The clip itself stays in the library.
    public func addVideoLink(libraryAssetID: String, posterImageData: Data?, takenAt: Date?, durationSeconds: Double?, pixelWidth: Int?, pixelHeight: Int?, now: Date = .now) throws -> DivePhoto {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let video = DivePhoto(kind: .video, takenAt: takenAt, addedAt: now, pixelWidth: pixelWidth, pixelHeight: pixelHeight, libraryAssetID: libraryAssetID, durationSeconds: durationSeconds)
        if let posterImageData, let thumbnail = Self.thumbnail(of: posterImageData, maxPixels: Self.thumbnailMaxPixels) {
            try thumbnail.write(to: thumbnailURL(for: video.id), options: .atomic)
        }
        return video
    }

    public func imageURL(for id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString, isDirectory: false)
    }

    public func thumbnailURL(for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString)-thumb.jpg", isDirectory: false)
    }

    /// Whether the original is on this device (it may only be in the cloud
    /// after a reinstall, once sync exists).
    public func hasImage(for id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: imageURL(for: id).path)
    }

    /// Saves files downloaded by sync. Either may be nil.
    public func store(original: Data?, thumbnail: Data?, for id: UUID) throws {
        guard original != nil || thumbnail != nil else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let original { try original.write(to: imageURL(for: id), options: .atomic) }
        if let thumbnail { try thumbnail.write(to: thumbnailURL(for: id), options: .atomic) }
    }

    /// Removes both files. Missing files are not an error.
    public func delete(id: UUID) throws {
        for url in [imageURL(for: id), thumbnailURL(for: id)] where FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    // MARK: Metadata

    public struct Metadata: Sendable, Equatable {
        public var takenAt: Date?
        public var pixelWidth: Int?
        public var pixelHeight: Int?
    }

    /// Pixel size (after rotation) and EXIF capture time. Nil when the data
    /// is not an image.
    public static func metadata(of data: Data, timeZone: TimeZone = .current) -> Metadata? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        var width = properties[kCGImagePropertyPixelWidth] as? Int
        var height = properties[kCGImagePropertyPixelHeight] as? Int
        // EXIF orientations 5 to 8 are rotated a quarter turn.
        if let orientation = properties[kCGImagePropertyOrientation] as? Int, (5...8).contains(orientation) {
            swap(&width, &height)
        }
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let taken = (exif[kCGImagePropertyExifDateTimeOriginal] as? String).flatMap {
            exifDate($0, offset: exif[kCGImagePropertyExifOffsetTimeOriginal] as? String, timeZone: timeZone)
        }
        return Metadata(takenAt: taken, pixelWidth: width, pixelHeight: height)
    }

    /// Parses EXIF "2026:03:14 09:41:07" with an optional "+08:00" offset.
    public static func exifDate(_ text: String, offset: String?, timeZone: TimeZone) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        formatter.timeZone = offset.flatMap(Self.zone(fromOffset:)) ?? timeZone
        return formatter.date(from: text.trimmingCharacters(in: .whitespaces))
    }

    /// "+08:00", "-05:30" or "Z" as a fixed-offset zone.
    static func zone(fromOffset text: String) -> TimeZone? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed == "Z" { return TimeZone(secondsFromGMT: 0) }
        let parts = trimmed.dropFirst().split(separator: ":")
        guard let sign = trimmed.first, sign == "+" || sign == "-", parts.count == 2,
              let hours = Int(parts[0]), let minutes = Int(parts[1]) else { return nil }
        let seconds = (hours * 3600 + minutes * 60) * (sign == "-" ? -1 : 1)
        return TimeZone(secondsFromGMT: seconds)
    }

    /// A JPEG no larger than `maxPixels` on its longest side, upright.
    /// Cuts the square `x, y, side` (pixels of the upright image) out of a
    /// photo and saves it as a JPEG of at most `maxPixels` a side. For the
    /// profile photo after "Move and Scale".
    public static func squareCrop(of data: Data, x: Double, y: Double, side: Double, maxPixels: Int) -> Data? {
        // Upright first, so the crop matches what the diver saw.
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
        ]
        guard let upright = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let rect = CGRect(x: x, y: y, width: side, height: side).integral
            .intersection(CGRect(x: 0, y: 0, width: upright.width, height: upright.height))
        guard !rect.isEmpty, let cropped = upright.cropping(to: rect) else { return nil }
        let outSide = min(cropped.width, cropped.height, maxPixels)
        guard let context = CGContext(data: nil, width: outSide, height: outSide, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: outSide, height: outSide))
        guard let image = context.makeImage() else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    public static func thumbnail(of data: Data, maxPixels: Int) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return jpeg(image, quality: 0.8)
    }

    /// The image as JPEG, with no metadata.
    static func jpeg(_ image: CGImage, quality: Double) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
#endif
