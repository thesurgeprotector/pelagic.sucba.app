import AVKit
import PelagicKit
import SwiftUI

/// One photo or video of a dive site, cropped to fill its frame. Loaded from
/// this device, else downloaded.
struct SiteMediaThumbnail: View {
    let item: SiteMedia
    let siteID: UUID
    @Environment(AppEnvironment.self) private var env
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Color(.tertiarySystemFill)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if failed {
                    Image(systemName: "icloud.slash").foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }
            .clipped()
            .overlay(alignment: .bottomLeading) {
                if item.kind == .video {
                    HStack(spacing: 3) {
                        Image(systemName: "play.fill")
                        if let seconds = item.durationSeconds { Text(Formatting.elapsed(seconds)) }
                    }
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .shadow(radius: 2)
                    .padding(6)
                }
            }
            .task(id: item.id) {
                let data = try? await env.siteMedia.thumbnail(item, site: siteID)
                image = data.flatMap(UIImage.init(data:))
                failed = image == nil
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.kind == .video ? Text("Video") : Text("Photo"))
    }
}

/// The photos and videos a diver sent with a site, on its public page.
struct SiteMediaStrip: View {
    let media: [SiteMedia]
    let siteID: UUID
    @State private var viewing: SiteMedia?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Photos and Videos", systemImage: "photo.on.rectangle").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(media) { item in
                        Button { viewing = item } label: {
                            SiteMediaThumbnail(item: item, siteID: siteID)
                                .frame(width: SitePhotoCarousel.width, height: SitePhotoCarousel.height)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .frame(height: SitePhotoCarousel.height)
        }
        .fullScreenCover(item: $viewing) { SiteMediaViewer(media: media, siteID: siteID, startAt: $0.id) }
    }
}

/// Full-screen, swipeable photos and videos of a site.
struct SiteMediaViewer: View {
    let media: [SiteMedia]
    let siteID: UUID
    let startAt: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var current: UUID?

    var body: some View {
        NavigationStack {
            TabView(selection: $current) {
                ForEach(media) { item in
                    SiteMediaPage(item: item, siteID: siteID, isCurrent: current == item.id).tag(Optional(item.id))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: media.count > 1 ? .automatic : .never))
            .background(.black)
            .toolbarBackground(.black, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { if current == nil { current = startAt } }
    }
}

private struct SiteMediaPage: View {
    let item: SiteMedia
    let siteID: UUID
    let isCurrent: Bool
    @Environment(AppEnvironment.self) private var env
    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else if let player {
                VideoPlayer(player: player)
            } else if failed {
                ContentUnavailableView {
                    Label("Can't Show This", systemImage: "icloud.slash")
                } description: {
                    Text("Check your connection and try again.")
                } actions: {
                    Button("Try Again") { Task { await load() } }
                }
            } else {
                ProgressView().tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: item.id) { await load() }
        .onChange(of: isCurrent) { _, current in
            if !current { player?.pause() }
        }
        .onDisappear { player?.pause() }
    }

    private func load() async {
        failed = false
        do {
            if item.kind == .video {
                player = AVPlayer(url: try await env.siteMedia.videoURL(item, site: siteID))
            } else {
                image = UIImage(data: try await env.siteMedia.photo(item, site: siteID))
                failed = image == nil
            }
        } catch {
            failed = !Task.isCancelled
        }
    }
}

/// Stand-in photos for previews: a plain gradient with a number, or nothing.
struct PreviewSiteMedia: SiteMediaRemote {
    var works = true

    func data(path: String) async throws -> Data {
        guard works else { throw URLError(.notConnectedToInternet) }
        return await MainActor.run {
            let size = CGSize(width: 640, height: 480)
            return UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.8) { context in
                UIColor(hue: 0.5 + Double(path.utf8.reduce(0) { $0 + Int($1) } % 15) / 100, saturation: 0.7, brightness: 0.6, alpha: 1).setFill()
                context.fill(CGRect(origin: .zero, size: size))
                ("Placeholder" as NSString).draw(at: CGPoint(x: 200, y: 215), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 44), .foregroundColor: UIColor.white])
            }
        }
    }

    func streamingURL(path: String) async throws -> URL { throw URLError(.notConnectedToInternet) }
}

#Preview("Strip") {
    SiteMediaStrip(media: DiverSite.samples[1].media, siteID: DiverSite.samples[1].id).padding()
        .environment(AppEnvironment.preview())
}

#Preview("Strip, offline, dark") {
    SiteMediaStrip(media: DiverSite.samples[1].media, siteID: DiverSite.samples[1].id).padding()
        .environment(AppEnvironment.preview(siteMedia: PreviewSiteMedia(works: false)))
        .preferredColorScheme(.dark)
}

#Preview("Viewer") {
    SiteMediaViewer(media: DiverSite.samples[1].media, siteID: DiverSite.samples[1].id, startAt: DiverSite.samples[1].media[0].id)
        .environment(AppEnvironment.preview())
}
