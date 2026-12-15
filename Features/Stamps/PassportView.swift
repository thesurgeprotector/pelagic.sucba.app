import SwiftUI
import PelagicKit

/// The passport logbook: earned stamps pressed onto paper pages, a little
/// askew and off centre like hand stamps (Serge, 2026-12-15). The layout
/// comes from `PassportLayout`, so a page looks the same every time.
/// Any page can be shared as an image.
struct PassportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    let stamps: [Stamp]
    @State private var pageIndex = 0

    private var earned: [Stamp] { stamps.filter(\.isEarned) }
    private var pages: [PassportLayout.Page] { PassportLayout.pages(for: earned) }
    private var byID: [String: Stamp] { Dictionary(earned.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }

    var body: some View {
        NavigationStack {
            Group {
                if pages.isEmpty {
                    ContentUnavailableView {
                        Label("Your passport is empty", systemImage: "book.closed")
                    } description: {
                        Text("Stamps you earn are pressed in here, page by page.")
                    }
                } else {
                    TabView(selection: $pageIndex) {
                        ForEach(Array(pages.enumerated()), id: \.offset) { index, page in
                            PassportPageView(page: page, stamps: byID, number: index + 1)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 12)
                                .tag(index)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .always))
                    .indexViewStyle(.page(backgroundDisplayMode: .always))
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Passport")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                if let image = shareImage {
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(item: image, preview: SharePreview("\(Brand.appName) Passport", image: image)) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel(Text("Share this page"))
                    }
                }
            }
        }
    }

    /// The current page drawn off screen at a fixed size for sharing.
    @MainActor private var shareImage: Image? {
        guard pages.indices.contains(pageIndex) else { return nil }
        let content = PassportPageView(page: pages[pageIndex], stamps: byID, number: pageIndex + 1)
            .frame(width: 360, height: 360 * PassportLayout.pageAspect)
            .padding(24)
            .background(Color(white: 0.93))
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: content)
        renderer.scale = max(displayScale, 2)
        guard let ui = renderer.uiImage else { return nil }
        return Image(uiImage: ui)
    }
}

/// One paper page with its stamps placed.
struct PassportPageView: View {
    let page: PassportLayout.Page
    let stamps: [String: Stamp]
    let number: Int

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height / PassportLayout.pageAspect)
            ZStack(alignment: .topLeading) {
                PassportPaper()
                ForEach(page.placements, id: \.stampID) { placement in
                    if let stamp = stamps[placement.stampID] {
                        StampArtwork(stamp: stamp, width: placement.width * side)
                            .rotationEffect(.degrees(placement.rotationDegrees))
                            .position(x: placement.x * side, y: placement.y * side)
                    }
                }
                Text("\(number)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(PassportPaper.lineColor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 8)
            }
            .frame(width: side, height: side * PassportLayout.pageAspect)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1 / PassportLayout.pageAspect, contentMode: .fit)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Passport page \(number)"))
    }
}

/// Cream paper with a faint guilloche-style wave pattern. It stays paper
/// coloured in dark mode, like a real page under a lamp, but dimmer.
struct PassportPaper: View {
    @Environment(\.colorScheme) private var scheme
    static let lineColor = Color(red: 0.55, green: 0.62, blue: 0.66).opacity(0.55)

    var body: some View {
        let paper = scheme == .dark
            ? Color(red: 0.80, green: 0.77, blue: 0.70)
            : Color(red: 0.97, green: 0.95, blue: 0.89)
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(paper)
            .overlay {
                Canvas { context, size in
                    let lines = 18
                    for i in 0..<lines {
                        var path = Path()
                        let baseY = size.height * (Double(i) + 0.5) / Double(lines)
                        path.move(to: CGPoint(x: 0, y: baseY))
                        var x = 0.0
                        while x <= size.width {
                            let y = baseY + sin(x / size.width * .pi * 6 + Double(i) * 0.7) * 4
                            path.addLine(to: CGPoint(x: x, y: y))
                            x += 4
                        }
                        context.stroke(path, with: .color(Self.lineColor.opacity(0.35)), lineWidth: 0.6)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Self.lineColor, lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
    }
}

#Preview("Passport") {
    PassportView(stamps: StampBook.stamps(dives: SampleDives.all, certifications: SampleDives.diver.certifications))
}

#Preview("Passport, dark") {
    PassportView(stamps: StampBook.stamps(dives: SampleDives.all, certifications: SampleDives.diver.certifications))
        .preferredColorScheme(.dark)
}

#Preview("Passport, empty") {
    PassportView(stamps: [])
}
