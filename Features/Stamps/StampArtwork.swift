import SwiftUI
import PelagicKit

/// One stamp, drawn like ink pressed into a logbook: a double outline in the
/// stamp's shape, its name, a centre picture (country outline or symbol) and
/// the date. Placeholder art until the designed stamps arrive; registry-list
/// sites get their own designs later, in batches (Serge, 2026-12-15).
struct StampArtwork: View {
    let stamp: Stamp
    /// Width in points; height follows the shape.
    var width: CGFloat = 110
    /// Locked stamps are drawn faint and grey.
    var locked: Bool = false
    /// Ink colour override (the passport's hologram view draws in light ink).
    var inkOverride: Color?

    private var height: CGFloat { width * stamp.shape.aspect }
    private var ink: Color { inkOverride ?? (locked ? .secondary : StampInk.color(for: stamp)) }
    private var isRound: Bool { stamp.shape == .circle || stamp.shape == .oval }
    private var isCountry: Bool { stamp.category == .countries && stamp.countryCode != nil }
    private var dateText: String? {
        guard !locked, let date = stamp.earnedOn else { return nil }
        return date.formatted(.dateTime.day().month(.abbreviated).year()).uppercased()
    }

    var body: some View {
        ZStack {
            outline
            if isRound { roundFace } else { flatFace }
        }
        .foregroundStyle(ink)
        .frame(width: width, height: height)
        .opacity(locked ? 0.45 : 0.9)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(StampText.title(stamp)))
        .accessibilityValue(locked ? Text("Not stamped yet") : Text(stamp.earnedOn?.formatted(date: .abbreviated, time: .omitted) ?? ""))
    }

    /// The double outline, worn away on one side like a real rubber stamp
    /// pressed unevenly. Where the wear falls is seeded per stamp; the text
    /// and picture stay crisp (Serge, 2026-12-15).
    private var outline: some View {
        ZStack {
            StampOutline(shape: stamp.shape)
                .strokeBorder(ink, lineWidth: max(1.5, width * 0.03))
            StampOutline(shape: stamp.shape)
                .inset(by: width * (isRound ? 0.17 : 0.06))
                .strokeBorder(ink, lineWidth: max(0.75, width * 0.012))
                .opacity(isCountry ? 0.6 : 1)
        }
        .mask {
            AngularGradient(stops: [
                .init(color: .black.opacity(0.18), location: 0),
                .init(color: .black, location: 0.16),
                .init(color: .black, location: 0.84),
                .init(color: .black.opacity(0.18), location: 1),
            ], center: .center, angle: .degrees(stamp.seeded(7) * 180))
        }
    }

    /// Circle and oval stamps: name curved over the top, date curved under
    /// the bottom, picture in the middle (Serge, 2026-12-15).
    private var roundFace: some View {
        ZStack {
            if isCountry, let code = stamp.countryCode {
                // The country fills the stamp, faint, with the text on top.
                CountryOutlineShape(rings: CountryOutlines.bundled.rings(for: code))
                    .fill(ink.opacity(0.22))
                    .padding(width * 0.1)
            } else {
                StampSymbol(name: stamp.symbol)
                    .frame(width: width * 0.32, height: height * 0.34)
            }
            CurvedText(top: StampText.title(stamp).uppercased(), bottom: dateText ?? (locked ? nil : "★"),
                       size: width * 0.085, inset: width * 0.095, tracking: width * 0.006)
            if !isCountry {
                // Small stars where the two lines of text meet.
                HStack {
                    Text("★")
                    Spacer()
                    Text("★")
                }
                .font(.system(size: width * 0.05))
                .padding(.horizontal, width * 0.075)
            }
        }
    }

    /// Rectangle and octagon stamps: name on top, picture, date below. The
    /// picture keeps its place whether the name takes one line or two.
    /// Certifications put the agency's name in the middle, in big letters,
    /// with the course above it.
    private var flatFace: some View {
        VStack(spacing: 0) {
            Text(flatTitle.uppercased())
                .font(.system(size: width * 0.075, weight: .heavy, design: .rounded))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.55)
                .frame(height: height * 0.26, alignment: .bottom)
            Group {
                if let agency = stamp.agency {
                    Text(agency.uppercased())
                        .font(.system(size: width * 0.2, weight: .black, design: .serif))
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                } else {
                    StampSymbol(name: stamp.symbol)
                        .padding(.vertical, height * 0.03)
                }
            }
            .frame(width: width * 0.56, height: height * 0.36)
            Text(dateText ?? " ")
                .font(.system(size: width * 0.06, weight: .semibold, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(height: height * 0.14)
        }
        .padding(.horizontal, width * (stamp.shape == .octagon ? 0.16 : 0.1))
        .frame(width: width, height: height)
    }

    /// The course alone when the agency is the big centre text.
    private var flatTitle: String {
        let title = StampText.title(stamp)
        guard let agency = stamp.agency, title.hasPrefix(agency + " ") else { return title }
        return String(title.dropFirst(agency.count + 1))
    }
}

/// Ink colour by kind of stamp, so a passport page has a few colours like a real one.
enum StampInk {
    static func color(for stamp: Stamp) -> Color {
        switch stamp.category {
        case .milestones: Color(red: 0.05, green: 0.45, blue: 0.55)
        case .certifications: Color(red: 0.10, green: 0.20, blue: 0.55)
        case .countries: Color(red: 0.62, green: 0.12, blue: 0.16)
        case .sites: Color(red: 0.42, green: 0.18, blue: 0.55)
        case .places: Color(red: 0.15, green: 0.45, blue: 0.25)
        case .depth: Color(red: 0.05, green: 0.25, blue: 0.60)
        case .time: Color(red: 0.30, green: 0.25, blue: 0.60)
        case .light: Color(red: 0.80, green: 0.45, blue: 0.05)
        case .diveTypes: Color(red: 0.45, green: 0.30, blue: 0.15)
        case .water: Color(red: 0.05, green: 0.50, blue: 0.70)
        case .gas: Color(red: 0.20, green: 0.55, blue: 0.20)
        case .life: Color(red: 0.00, green: 0.50, blue: 0.45)
        case .streaks: Color(red: 0.75, green: 0.30, blue: 0.10)
        case .people: Color(red: 0.70, green: 0.20, blue: 0.45)
        case .logbook: Color(red: 0.35, green: 0.30, blue: 0.25)
        }
    }
}

/// The stamp's outline.
struct StampOutline: InsettableShape {
    let shape: Stamp.Shape
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        switch shape {
        case .circle, .oval:
            return Path(ellipseIn: r)
        case .rectangle:
            return Path(roundedRect: r, cornerRadius: r.width * 0.06)
        case .octagon:
            let cut = min(r.width, r.height) * 0.29
            var p = Path()
            p.move(to: CGPoint(x: r.minX + cut, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - cut, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY + cut))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - cut))
            p.addLine(to: CGPoint(x: r.maxX - cut, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX + cut, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY - cut))
            p.addLine(to: CGPoint(x: r.minX, y: r.minY + cut))
            p.closeSubpath()
            return p
        }
    }

    func inset(by amount: CGFloat) -> StampOutline {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

/// A country's shape from `CountryOutlines` (unit box, y down).
struct CountryOutlineShape: Shape {
    let rings: [[CountryOutlines.Point]]

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let ox = rect.midX - side / 2
        let oy = rect.midY - side / 2
        var path = Path()
        for ring in rings {
            guard let first = ring.first else { continue }
            path.move(to: CGPoint(x: ox + first.x * side, y: oy + first.y * side))
            for point in ring.dropFirst() {
                path.addLine(to: CGPoint(x: ox + point.x * side, y: oy + point.y * side))
            }
            path.closeSubpath()
        }
        return path
    }
}

#Preview("Stamps") {
    let stamps = StampBook.stamps(dives: SampleDives.all, certifications: SampleDives.diver.certifications)
    ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))], spacing: 16) {
            ForEach(stamps) { StampArtwork(stamp: $0, locked: !$0.isEarned) }
        }
        .padding()
    }
}

#Preview("Stamps, dark") {
    let stamps = StampBook.stamps(dives: SampleDives.all)
    ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))], spacing: 16) {
            ForEach(stamps) { StampArtwork(stamp: $0, locked: !$0.isEarned) }
        }
        .padding()
    }
    .preferredColorScheme(.dark)
}
