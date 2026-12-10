#if canImport(ImageIO) && canImport(CoreGraphics)
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PelagicKit

struct PhotoStoreTests {
    /// A solid-color JPEG with optional EXIF capture time and orientation.
    private func jpeg(width: Int, height: Int, taken: String? = nil, offset: String? = nil, orientation: Int? = nil) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil))
        var exif: [CFString: Any] = [:]
        if let taken { exif[kCGImagePropertyExifDateTimeOriginal] = taken }
        if let offset { exif[kCGImagePropertyExifOffsetTimeOriginal] = offset }
        var properties: [CFString: Any] = [kCGImagePropertyExifDictionary: exif]
        if let orientation { properties[kCGImagePropertyOrientation] = orientation }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    private func tempStore() -> PhotoStore {
        PhotoStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("PhotoStoreTests-\(UUID().uuidString)"))
    }

    @Test func readsSizeAndCaptureTimeWithOffset() throws {
        let data = try jpeg(width: 40, height: 30, taken: "2026:03:14 09:41:07", offset: "+08:00")
        let info = try #require(PhotoStore.metadata(of: data, timeZone: TimeZone(identifier: "America/New_York")!))
        #expect(info.pixelWidth == 40)
        #expect(info.pixelHeight == 30)
        // 09:41:07 at +08:00 is 01:41:07 UTC; the offset beats the fallback zone.
        #expect(info.takenAt == ISO8601DateFormatter().date(from: "2026-03-14T01:41:07Z"))
    }

    @Test func captureTimeWithoutOffsetUsesTheDiveZone() throws {
        let data = try jpeg(width: 10, height: 10, taken: "2026:03:14 09:41:07")
        let info = try #require(PhotoStore.metadata(of: data, timeZone: TimeZone(identifier: "Asia/Manila")!))
        #expect(info.takenAt == ISO8601DateFormatter().date(from: "2026-03-14T01:41:07Z"))
    }

    @Test func rotatedPhotoSwapsSize() throws {
        let data = try jpeg(width: 40, height: 30, orientation: 6)
        let info = try #require(PhotoStore.metadata(of: data))
        #expect(info.pixelWidth == 30)
        #expect(info.pixelHeight == 40)
        #expect(info.takenAt == nil)
    }

    @Test func videoLinkKeepsOnlyAPoster() throws {
        let store = tempStore()
        let poster = try jpeg(width: 1920, height: 1080)
        let video = try store.addVideoLink(libraryAssetID: "clip-1", posterImageData: poster, takenAt: nil, durationSeconds: 42, pixelWidth: 3840, pixelHeight: 2160)
        #expect(video.kind == .video)
        #expect(video.libraryAssetID == "clip-1")
        #expect(video.durationSeconds == 42)
        #expect(!store.hasImage(for: video.id)) // no copy of the clip
        #expect(FileManager.default.fileExists(atPath: store.thumbnailURL(for: video.id).path))
    }

    @Test func exifOffsets() {
        #expect(PhotoStore.zone(fromOffset: "+05:30")?.secondsFromGMT() == 19_800)
        #expect(PhotoStore.zone(fromOffset: "-03:00")?.secondsFromGMT() == -10_800)
        #expect(PhotoStore.zone(fromOffset: "Z")?.secondsFromGMT() == 0)
        #expect(PhotoStore.zone(fromOffset: "junk") == nil)
    }

    @Test func notAnImageIsRejected() {
        #expect(PhotoStore.metadata(of: Data("hello".utf8)) == nil)
        #expect(throws: PhotoStore.StoreError.unreadableImage) {
            try tempStore().add(imageData: Data("hello".utf8))
        }
    }

    @Test func addWritesOriginalAndThumbnailThenDeletes() throws {
        let store = tempStore()
        let data = try jpeg(width: 2000, height: 1000, taken: "2026:03:14 09:41:07", offset: "Z")
        let photo = try store.add(imageData: data, libraryAssetID: "asset-1")
        #expect(photo.libraryAssetID == "asset-1")
        #expect(photo.aspectRatio == 2)
        #expect(store.hasImage(for: photo.id))
        #expect(try Data(contentsOf: store.imageURL(for: photo.id)) == data)

        let thumbnail = try Data(contentsOf: store.thumbnailURL(for: photo.id))
        let thumbInfo = try #require(PhotoStore.metadata(of: thumbnail))
        #expect(max(thumbInfo.pixelWidth ?? 0, thumbInfo.pixelHeight ?? 0) == PhotoStore.thumbnailMaxPixels)

        try store.delete(id: photo.id)
        #expect(!store.hasImage(for: photo.id))
        #expect(!FileManager.default.fileExists(atPath: store.thumbnailURL(for: photo.id).path))
        // Deleting again is fine.
        try store.delete(id: photo.id)
    }

    @Test func profilePhotoCropIsSquareAndCapped() throws {
        let data = try jpeg(width: 3000, height: 2000)
        let original = try #require(DiverProfileStore.preparedOriginal(data))
        let info = try #require(PhotoStore.metadata(of: original, timeZone: .gmt))
        let width = try #require(info.pixelWidth)
        let height = try #require(info.pixelHeight)
        #expect(max(width, height) == DiverProfileStore.originalMaxPixels)
        let crop = AvatarCrop(imageWidth: Double(width), imageHeight: Double(height), viewport: 300)
        let rect = crop.cropRect
        let avatar = try #require(PhotoStore.squareCrop(of: original, x: rect.x, y: rect.y, side: rect.side, maxPixels: DiverProfileStore.avatarMaxPixels))
        let out = try #require(PhotoStore.metadata(of: avatar, timeZone: .gmt))
        #expect(out.pixelWidth == 800)
        #expect(out.pixelHeight == 800)
    }

    @Test @MainActor func profileStoreKeepsTheOriginalForAdjusting() throws {
        let store = DiverProfileStore.temporary()
        let original = try #require(DiverProfileStore.preparedOriginal(try jpeg(width: 600, height: 400)))
        store.setPhoto(original: original, crop: AvatarCrop(imageWidth: 600, imageHeight: 400, viewport: 200, zoom: 2))
        #expect(store.profile.hasPhoto)
        #expect(store.originalPhotoData() == original)
        let avatar = try #require(PhotoStore.metadata(of: try Data(contentsOf: store.photoURL), timeZone: .gmt))
        #expect(avatar.pixelWidth == 200)
        #expect(avatar.pixelHeight == 200)
        store.removePhoto()
        #expect(store.originalPhotoData() == nil)
    }
}
#endif
