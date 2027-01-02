import PelagicKit
import SwiftUI

/// The photos and videos of a submission. Tap one to open it; untick one to
/// leave it off the public page.
struct SiteMediaReviewCard: View {
    let media: [SiteMedia]
    let siteID: UUID
    @Binding var excluded: Set<UUID>
    @State private var viewing: SiteMedia?

    var body: some View {
        Card(title: "Photos and Videos", systemImage: "photo.on.rectangle") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(media) { item in
                    let included = !excluded.contains(item.id)
                    Button { viewing = item } label: {
                        Color.clear.aspectRatio(1, contentMode: .fit)
                            .overlay { SiteMediaThumbnail(item: item, siteID: siteID).opacity(included ? 1 : 0.35) }
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .topTrailing) {
                        Button {
                            if included { excluded.insert(item.id) } else { excluded.remove(item.id) }
                        } label: {
                            Image(systemName: included ? "checkmark.circle.fill" : "circle")
                                .font(.title2)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, included ? AnyShapeStyle(.tint) : AnyShapeStyle(.white))
                                .shadow(radius: 2)
                                .padding(5)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("Publish this one"))
                        .accessibilityAddTraits(included ? .isSelected : [])
                    }
                }
            }
            Text("The diver confirmed they own these and that \(Brand.appName) may show them. Untick any you don't want on the public page.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .fullScreenCover(item: $viewing) { SiteMediaViewer(media: media, siteID: siteID, startAt: $0.id) }
    }
}

#Preview("Media") {
    @Previewable @State var excluded: Set<UUID> = [DiverSite.samples[1].media[1].id]
    SiteMediaReviewCard(media: DiverSite.samples[1].media, siteID: DiverSite.samples[1].id, excluded: $excluded).padding()
        .environment(AppEnvironment.preview())
}

#Preview("Offline, dark") {
    @Previewable @State var excluded: Set<UUID> = []
    SiteMediaReviewCard(media: DiverSite.samples[1].media, siteID: DiverSite.samples[1].id, excluded: $excluded).padding()
        .environment(AppEnvironment.preview(siteMedia: PreviewSiteMedia(works: false)))
        .preferredColorScheme(.dark)
}
