import SwiftUI
import PhotosUI
import Photos
import AVKit
import UniformTypeIdentifiers
import PelagicKit

/// Photos and videos on the dive page (Pro). Pro adds from the picker or
/// from library items taken during the dive. Photos are copied; videos link
/// to the clip in the photo library. Without Pro, what was added stays
/// visible (read-only) and nothing new can be added.
struct DivePhotosCard: View {
    let dive: DiveLog
    let access: FeatureAccess
    let store: PhotoStore
    let save: (DiveLog) -> Void

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var importing = 0
    @State private var errorMessage: String?
    @State private var viewing: DivePhoto?
    @State private var finder = LibraryPhotoFinder()

    private var photos: [DivePhoto] { dive.photos.sorted { $0.sortDate < $1.sortDate } }

    var body: some View {
        if photos.isEmpty && !access.canEdit {
            lockedTeaser
        } else {
            Card(title: "Photos & Videos", systemImage: "photo.on.rectangle.angled") {
                if !photos.isEmpty || importing > 0 {
                    PhotoGrid(photos: photos, pending: importing, store: store) { viewing = $0 }
                }
                if access.canEdit {
                    if photos.isEmpty && importing == 0 {
                        Text("Add the shots and clips from this dive. Photos are copied into the app; videos link to the clip in your Photos library.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    LibrarySuggestions(finder: finder, dive: dive) { ids in
                        Task { await addFromLibrary(ids) }
                    }
                    HStack {
                        PhotosPicker(selection: $pickerItems, maxSelectionCount: 30, matching: .any(of: [.images, .videos]), photoLibrary: .shared()) {
                            Label("Add Photos & Videos", systemImage: "plus")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(.tint.opacity(0.12), in: Capsule())
                        }
                        Spacer()
                        if finder.state == .idle, DiveMediaMatching.photoWindow(for: dive) != nil {
                            Button("Find from this dive", systemImage: "sparkle.magnifyingglass") {
                                Task { await finder.search(for: dive) }
                            }
                            .font(.subheadline)
                        }
                    }
                } else {
                    ProBadge(text: String(localized: "Adding photos is part of \(Brand.proName). Your photos stay here either way."))
                }
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }
            .onChange(of: pickerItems) { _, items in
                guard !items.isEmpty else { return }
                pickerItems = []
                Task { await addFromPicker(items) }
            }
            .fullScreenCover(item: $viewing) { photo in
                PhotoViewer(photos: photos, startAt: photo, store: store, canEdit: access.canEdit) { updated in
                    var copy = dive
                    copy.photos = updated
                    save(copy)
                }
            }
        }
    }

    private var lockedTeaser: some View {
        Card(title: "Photos", systemImage: "photo.on.rectangle.angled") {
            HStack(spacing: 14) {
                Image(systemName: "photo.stack")
                    .font(.largeTitle)
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Put your shots on the dive").font(.subheadline.weight(.semibold))
                    Text("Photos are part of \(Brand.proName).").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: Adding

    private func addFromPicker(_ items: [PhotosPickerItem]) async {
        importing += items.count
        var added: [DivePhoto] = []
        var failures = 0
        for item in items {
            defer { importing -= 1 }
            do {
                if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                    guard let id = item.itemIdentifier, let video = try await linkVideo(id) else { failures += 1; continue }
                    added.append(video)
                    continue
                }
                guard let data = try await item.loadTransferable(type: Data.self) else { failures += 1; continue }
                added.append(try await saveFile(data: data, assetID: item.itemIdentifier))
            } catch {
                failures += 1
            }
        }
        commit(added, failures: failures)
    }

    private func addFromLibrary(_ ids: [String]) async {
        importing += ids.count
        var added: [DivePhoto] = []
        var failures = 0
        for id in ids {
            defer { importing -= 1 }
            do {
                if LibraryPhotoFinder.isVideo(id) {
                    guard let video = try await linkVideo(id) else { failures += 1; continue }
                    added.append(video)
                    continue
                }
                guard let data = await LibraryPhotoFinder.imageData(for: id) else { failures += 1; continue }
                added.append(try await saveFile(data: data, assetID: id))
            } catch {
                failures += 1
            }
        }
        finder.reset()
        commit(added, failures: failures)
    }

    /// Links a library video: needs photo library access to read its poster
    /// frame and length, and later to play it.
    private func linkVideo(_ id: String) async throws -> DivePhoto? {
        guard await LibraryPhotoFinder.requestAccess() else {
            errorMessage = String(localized: "Allow photo library access in Settings to link videos.")
            return nil
        }
        guard let info = await LibraryPhotoFinder.videoInfo(for: id) else { return nil }
        let store = self.store
        return try await Task.detached(priority: .userInitiated) {
            try store.addVideoLink(libraryAssetID: id, posterImageData: info.posterData, takenAt: info.takenAt, durationSeconds: info.duration, pixelWidth: info.width, pixelHeight: info.height)
        }.value
    }

    /// File work off the main actor.
    private func saveFile(data: Data, assetID: String?) async throws -> DivePhoto {
        let store = self.store
        let zone = dive.timeZone
        return try await Task.detached(priority: .userInitiated) {
            try store.add(imageData: data, libraryAssetID: assetID, timeZone: zone)
        }.value
    }

    private func commit(_ added: [DivePhoto], failures: Int) {
        if failures > 0 { errorMessage = errorMessage ?? String(localized: "\(failures) items couldn't be added.") } else { errorMessage = nil }
        guard !added.isEmpty else { return }
        var copy = dive
        let known = Set(copy.photos.compactMap(\.libraryAssetID))
        copy.photos += added.filter { $0.libraryAssetID.map { !known.contains($0) } ?? true }
        save(copy)
    }
}

// MARK: - Grid

private struct PhotoGrid: View {
    let photos: [DivePhoto]
    let pending: Int
    let store: PhotoStore
    let open: (DivePhoto) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
            ForEach(photos) { photo in
                Button { open(photo) } label: {
                    Thumbnail(url: store.thumbnailURL(for: photo.id))
                        .overlay(alignment: .bottomLeading) {
                            if photo.kind == .video {
                                HStack(spacing: 3) {
                                    Image(systemName: "play.fill")
                                    if let seconds = photo.durationSeconds { Text(Formatting.elapsed(seconds)) }
                                }
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.white)
                                .shadow(radius: 2)
                                .padding(6)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(photo.caption.isEmpty ? Text("Photo") : Text(photo.caption))
            }
            ForEach(0..<pending, id: \.self) { _ in
                Color(.tertiarySystemFill)
                    .aspectRatio(1, contentMode: .fit)
                    .overlay { ProgressView() }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// A square, cropped thumbnail loaded off the main thread.
private struct Thumbnail: View {
    let url: URL
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Color(.tertiarySystemFill)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if failed {
                    Image(systemName: "icloud.slash").foregroundStyle(.secondary)
                }
            }
            .clipped()
            .task(id: url) {
                let url = self.url
                let loaded = await Task.detached { UIImage(contentsOfFile: url.path) }.value
                image = loaded
                failed = loaded == nil
            }
    }
}

// MARK: - Viewer

/// Full-screen swipeable photos with caption, share and delete.
private struct PhotoViewer: View {
    let photos: [DivePhoto]
    let startAt: DivePhoto
    let store: PhotoStore
    let canEdit: Bool
    let update: ([DivePhoto]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dateTimePreferences) private var dateTime
    @State private var current: UUID?
    @State private var working: [DivePhoto] = []
    @State private var confirmingDelete = false
    @State private var editingCaption = false
    @State private var captionDraft = ""

    private var currentPhoto: DivePhoto? { working.first { $0.id == current } }

    var body: some View {
        NavigationStack {
            TabView(selection: $current) {
                ForEach(working) { photo in
                    Group {
                        if photo.kind == .video, let assetID = photo.libraryAssetID {
                            LibraryVideo(assetID: assetID, isCurrent: current == photo.id)
                        } else {
                            FullImage(url: store.hasImage(for: photo.id) ? store.imageURL(for: photo.id) : store.thumbnailURL(for: photo.id))
                        }
                    }
                    .tag(Optional(photo.id))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: working.count > 1 ? .automatic : .never))
            .background(.black)
            .ignoresSafeArea(edges: .bottom)
            .safeAreaInset(edge: .bottom) { captionBar }
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarBackground(Color.black.opacity(0.6), for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle(currentPhoto?.takenAt.map { dateTime.time($0, timeZone: .current) } ?? "")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    if let photo = currentPhoto, photo.kind == .photo, store.hasImage(for: photo.id) {
                        ShareLink(item: store.imageURL(for: photo.id)) { Label("Share", systemImage: "square.and.arrow.up") }
                    }
                    if canEdit {
                        Menu("More", systemImage: "ellipsis.circle") {
                            Button("Edit Caption", systemImage: "text.bubble") {
                                captionDraft = currentPhoto?.caption ?? ""
                                editingCaption = true
                            }
                            Button("Remove from Dive", systemImage: "trash", role: .destructive) { confirmingDelete = true }
                        }
                    }
                }
            }
            .confirmationDialog(currentPhoto?.kind == .video ? "Remove this video from the dive?" : "Remove this photo from the dive?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { removeCurrent() }
            } message: {
                Text("The copy in your photo library is not touched.")
            }
            .alert("Caption", isPresented: $editingCaption) {
                TextField("What's in the shot?", text: $captionDraft)
                Button("Save") { setCaption(captionDraft) }
                Button("Cancel", role: .cancel) {}
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            working = photos
            current = startAt.id
        }
    }

    @ViewBuilder
    private var captionBar: some View {
        if let caption = currentPhoto?.caption, !caption.isEmpty {
            Text(caption)
                .font(.subheadline)
                .foregroundStyle(.white)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.black.opacity(0.6))
        }
    }

    private func setCaption(_ text: String) {
        guard let index = working.firstIndex(where: { $0.id == current }) else { return }
        working[index].caption = text.trimmingCharacters(in: .whitespacesAndNewlines)
        update(working)
    }

    private func removeCurrent() {
        guard let index = working.firstIndex(where: { $0.id == current }) else { return }
        let removed = working.remove(at: index)
        try? store.delete(id: removed.id)
        update(working)
        if working.isEmpty {
            dismiss()
        } else {
            current = working[min(index, working.count - 1)].id
        }
    }
}

/// Pinch-to-zoom image, loaded off the main thread.
private struct FullImage: View {
    let url: URL
    @State private var image: UIImage?
    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(zoom * pinch)
                    .gesture(
                        MagnifyGesture()
                            .updating($pinch) { value, state, _ in state = value.magnification }
                            .onEnded { value in zoom = min(4, max(1, zoom * value.magnification)) }
                    )
                    .onTapGesture(count: 2) { withAnimation(.snappy) { zoom = zoom > 1 ? 1 : 2.5 } }
            } else {
                ProgressView().tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: url) {
            let url = self.url
            image = await Task.detached { UIImage(contentsOfFile: url.path) }.value
        }
    }
}

// MARK: - Library suggestions

/// Finds library photos taken during a dive. Asks for photo library access
/// only when the diver taps "Find from this dive".
@MainActor
@Observable
final class LibraryPhotoFinder {
    enum State: Equatable {
        case idle
        case searching
        case found([String])
        case nothingFound
        case denied
    }

    private(set) var state = State.idle

    func reset() { state = .idle }

    func search(for dive: DiveLog) async {
        guard let window = DiveMediaMatching.photoWindow(for: dive) else { return }
        state = .searching
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else {
            state = .denied
            return
        }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "(mediaType == %d OR mediaType == %d) AND creationDate >= %@ AND creationDate <= %@", PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue, window.start as NSDate, window.end as NSDate)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let result = PHAsset.fetchAssets(with: options)
        let known = Set(dive.photos.compactMap(\.libraryAssetID))
        var ids: [String] = []
        result.enumerateObjects { asset, _, _ in
            if !known.contains(asset.localIdentifier) { ids.append(asset.localIdentifier) }
        }
        state = ids.isEmpty ? .nothingFound : .found(ids)
    }

    /// Asks for library access if not decided yet. True when allowed.
    static func requestAccess() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return status == .authorized || status == .limited
    }

    nonisolated static func isVideo(_ localIdentifier: String) -> Bool {
        PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil).firstObject?.mediaType == .video
    }

    struct VideoInfo: Sendable {
        let posterData: Data?
        let takenAt: Date?
        let duration: Double
        let width: Int
        let height: Int
    }

    /// Length, size, date and a poster frame for a library video.
    nonisolated static func videoInfo(for localIdentifier: String) async -> VideoInfo? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil).firstObject, asset.mediaType == .video else { return nil }
        let poster = await thumbnail(for: localIdentifier, side: 400)
        return VideoInfo(posterData: poster?.jpegData(compressionQuality: 0.85), takenAt: asset.creationDate, duration: asset.duration, width: asset.pixelWidth, height: asset.pixelHeight)
    }

    /// The original image bytes, downloading from iCloud if needed.
    nonisolated static func imageData(for localIdentifier: String) async -> Data? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil).firstObject else { return nil }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.version = .current
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { @Sendable data, _, _, _ in
                continuation.resume(returning: data)
            }
        }
    }

    /// A small preview image for a suggestion.
    nonisolated static func thumbnail(for localIdentifier: String, side: CGFloat) async -> UIImage? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil).firstObject else { return nil }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        let size = CGSize(width: side * 3, height: side * 3)
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(for: asset, targetSize: size, contentMode: .aspectFill, options: options) { @Sendable image, _ in
                continuation.resume(returning: image)
            }
        }
    }
}

/// A linked library video, played in place. Says so plainly when the clip
/// is not in this phone's library (deleted, or another device).
private struct LibraryVideo: View {
    let assetID: String
    let isCurrent: Bool
    @State private var player: AVPlayer?
    @State private var missing = false

    var body: some View {
        ZStack {
            if let player {
                VideoPlayer(player: player)
            } else if missing {
                ContentUnavailableView("Video not on this phone", systemImage: "video.slash", description: Text("It links to a clip in your Photos library that this phone can't find."))
                    .foregroundStyle(.white)
            } else {
                ProgressView().tint(.white)
            }
        }
        .task(id: assetID) {
            guard await LibraryPhotoFinder.requestAccess(), let item = await Self.playerItem(for: assetID) else {
                missing = true
                return
            }
            player = AVPlayer(playerItem: item)
        }
        .onChange(of: isCurrent) { _, current in
            if !current { player?.pause() }
        }
        .onDisappear { player?.pause() }
    }

    /// Carries a player item out of PhotoKit's callback queue.
    private struct ItemBox: @unchecked Sendable { let item: AVPlayerItem? }

    private static func playerItem(for id: String) async -> AVPlayerItem? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        let box: ItemBox = await withCheckedContinuation { continuation in
            PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { @Sendable item, _ in
                continuation.resume(returning: ItemBox(item: item))
            }
        }
        return box.item
    }
}

/// "Found 6 photos from this dive" with previews and Add All.
private struct LibrarySuggestions: View {
    let finder: LibraryPhotoFinder
    let dive: DiveLog
    let add: ([String]) -> Void

    var body: some View {
        switch finder.state {
        case .idle:
            EmptyView()
        case .searching:
            HStack(spacing: 8) {
                ProgressView()
                Text("Looking for photos from this dive…").font(.subheadline).foregroundStyle(.secondary)
            }
        case .nothingFound:
            Label("No other photos or videos from this dive's time in your library.", systemImage: "photo.badge.checkmark")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        case .denied:
            VStack(alignment: .leading, spacing: 6) {
                Label("Photo library access is off.", systemImage: "lock")
                    .font(.subheadline)
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Link("Open Settings", destination: url).font(.subheadline.weight(.medium))
                }
            }
            .foregroundStyle(.secondary)
        case .found(let ids):
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("\(ids.count) photos and videos from this dive").font(.subheadline.weight(.semibold))
                    Spacer()
                    Button("Add All") { add(ids) }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(ids.prefix(20), id: \.self) { id in
                            LibraryThumbnail(id: id)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .padding(12)
            .background(.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

private struct LibraryThumbnail: View {
    let id: String
    @State private var image: UIImage?
    private let side: CGFloat = 64

    var body: some View {
        Color(.tertiarySystemFill)
            .frame(width: side, height: side)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
            }
            .clipped()
            .task(id: id) { image = await LibraryPhotoFinder.thumbnail(for: id, side: side) }
    }
}

// MARK: - Previews

#Preview("Pro, empty") {
    ScrollView {
        DivePhotosCard(dive: SampleDives.morningReef, access: .full, store: .temporary(), save: { _ in }).padding()
    }
    .background(Color(.systemGroupedBackground))
}

#Preview("Free, no photos, dark") {
    ScrollView {
        DivePhotosCard(dive: SampleDives.morningReef, access: .readOnly, store: .temporary(), save: { _ in }).padding()
    }
    .background(Color(.systemGroupedBackground))
    .preferredColorScheme(.dark)
}

#Preview("Lapsed Pro, photos missing on device") {
    var dive = SampleDives.morningReef
    dive.photos = [DivePhoto(caption: "Placeholder"), DivePhoto(), DivePhoto()]
    return ScrollView {
        DivePhotosCard(dive: dive, access: .readOnly, store: .temporary(), save: { _ in }).padding()
    }
    .background(Color(.systemGroupedBackground))
}
