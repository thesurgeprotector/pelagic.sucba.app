#if canImport(ImageIO) && canImport(AVFoundation)
import AVFoundation
import CoreGraphics
import Foundation

/// Keeps the files of dive site photos and videos on the device: what the
/// diver added (Application Support), or what was downloaded to show
/// (Caches). Photos are saved again as JPEG and videos as MP4, both without
/// metadata, so a public page never gives away where or when a file was made.
public struct SiteMediaStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public static func live() throws -> SiteMediaStore {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return SiteMediaStore(directory: base.appending(path: "SiteMedia", directoryHint: .isDirectory))
    }

    public enum StoreError: LocalizedError, Equatable {
        case unreadableImage, unreadableVideo, tooLarge

        public var errorDescription: String? {
            switch self {
            case .unreadableImage: String(localized: "This photo can't be read.")
            case .unreadableVideo: String(localized: "This video can't be read.")
            case .tooLarge: String(localized: "This video is too large to send.")
            }
        }
    }

    public func fileURL(for item: SiteMedia) -> URL { directory.appending(path: item.fileName, directoryHint: .notDirectory) }
    public func thumbnailURL(for item: SiteMedia) -> URL { directory.appending(path: item.thumbnailName, directoryHint: .notDirectory) }
    public func hasFile(for item: SiteMedia) -> Bool { FileManager.default.fileExists(atPath: fileURL(for: item).path) }

    /// Saves a photo, no larger than `SiteMedia.maxPixels`.
    public func addPhoto(_ data: Data, now: Date = .now) throws -> SiteMedia {
        guard let jpeg = PhotoStore.thumbnail(of: data, maxPixels: SiteMedia.maxPixels),
              let thumbnail = PhotoStore.thumbnail(of: data, maxPixels: PhotoStore.thumbnailMaxPixels) else { throw StoreError.unreadableImage }
        let size = PhotoStore.metadata(of: jpeg)
        let item = SiteMedia(kind: .photo, pixelWidth: size?.pixelWidth, pixelHeight: size?.pixelHeight, addedAt: now)
        try store(file: jpeg, thumbnail: thumbnail, for: item)
        return item
    }

    /// Saves a video as 720p MP4: the first `SiteMedia.maxVideoSeconds`.
    public func addVideo(from source: URL, now: Date = .now) async throws -> SiteMedia {
        let asset = AVURLAsset(url: source)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let length = try? await asset.load(.duration).seconds, length > 0,
              let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1280x720) else { throw StoreError.unreadableVideo }
        let kept = min(length, SiteMedia.maxVideoSeconds)
        export.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: kept, preferredTimescale: 600))
        // The filter drops location and other personal details.
        export.metadataItemFilter = .forSharing()
        export.shouldOptimizeForNetworkUse = true
        export.fileLengthLimit = Int64(SiteMedia.maxBytes - 2 * 1024 * 1024)

        let images = AVAssetImageGenerator(asset: asset)
        images.appliesPreferredTrackTransform = true
        images.maximumSize = CGSize(width: PhotoStore.thumbnailMaxPixels, height: PhotoStore.thumbnailMaxPixels)
        guard let still = try? await images.image(at: CMTime(seconds: min(1, kept / 2), preferredTimescale: 600)).image,
              let thumbnail = PhotoStore.jpeg(still, quality: 0.8) else { throw StoreError.unreadableVideo }

        let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
        let shown = CGRect(origin: .zero, size: natural).applying(transform).size
        var item = SiteMedia(kind: .video, pixelWidth: Int(abs(shown.width)), pixelHeight: Int(abs(shown.height)), durationSeconds: kept, addedAt: now)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = fileURL(for: item)
        do {
            try await export.export(to: file, as: .mp4)
            let size = (try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
            guard size <= SiteMedia.maxBytes else { throw StoreError.tooLarge }
            // The size limit may have cut it shorter.
            if let saved = try? await AVURLAsset(url: file).load(.duration).seconds { item.durationSeconds = saved }
            try thumbnail.write(to: thumbnailURL(for: item), options: .atomic)
        } catch {
            delete(item)
            throw error
        }
        return item
    }

    /// Saves files as they are. Either may be nil.
    public func store(file: Data? = nil, thumbnail: Data? = nil, for item: SiteMedia) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let file { try file.write(to: fileURL(for: item), options: .atomic) }
        if let thumbnail { try thumbnail.write(to: thumbnailURL(for: item), options: .atomic) }
    }

    /// Missing files are not an error.
    public func delete(_ item: SiteMedia) {
        try? FileManager.default.removeItem(at: fileURL(for: item))
        try? FileManager.default.removeItem(at: thumbnailURL(for: item))
    }
}

/// Site media on the server.
public protocol SiteMediaRemote: Sendable {
    func data(path: String) async throws -> Data
    /// A link that plays for a while without signing in.
    func streamingURL(path: String) async throws -> URL
}

/// Finds a photo or video to show: on this device, else downloaded and kept
/// in Caches. Videos stream.
public struct SiteMediaLoader: Sendable {
    public let store: SiteMediaStore
    let cache: SiteMediaStore
    let remote: (any SiteMediaRemote)?

    /// - Parameter remote: nil when there is no backend.
    public init(store: SiteMediaStore, cache: SiteMediaStore, remote: (any SiteMediaRemote)?) {
        self.store = store
        self.cache = cache
        self.remote = remote
    }

    public func thumbnail(_ item: SiteMedia, site: UUID) async throws -> Data {
        for place in [store, cache] {
            if let data = try? Data(contentsOf: place.thumbnailURL(for: item)) { return data }
        }
        let data = try await download(item.thumbnailPath(site: site))
        try? cache.store(thumbnail: data, for: item)
        return data
    }

    public func photo(_ item: SiteMedia, site: UUID) async throws -> Data {
        for place in [store, cache] {
            if let data = try? Data(contentsOf: place.fileURL(for: item)) { return data }
        }
        let data = try await download(item.path(site: site))
        try? cache.store(file: data, for: item)
        return data
    }

    public func videoURL(_ item: SiteMedia, site: UUID) async throws -> URL {
        if store.hasFile(for: item) { return store.fileURL(for: item) }
        guard let remote else { throw URLError(.notConnectedToInternet) }
        return try await remote.streamingURL(path: item.path(site: site))
    }

    private func download(_ path: String) async throws -> Data {
        guard let remote else { throw URLError(.notConnectedToInternet) }
        return try await remote.data(path: path)
    }
}
#endif
