import SwiftUI
import PelagicKit

extension EnvironmentValues {
    /// Where site pages get their photos. Previews swap in a stand-in.
    @Entry var sitePhotoFetcher: any SitePhotoFetching = CommonsPhotoFetcher(appName: Brand.appName)
}

/// The small photo slider under a site page's map: free-licence photos of
/// the dive itself from Wikimedia Commons, fetched while the page is open and
/// never stored. Each photo shows its author and licence and opens its
/// Commons page. Shown only for sites with a checked photo search.
struct SitePhotoCarousel: View {
    let site: RegistrySite
    let source: SitePhotoSource
    @Environment(\.sitePhotoFetcher) private var fetcher
    @State private var state: LoadState = .loading

    enum LoadState: Equatable {
        case loading
        case loaded([SitePhoto])
        case failed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Photos", systemImage: "photo.on.rectangle").font(.headline)
                Spacer()
                Link(destination: CommonsPhotos.browseURL(for: source)) {
                    Text("Wikimedia Commons").font(.caption)
                }
            }
            content
            if case .loaded(let photos) = state, !photos.isEmpty {
                Text(caption)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: site.id) { await load() }
    }

    private var caption: String {
        String(localized: "Free-licence photos of this site from Wikimedia Commons. Not stored in the app.")
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(.quaternary)
                            .frame(width: Self.width, height: Self.height)
                            .overlay(ProgressView())
                    }
                }
            }
            .scrollDisabled(true)
            .accessibilityLabel("Loading photos")
        case .loaded(let photos) where photos.isEmpty:
            message(String(localized: "No photos of this site on Wikimedia Commons yet."), systemImage: "photo", retry: false)
        case .loaded(let photos):
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(photos) { photo in
                        PhotoCard(photo: photo)
                    }
                    moreCard
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .frame(height: Self.height + 34)
        case .failed:
            message(String(localized: "Photos need a connection. Your site details work offline."), systemImage: "wifi.slash", retry: true)
        }
    }

    static let width: CGFloat = 200
    static let height: CGFloat = 130

    private var moreCard: some View {
        Link(destination: CommonsPhotos.browseURL(for: source)) {
            VStack(spacing: 6) {
                Image(systemName: "arrow.up.right.square").font(.title2)
                Text("More on Wikimedia Commons").font(.caption).multilineTextAlignment(.center)
            }
            .frame(width: 130, height: Self.height)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func message(_ text: String, systemImage: String, retry: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: systemImage).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text(text).font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 16) {
                    if retry {
                        Button("Try Again") { Task { await load() } }.font(.subheadline)
                    }
                    Link("Search Wikimedia Commons", destination: CommonsPhotos.browseURL(for: source)).font(.subheadline)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func load() async {
        state = .loading
        do {
            state = .loaded(try await fetcher.photos(for: source))
        } catch is CancellationError {
            // The page closed; nothing to show.
        } catch {
            state = .failed
        }
    }
}

/// One photo: the picture, then its credit. Tapping opens its Commons page.
private struct PhotoCard: View {
    let photo: SitePhoto

    var body: some View {
        Link(destination: photo.pageURL) {
            VStack(alignment: .leading, spacing: 4) {
                AsyncImage(url: photo.thumbnailURL) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .failure:
                        Image(systemName: "photo").font(.title2).foregroundStyle(.secondary)
                    default:
                        ProgressView()
                    }
                }
                .frame(width: SitePhotoCarousel.width, height: SitePhotoCarousel.height)
                .background(.quaternary)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(photo.credit.isEmpty ? String(localized: "See Commons for credit") : photo.credit)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(width: SitePhotoCarousel.width, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Photo by \(photo.author.isEmpty ? String(localized: "unknown author") : photo.author). Opens on Wikimedia Commons."))
    }
}

// MARK: - Previews

/// Stand-in fetcher: fixed photos, nothing, a failure, or never finishing.
struct PreviewPhotoFetcher: SitePhotoFetching {
    enum Mode: Sendable { case photos, empty, failure, loading }
    var mode: Mode

    func photos(for source: SitePhotoSource) async throws -> [SitePhoto] {
        switch mode {
        case .photos:
            return (1...4).map { n in
                SitePhoto(title: "File:Sample photo \(n) (placeholder).jpg",
                          thumbnailURL: URL(string: "https://example.com/sample-\(n).jpg")!,
                          pageURL: URL(string: "https://commons.wikimedia.org/wiki/Main_Page")!,
                          author: "Sample Diver (placeholder)", license: "CC BY-SA 4.0")
            }
        case .empty: return []
        case .failure: throw URLError(.notConnectedToInternet)
        case .loading:
            try await Task.sleep(for: .seconds(3600))
            return []
        }
    }
}

private let previewSite = DiveSiteRegistry.bundled.sites.first { $0.name == "SS Thistlegorm" }
    ?? RegistrySite(id: UUID(), name: "Sample Reef (placeholder)", countryCode: "EG", latitude: 27.8, longitude: 33.9)

#Preview("Photos") {
    SitePhotoCarousel(site: previewSite, source: .search("Thistlegorm")).padding().environment(\.sitePhotoFetcher, PreviewPhotoFetcher(mode: .photos))
}

#Preview("Photos, dark") {
    SitePhotoCarousel(site: previewSite, source: .search("Thistlegorm")).padding().environment(\.sitePhotoFetcher, PreviewPhotoFetcher(mode: .photos))
        .preferredColorScheme(.dark)
}

#Preview("Loading") {
    SitePhotoCarousel(site: previewSite, source: .search("Thistlegorm")).padding().environment(\.sitePhotoFetcher, PreviewPhotoFetcher(mode: .loading))
}

#Preview("Empty") {
    SitePhotoCarousel(site: previewSite, source: .search("Thistlegorm")).padding().environment(\.sitePhotoFetcher, PreviewPhotoFetcher(mode: .empty))
}

#Preview("Offline, dark") {
    SitePhotoCarousel(site: previewSite, source: .search("Thistlegorm")).padding().environment(\.sitePhotoFetcher, PreviewPhotoFetcher(mode: .failure))
        .preferredColorScheme(.dark)
}
