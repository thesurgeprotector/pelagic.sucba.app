import PelagicKit
import PhotosUI
import SwiftUI

/// Photos and videos to send with a site, and the diver's confirmation that
/// they own them and that the app may show them (Serge, 2026-12-31). Free,
/// like submitting a site.
struct SiteMediaSection: View {
    @Binding var site: DiverSite
    /// Files saved while editing, so the editor can clean up after a cancel.
    @Binding var added: [SiteMedia]
    /// Items still being copied; the editor waits for them before saving.
    @Binding var importing: Int
    @Environment(AppEnvironment.self) private var env
    @State private var picked: [PhotosPickerItem] = []
    @State private var viewing: SiteMedia?
    @State private var problem: String?

    private var room: Int { max(0, SiteMedia.maxCount - site.media.count - importing) }

    var body: some View {
        Section {
            if !site.media.isEmpty || importing > 0 { grid }
            PhotosPicker(selection: $picked, maxSelectionCount: max(1, room), matching: .any(of: [.images, .videos])) {
                Label("Add Photos or Videos", systemImage: "photo.badge.plus")
            }
            .disabled(room == 0)
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
            }
            if !site.media.isEmpty {
                Button { site.setMediaPermission(!permitted) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: permitted ? "checkmark.square.fill" : "square")
                            .foregroundStyle(permitted ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                            .font(.title3)
                        Text("I own these photos and videos, and \(Brand.appName) may show them publicly.")
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(permitted ? .isSelected : [])
            }
        } header: {
            Text("Photos and videos")
        } footer: {
            Text("Optional, up to \(SiteMedia.maxCount). Videos are cut to the first \(Int(SiteMedia.maxVideoSeconds)) seconds. The place and time stored in each file are removed.")
        }
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            picked = []
            Task { await add(items) }
        }
        .fullScreenCover(item: $viewing) { SiteMediaViewer(media: site.media, siteID: site.id, startAt: $0.id) }
    }

    private var permitted: Bool { site.submission?.mediaPermissionAt != nil }

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(site.media) { item in
                Button { viewing = item } label: {
                    Color.clear.aspectRatio(1, contentMode: .fit)
                        .overlay { SiteMediaThumbnail(item: item, siteID: site.id) }
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .overlay(alignment: .topTrailing) {
                    Button { site.media.removeAll { $0.id == item.id } } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .black.opacity(0.6))
                            .padding(4)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text("Remove"))
                }
            }
            ForEach(0..<importing, id: \.self) { _ in
                Color(.tertiarySystemFill)
                    .aspectRatio(1, contentMode: .fit)
                    .overlay { ProgressView() }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(.vertical, 4)
    }

    private func add(_ items: [PhotosPickerItem]) async {
        importing += items.count
        problem = nil
        let store = env.siteMedia.store
        for item in items {
            do {
                let media: SiteMedia
                if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                    guard let clip = try await item.loadTransferable(type: PickedVideo.self) else { throw SiteMediaStore.StoreError.unreadableVideo }
                    defer { try? FileManager.default.removeItem(at: clip.url) }
                    media = try await store.addVideo(from: clip.url)
                } else {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw SiteMediaStore.StoreError.unreadableImage }
                    media = try await Task.detached(priority: .userInitiated) { try store.addPhoto(data) }.value
                }
                added.append(media)
                site.media.append(media)
            } catch {
                problem = error.localizedDescription
            }
            importing -= 1
        }
    }
}

/// A video copied out of the photo picker into a temporary file.
private struct PickedVideo: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let copy = FileManager.default.temporaryDirectory
                .appending(path: "\(UUID().uuidString).\(received.file.pathExtension)", directoryHint: .notDirectory)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedVideo(url: copy)
        }
    }
}

#Preview("With photos") {
    @Previewable @State var site = DiverSite.samples[1]
    Form { SiteMediaSection(site: $site, added: .constant([]), importing: .constant(1)) }
        .environment(AppEnvironment.preview())
}

#Preview("Empty, dark") {
    @Previewable @State var site = DiverSite.samples[2]
    Form { SiteMediaSection(site: $site, added: .constant([]), importing: .constant(0)) }
        .environment(AppEnvironment.preview())
        .preferredColorScheme(.dark)
}
