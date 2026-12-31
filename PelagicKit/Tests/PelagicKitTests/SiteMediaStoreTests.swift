import AVFoundation
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PelagicKit

/// Files of dive site photos and videos.
struct SiteMediaStoreTests {
    let store = SiteMediaStore(directory: FileManager.default.temporaryDirectory.appending(path: "SiteMedia-\(UUID().uuidString)"))

    /// A grey JPEG that says where it was taken.
    static func photo(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil))
        let gps: [CFString: Any] = [kCGImagePropertyGPSLatitude: 9.5, kCGImagePropertyGPSLatitudeRef: "N", kCGImagePropertyGPSLongitude: 123.25, kCGImagePropertyGPSLongitudeRef: "E"]
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), [kCGImagePropertyGPSDictionary: gps] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    static func hasGPS(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return false }
        return properties[kCGImagePropertyGPSDictionary] != nil
    }

    /// A short clip, a new shade each frame.
    static func video(seconds: Double) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 240])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        let place = AVMutableMetadataItem()
        place.identifier = .quickTimeMetadataLocationISO6709
        place.dataType = kCMMetadataDataType_QuickTimeMetadataLocation_ISO6709 as String
        place.value = "+09.5000+123.2500/" as NSString
        writer.metadata = [place]
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for frame in 0...Int(seconds * 2) {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 320, 240, kCVPixelFormatType_32BGRA, nil, &buffer)
            let pixels = try #require(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            memset(CVPixelBufferGetBaseAddress(pixels), Int32(frame % 200), CVPixelBufferGetDataSize(pixels))
            CVPixelBufferUnlockBaseAddress(pixels, [])
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            #expect(adaptor.append(pixels, withPresentationTime: CMTime(value: Int64(frame), timescale: 2)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        #expect(writer.status == .completed)
        return url
    }

    @Test func photosAreShrunkAndLoseTheirLocation() throws {
        let original = try Self.photo(width: 3000, height: 1500)
        #expect(Self.hasGPS(original))
        let item = try store.addPhoto(original)
        let saved = try Data(contentsOf: store.fileURL(for: item))
        #expect(item.kind == .photo && item.pixelWidth == 2560 && item.pixelHeight == 1280)
        #expect(!Self.hasGPS(saved))
        #expect(PhotoStore.metadata(of: try Data(contentsOf: store.thumbnailURL(for: item)))?.pixelWidth == 640)
        store.delete(item)
        #expect(!store.hasFile(for: item))
        #expect(throws: SiteMediaStore.StoreError.unreadableImage) { try store.addPhoto(Data("text".utf8)) }
    }

    @Test func videosAreCutAndLoseTheirLocation() async throws {
        let clip = try await Self.video(seconds: 65)
        defer { try? FileManager.default.removeItem(at: clip) }
        #expect(try await !AVURLAsset(url: clip).load(.metadata).isEmpty)
        let item = try await store.addVideo(from: clip)
        #expect(item.kind == .video && abs((item.durationSeconds ?? 0) - 60) < 1)
        #expect(FileManager.default.fileExists(atPath: store.thumbnailURL(for: item).path))
        let saved = try await AVURLAsset(url: store.fileURL(for: item)).load(.metadata)
        #expect(!saved.contains { ($0.identifier?.rawValue ?? "").localizedCaseInsensitiveContains("location") })
        await #expect(throws: SiteMediaStore.StoreError.unreadableVideo) { try await store.addVideo(from: URL(filePath: "/nowhere.mov")) }
    }

    struct StubRemote: SiteMediaRemote {
        var files: [String: Data] = [:]
        func data(path: String) async throws -> Data {
            guard let data = files[path] else { throw URLError(.notConnectedToInternet) }
            return data
        }
        func streamingURL(path: String) async throws -> URL { URL(string: "https://example.com/\(path)")! }
    }

    @Test func downloadsAreKept() async throws {
        let cache = SiteMediaStore(directory: store.directory.appending(path: "cache"))
        let site = UUID(), item = SiteMedia(), video = SiteMedia(kind: .video)
        let online = SiteMediaLoader(store: store, cache: cache, remote: StubRemote(files: [item.path(site: site): Data("photo".utf8), item.thumbnailPath(site: site): Data("thumb".utf8)]))
        #expect(try await online.photo(item, site: site) == Data("photo".utf8))
        #expect(try await online.thumbnail(item, site: site) == Data("thumb".utf8))
        #expect(try await online.videoURL(video, site: site).scheme == "https")
        let offline = SiteMediaLoader(store: store, cache: cache, remote: nil)
        #expect(try await offline.photo(item, site: site) == Data("photo".utf8))
        await #expect(throws: URLError.self) { try await offline.videoURL(video, site: site) }
        try store.store(file: Data("mine".utf8), for: video)
        #expect(try await offline.videoURL(video, site: site).isFileURL)
    }
}
