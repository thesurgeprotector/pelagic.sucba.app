import SwiftUI
import UIKit
import CoreText
import PelagicKit

/// The passport logbook (Serge, 2026-12-15, after Flighty's passport): a
/// cover, then pages that turn like paper. The first page holds the
/// certification stamps, big ones first; then each group of stamps gets its
/// own page (two short groups share one, Serge 2026-12-18), and groups with
/// no stamps get none. Every page has a header and
/// a punched-out footer with the app's name and the diver's name. A
/// hologram view redraws the pages in iridescent foil. Any page can be
/// shared as an image.
struct PassportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    let stamps: [Stamp]
    let diverName: String
    @State private var index = 0
    @State private var hologram = false
    @State private var tilt = DeviceTilt()

    private var earned: [Stamp] { stamps.filter(\.isEarned) }
    private var pages: [PassportLayout.Page] { PassportLayout.pages(for: earned) }
    private var byID: [String: Stamp] { Dictionary(earned.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }
    private var sequence: String { PassportSequence.text(appName: Brand.appName, stamps: earned) }
    private var ownerName: String {
        let trimmed = diverName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "Diver") : trimmed
    }

    var body: some View {
        VStack(spacing: 14) {
            topBar
            PageSegments(count: pages.count + 1, current: index, hologram: hologram)
                .padding(.horizontal, 20)
            if pages.isEmpty {
                Spacer()
                ContentUnavailableView {
                    Label("Your passport is empty", systemImage: "book.closed")
                } description: {
                    Text("Stamps you earn are pressed in here, page by page.")
                }
                Spacer()
            } else {
                PageCurl(pages: pageViews, index: $index)
                    .padding(.horizontal, 20)
                    .frame(maxHeight: .infinity)
                footer
            }
        }
        .padding(.bottom, 8)
        .background { background.ignoresSafeArea() }
        .animation(.easeInOut(duration: 0.35), value: hologram)
        .sensoryFeedback(.selection, trigger: index)
        // The foil follows the phone's motion while the hologram is on.
        .onChange(of: hologram, initial: true) { _, on in on ? tilt.start() : tilt.stop() }
        .onDisappear { tilt.stop() }
    }

    private var topBar: some View {
        HStack {
            CircleButton(systemImage: "xmark", label: "Close", hologram: hologram) { dismiss() }
            Spacer()
            Text("Your Dive Passport").font(.headline).foregroundStyle(hologram ? .white : .primary)
            Spacer()
            CircleButton(systemImage: hologram ? "sparkles.rectangle.stack.fill" : "sparkles.rectangle.stack",
                         label: hologram ? "Paper view" : "Hologram view", hologram: hologram) { hologram.toggle() }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    @ViewBuilder
    private var footer: some View {
        if index == 0 {
            Text("Swipe left to open")
                .font(.title3.weight(.semibold))
                .foregroundStyle(hologram ? .white : PassportStyle.navy)
                .frame(height: 52)
        } else {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(ownerName)'s \(Brand.appName) Passport").font(.subheadline.weight(.semibold))
                    Text("Page \(index) of \(pages.count)").font(.caption).foregroundStyle(.secondary)
                }
                .foregroundStyle(hologram ? .white : .primary)
                Spacer()
                if let image = shareImage {
                    ShareLink(item: image, preview: SharePreview("\(Brand.appName) Passport", image: image)) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .background(.thinMaterial, in: Circle())
                    }
                    .accessibilityLabel(Text("Share this page"))
                }
            }
            .padding(.horizontal, 24)
            .frame(height: 52)
        }
    }

    @ViewBuilder
    private var background: some View {
        if hologram {
            LinearGradient(colors: [Color(red: 0.32, green: 0.22, blue: 0.62), Color(red: 0.18, green: 0.12, blue: 0.38)],
                           startPoint: .top, endPoint: .bottom)
        } else {
            Color(.systemGroupedBackground)
        }
    }

    private var pageViews: [AnyView] {
        [AnyView(PassportCover(appName: Brand.appName, hologram: hologram, tilt: tilt))]
            + pages.enumerated().map { number, page in
                AnyView(PassportPageView(page: page, stamps: byID, number: number + 1, appName: Brand.appName,
                                         diverName: ownerName, sequence: sequence, hologram: hologram, tilt: tilt))
            }
    }

    /// The current page (or the cover) drawn off screen for sharing.
    @MainActor private var shareImage: Image? {
        let views = pageViews
        guard views.indices.contains(index) else { return nil }
        let content = views[index]
            .frame(width: 360, height: 360 * PassportLayout.pageAspect)
            .padding(28)
            .background(hologram ? Color(red: 0.2, green: 0.13, blue: 0.42) : Color(white: 0.95))
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: content)
        renderer.scale = max(displayScale, 2)
        guard let ui = renderer.uiImage else { return nil }
        return Image(uiImage: ui)
    }
}

/// Colours the passport shares.
enum PassportStyle {
    static let navy = Color(red: 0.08, green: 0.13, blue: 0.32)
    static let ink = Color(red: 0.13, green: 0.25, blue: 0.62)
    static let gold = LinearGradient(colors: [Color(red: 0.93, green: 0.84, blue: 0.62), Color(red: 0.76, green: 0.62, blue: 0.36),
                                              Color(red: 0.95, green: 0.88, blue: 0.68)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)
    static let foil = AngularGradient(colors: [.pink, .purple, .blue, .cyan, .mint, .yellow, .orange, .pink], center: .center)
    static let paper = Color(red: 0.96, green: 0.95, blue: 0.91)
    static let lines = Color(red: 0.55, green: 0.62, blue: 0.66)
}

private struct CircleButton: View {
    let systemImage: String
    let label: LocalizedStringKey
    let hologram: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(hologram ? .white : .primary)
                .frame(width: 44, height: 44)
                .background(hologram ? AnyShapeStyle(.white.opacity(0.18)) : AnyShapeStyle(.thinMaterial), in: Circle())
        }
        .accessibilityLabel(Text(label))
    }
}

/// One bar per page, filled up to the current one.
private struct PageSegments: View {
    let count: Int
    let current: Int
    let hologram: Bool

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i <= current ? (hologram ? Color.white : PassportStyle.ink) : Color.secondary.opacity(0.25))
                    .frame(height: 4)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Cover

/// The closed book: navy with gold lettering and our own emblem (a globe
/// with an orbit and a fish), a few page edges showing on the right.
struct PassportCover: View {
    let appName: String
    var hologram = false
    var tilt: DeviceTilt?

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            ZStack {
                // Page edges peeking out.
                ForEach(0..<3) { i in
                    UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 4, bottomTrailingRadius: 24, topTrailingRadius: 24)
                        .fill(PassportStyle.paper)
                        .overlay(UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 4, bottomTrailingRadius: 24, topTrailingRadius: 24)
                            .stroke(.black.opacity(0.08), lineWidth: 0.5))
                        .offset(x: CGFloat(3 - i) * 2.5, y: CGFloat(3 - i) * 0.8)
                }
                UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 4, bottomTrailingRadius: 24, topTrailingRadius: 24)
                    .fill(hologram ? AnyShapeStyle(LinearGradient(colors: [Color(red: 0.3, green: 0.18, blue: 0.55), Color(red: 0.14, green: 0.1, blue: 0.32)], startPoint: .top, endPoint: .bottom))
                                   : AnyShapeStyle(PassportStyle.navy.gradient))
                    .overlay { CoverTexture().opacity(hologram ? 0.25 : 0.12) }
                    .overlay {
                        if hologram { HologramSheen(tilt: tilt).blendMode(.screen).opacity(0.55) }
                    }
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 4, bottomTrailingRadius: 24, topTrailingRadius: 24))
                    .shadow(color: .black.opacity(0.3), radius: 10, y: 6)
                VStack(spacing: w * 0.02) {
                    Text(appName.uppercased())
                        .font(.system(size: w * 0.06, weight: .bold))
                        .tracking(w * 0.004)
                        .foregroundStyle(.white.opacity(0.75))
                    Text("LOGBOOK")
                        .font(.system(size: w * 0.15, weight: .bold, design: .serif))
                        .foregroundStyle(PassportStyle.gold)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    Spacer()
                    CoverEmblem()
                        .frame(width: w * 0.58, height: w * 0.58)
                    Spacer()
                    Text("DIVE PASSPORT")
                        .font(.system(size: w * 0.05, weight: .semibold))
                        .tracking(w * 0.006)
                        .foregroundStyle(.white.opacity(0.8))
                    // The chip mark of an e-passport.
                    RoundedRectangle(cornerRadius: 2)
                        .fill(PassportStyle.gold)
                        .frame(width: w * 0.1, height: w * 0.06)
                        .overlay(Circle().stroke(PassportStyle.navy, lineWidth: 1).frame(width: w * 0.025))
                }
                .padding(.vertical, w * 0.12)
                .padding(.horizontal, w * 0.08)
            }
        }
        .aspectRatio(1 / PassportLayout.pageAspect, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(appName) Logbook, dive passport cover"))
    }
}

/// Gold globe: rim, latitude and longitude lines, a dashed orbit and a fish.
private struct CoverEmblem: View {
    var body: some View {
        ZStack {
            Circle().stroke(PassportStyle.gold, lineWidth: 2)
            ForEach([0.38, 0.75], id: \.self) { k in
                Ellipse().stroke(PassportStyle.gold, lineWidth: 1).scaleEffect(x: 1, y: k)
                Ellipse().stroke(PassportStyle.gold, lineWidth: 1).scaleEffect(x: k, y: 1)
            }
            Rectangle().fill(PassportStyle.gold).frame(height: 1.5)
            Rectangle().fill(PassportStyle.gold).frame(width: 1.5)
            Ellipse()
                .stroke(PassportStyle.gold, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [5, 7]))
                .scaleEffect(x: 1.3, y: 0.4)
                .rotationEffect(.degrees(-28))
            Image(systemName: "fish.fill")
                .resizable()
                .scaledToFit()
                .frame(width: 70)
                .foregroundStyle(PassportStyle.gold)
                .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
        }
    }
}

/// Faint world-grid lines on the cover cloth.
private struct CoverTexture: View {
    var body: some View {
        Canvas { context, size in
            for i in 0..<14 {
                var path = Path()
                let y = size.height * Double(i) / 13
                path.move(to: CGPoint(x: 0, y: y))
                path.addQuadCurve(to: CGPoint(x: size.width, y: y), control: CGPoint(x: size.width / 2, y: y - 18))
                context.stroke(path, with: .color(.white), lineWidth: 0.6)
            }
            for i in 0..<9 {
                var path = Path()
                let x = size.width * Double(i) / 8
                path.move(to: CGPoint(x: x, y: 0))
                path.addQuadCurve(to: CGPoint(x: x, y: size.height), control: CGPoint(x: size.width / 2 + (x - size.width / 2) * 1.4, y: size.height / 2))
                context.stroke(path, with: .color(.white), lineWidth: 0.6)
            }
        }
    }
}

// MARK: - Pages

/// One page: paper (or foil), a header for its group, the stamps, and the
/// punched footer.
struct PassportPageView: View {
    let page: PassportLayout.Page
    let stamps: [String: Stamp]
    let number: Int
    let appName: String
    let diverName: String
    let sequence: String
    var hologram = false
    var tilt: DeviceTilt?

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height / PassportLayout.pageAspect)
            ZStack(alignment: .topLeading) {
                PassportPaper(sequence: sequence, hologram: hologram)
                header(side: side)
                if let second = page.secondSection, let y = page.secondHeaderY {
                    subHeader(StampText.category(second), side: side)
                        .offset(y: y * side)
                }
                ForEach(page.placements, id: \.stampID) { placement in
                    if let stamp = stamps[placement.stampID] {
                        StampArtwork(stamp: stamp, width: placement.width * side, inkOverride: hologram ? .white : nil)
                            .rotationEffect(.degrees(placement.rotationDegrees))
                            .position(x: placement.x * side, y: placement.y * side)
                    }
                }
                if hologram {
                    HologramSheen(tilt: tilt).blendMode(.overlay).allowsHitTesting(false)
                        .clipShape(PassportPaper.shape)
                }
                footer(side: side)
            }
            .frame(width: side, height: side * PassportLayout.pageAspect)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1 / PassportLayout.pageAspect, contentMode: .fit)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Passport page \(number): \(page.sections.map(Self.title).joined(separator: ", "))"))
    }

    private var title: String { Self.title(page.section) }

    static func title(_ section: Stamp.Category) -> String {
        section == .certifications ? String(localized: "Certification Stamps") : StampText.category(section)
    }

    /// The second group's header, mid-page: smaller than the page header.
    private func subHeader(_ text: String, side: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: side * 0.006) {
            Text(text.uppercased())
                .font(.system(size: side * 0.042, weight: .bold))
                .foregroundStyle(hologram ? AnyShapeStyle(.white) : AnyShapeStyle(PassportStyle.ink))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Rectangle()
                .fill(hologram ? Color.white.opacity(0.35) : PassportStyle.lines.opacity(0.5))
                .frame(height: 1)
        }
        .padding(.horizontal, side * 0.07)
        .padding(.top, side * 0.012)
        .frame(width: side, alignment: .leading)
    }

    private func header(side: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: side * 0.008) {
            Text(title.uppercased())
                .font(.system(size: side * 0.055, weight: .bold))
                .foregroundStyle(hologram ? AnyShapeStyle(.white) : AnyShapeStyle(PassportStyle.ink))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(page.isContinued ? String(localized: "CONTINUED · PAGE \(number)") : String(localized: "PAGE \(number) · STAMPS · TIMBRES · SELLOS"))
                .font(.system(size: side * 0.03, weight: .semibold))
                .foregroundStyle(hologram ? AnyShapeStyle(.white.opacity(0.6)) : AnyShapeStyle(PassportStyle.lines))
            Rectangle()
                .fill(hologram ? Color.white.opacity(0.35) : PassportStyle.lines.opacity(0.5))
                .frame(height: 1)
                .padding(.top, side * 0.01)
        }
        .padding(.horizontal, side * 0.07)
        .padding(.top, side * 0.06)
        .frame(width: side, alignment: .leading)
    }

    /// The app's name punched through the page, the diver's name under it.
    private func footer(side: CGFloat) -> some View {
        VStack(spacing: side * 0.02) {
            PunchedText(text: appName.uppercased() + " APP")
                .frame(height: side * 0.085)
            PunchedText(text: diverName.uppercased(), weight: .regular)
                .frame(height: side * 0.05)
        }
        .foregroundStyle(hologram ? Color.white.opacity(0.7) : Color.black.opacity(0.55))
        .padding(.horizontal, side * 0.12)
        .frame(width: side, height: side * PassportLayout.pageAspect, alignment: .bottom)
        .padding(.bottom, side * 0.06)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(appName), \(diverName)"))
    }
}

/// Paper with fine guilloche waves and a faint passport sequence of the
/// app's name and the diver's countries behind everything. In the hologram
/// view the paper turns to dark foil.
struct PassportPaper: View {
    static let shape = UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 6, bottomTrailingRadius: 18, topTrailingRadius: 18)
    let sequence: String
    var hologram = false

    var body: some View {
        Self.shape
            .fill(hologram ? AnyShapeStyle(LinearGradient(colors: [Color(red: 0.22, green: 0.14, blue: 0.45), Color(red: 0.12, green: 0.08, blue: 0.3)],
                                                          startPoint: .top, endPoint: .bottom))
                           : AnyShapeStyle(PassportStyle.paper))
            .overlay {
                Canvas { context, size in
                    let lineColor: Color = hologram ? .white : PassportStyle.lines
                    // Passport sequence rows.
                    let rows = 26
                    for i in 0..<rows {
                        let y = size.height * (Double(i) + 0.5) / Double(rows)
                        let shift = Double((i * 37) % 200)
                        let text = Text(String(repeating: sequence, count: 4))
                            .font(.system(size: 7, weight: .medium, design: .monospaced))
                            .foregroundStyle(lineColor.opacity(hologram ? 0.12 : 0.22))
                        context.draw(text, at: CGPoint(x: -shift, y: y), anchor: .leading)
                    }
                    // Guilloche waves.
                    for i in 0..<16 {
                        var path = Path()
                        let baseY = size.height * (Double(i) + 0.5) / 16
                        path.move(to: CGPoint(x: 0, y: baseY))
                        var x = 0.0
                        while x <= size.width {
                            let y = baseY + sin(x / size.width * .pi * 6 + Double(i) * 0.7) * 5
                            path.addLine(to: CGPoint(x: x, y: y))
                            x += 4
                        }
                        context.stroke(path, with: .color(lineColor.opacity(hologram ? 0.12 : 0.2)), lineWidth: 0.6)
                    }
                }
                .clipShape(Self.shape)
            }
            .overlay { Self.shape.strokeBorder(.black.opacity(0.08), lineWidth: 1) }
            .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
    }
}

/// Moving iridescent foil for the hologram view.
struct HologramSheen: View {
    /// The phone's tilt; the foil and the light band follow it. Without a
    /// motion sensor they drift slowly on their own.
    var tilt: DeviceTilt?

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let live = tilt?.isLive == true
            let x = live ? tilt?.x ?? 0 : sin(t * 0.6)
            let y = live ? tilt?.y ?? 0 : cos(t * 0.45) * 0.5
            GeometryReader { proxy in
                let size = proxy.size
                ZStack {
                    PassportStyle.foil
                        .rotationEffect(.degrees(live ? x * 70 + y * 40 : t * 12))
                        .scaleEffect(2.2)
                        .blur(radius: 30)
                        .opacity(0.7)
                    LinearGradient(colors: [.clear, .white.opacity(0.5), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .frame(width: size.width * 0.5)
                        .rotationEffect(.degrees(25))
                        .offset(x: CGFloat(x) * size.width * 0.7, y: CGFloat(y) * size.height * 0.3)
                }
                .frame(width: size.width, height: size.height)
                .clipped()
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Text drawn as a run of punched holes, like the perforated name at the
/// foot of a passport page. Each letter's outline becomes a row of dots.
struct PunchedText: View {
    let text: String
    var weight: UIFont.Weight = .light

    var body: some View {
        Canvas { context, size in
            let glyphs = GlyphPath.path(for: text, size: 100, weight: weight)
            let bounds = glyphs.boundingBoxOfPath
            guard bounds.width > 0, bounds.height > 0 else { return }
            let scale = min(size.width / bounds.width, size.height / bounds.height)
            let transform = CGAffineTransform(translationX: (size.width - bounds.width * scale) / 2, y: (size.height - bounds.height * scale) / 2)
                .scaledBy(x: scale, y: scale)
                .translatedBy(x: -bounds.minX, y: -bounds.minY)
            let path = Path(glyphs).applying(transform)
            let dot = max(1.2, size.height * 0.07)
            context.stroke(path, with: .style(.foreground), style: StrokeStyle(lineWidth: dot, lineCap: .round, dash: [0, dot * 2.1]))
        }
        .accessibilityHidden(true)
    }
}

/// Letter outlines from Core Text, y pointing down.
enum GlyphPath {
    static func path(for text: String, size: CGFloat, weight: UIFont.Weight) -> CGPath {
        let base = UIFont.monospacedSystemFont(ofSize: size, weight: weight)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: base]))
        let result = CGMutablePath()
        guard let runs = CTLineGetGlyphRuns(line) as? [CTRun] else { return result }
        for run in runs {
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let font = attributes[kCTFontAttributeName as String].map { $0 as! CTFont } ?? (base as CTFont)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
            for i in 0..<count {
                guard let glyph = CTFontCreatePathForGlyph(font, glyphs[i], nil) else { continue }
                // Core Text draws y up; flip to y down.
                let transform = CGAffineTransform(translationX: positions[i].x, y: -positions[i].y).scaledBy(x: 1, y: -1)
                result.addPath(glyph, transform: transform)
            }
        }
        return result
    }
}

/// The faint machine-readable-style line behind every page: the app's name,
/// then the country codes stamped so far.
enum PassportSequence {
    static func text(appName: String, stamps: [Stamp]) -> String {
        let name = appName.uppercased().filter { $0.isLetter || $0.isNumber }
        let codes = stamps.compactMap(\.countryCode).map { $0.uppercased() }
        let unique = codes.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return "P<\(name)<<LOGBOOK<<" + (unique.isEmpty ? "DIVE" : unique.joined(separator: "<")) + "<<<<"
    }
}

// MARK: - Page turning

/// Pages that turn with a paper curl (UIKit's page-curl transition, which
/// SwiftUI has no equivalent for).
struct PageCurl: UIViewControllerRepresentable {
    let pages: [AnyView]
    @Binding var index: Int

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let controller = UIPageViewController(transitionStyle: .pageCurl, navigationOrientation: .horizontal,
                                              options: [.spineLocation: NSNumber(value: UIPageViewController.SpineLocation.min.rawValue)])
        controller.isDoubleSided = false
        controller.dataSource = context.coordinator
        controller.delegate = context.coordinator
        controller.view.backgroundColor = .clear
        context.coordinator.update(pages)
        if let first = context.coordinator.controllers.first {
            controller.setViewControllers([first], direction: .forward, animated: false)
        }
        return controller
    }

    func updateUIViewController(_ controller: UIPageViewController, context: Context) {
        context.coordinator.parent = self
        context.coordinator.update(pages)
        let current = controller.viewControllers?.first
        let shown = context.coordinator.controllers.firstIndex { $0 === current }
        if shown == nil, let page = context.coordinator.controllers[safe: min(index, context.coordinator.controllers.count - 1)] {
            controller.setViewControllers([page], direction: .forward, animated: false)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: PageCurl
        var controllers: [UIHostingController<AnyView>] = []

        init(_ parent: PageCurl) { self.parent = parent }

        /// Reuses the hosting controllers so a turned page stays put when
        /// the content redraws (hologram on or off).
        func update(_ pages: [AnyView]) {
            for (i, page) in pages.enumerated() {
                let view = AnyView(page.padding(.vertical, 4))
                if i < controllers.count {
                    controllers[i].rootView = view
                } else {
                    let host = UIHostingController(rootView: view)
                    host.view.backgroundColor = .clear
                    controllers.append(host)
                }
            }
            if controllers.count > pages.count { controllers.removeLast(controllers.count - pages.count) }
        }

        func pageViewController(_ pageViewController: UIPageViewController, viewControllerBefore viewController: UIViewController) -> UIViewController? {
            guard let i = controllers.firstIndex(where: { $0 === viewController }), i > 0 else { return nil }
            return controllers[i - 1]
        }

        func pageViewController(_ pageViewController: UIPageViewController, viewControllerAfter viewController: UIViewController) -> UIViewController? {
            guard let i = controllers.firstIndex(where: { $0 === viewController }), i + 1 < controllers.count else { return nil }
            return controllers[i + 1]
        }

        func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool,
                                previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            guard completed, let shown = pageViewController.viewControllers?.first,
                  let i = controllers.firstIndex(where: { $0 === shown }) else { return }
            parent.index = i
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

#Preview("Passport") {
    PassportView(stamps: StampBook.stamps(dives: SampleDives.all, certifications: SampleDives.diver.certifications), diverName: SampleDives.diver.name)
}

#Preview("Passport, dark") {
    PassportView(stamps: StampBook.stamps(dives: SampleDives.all, certifications: SampleDives.diver.certifications), diverName: SampleDives.diver.name)
        .preferredColorScheme(.dark)
}

#Preview("Passport, empty") {
    PassportView(stamps: [], diverName: "")
}

#Preview("Page, hologram") {
    let stamps = StampBook.stamps(dives: SampleDives.all, certifications: SampleDives.diver.certifications)
    let page = PassportLayout.pages(for: stamps)[0]
    PassportPageView(page: page, stamps: Dictionary(stamps.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), number: 1,
                     appName: Brand.appName, diverName: "Sample Diver", sequence: PassportSequence.text(appName: Brand.appName, stamps: stamps),
                     hologram: true)
        .padding()
        .background(Color(red: 0.2, green: 0.13, blue: 0.42))
}
