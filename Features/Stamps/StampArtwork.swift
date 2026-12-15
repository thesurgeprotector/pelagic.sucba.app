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

    private var height: CGFloat { width * stamp.shape.aspect }
    private var ink: Color { locked ? .secondary : StampInk.color(for: stamp) }

    var body: some View {
        ZStack {
            StampOutline(shape: stamp.shape)
                .stroke(ink, lineWidth: max(1.5, width * 0.03))
            StampOutline(shape: stamp.shape)
                .inset(by: width * 0.06)
                .stroke(ink, lineWidth: max(0.75, width * 0.012))
            VStack(spacing: width * 0.02) {
                Text(StampText.title(stamp).uppercased())
                    .font(.system(size: width * 0.085, weight: .heavy, design: .rounded))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                centre
                    .frame(width: width * 0.36, height: width * 0.28)
                if let date = stamp.earnedOn, !locked {
                    Text(date.formatted(.dateTime.day().month(.abbreviated).year()).uppercased())
                        .font(.system(size: width * 0.065, weight: .semibold, design: .monospaced))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .foregroundStyle(ink)
            .padding(.horizontal, width * 0.14)
            .padding(.vertical, height * 0.12)
        }
        .frame(width: width, height: height)
        .opacity(locked ? 0.45 : 0.9)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(StampText.title(stamp)))
        .accessibilityValue(locked ? Text("Not stamped yet") : Text(stamp.earnedOn?.formatted(date: .abbreviated, time: .omitted) ?? ""))
    }

    @ViewBuilder
    private var centre: some View {
        if let code = stamp.countryCode, stamp.category == .countries, !CountryOutlines.bundled.rings(for: code).isEmpty {
            CountryOutlineShape(rings: CountryOutlines.bundled.rings(for: code))
                .fill(ink.opacity(0.85))
                .aspectRatio(1, contentMode: .fit)
        } else {
            Image(systemName: stamp.symbol)
                .resizable()
                .scaledToFit()
                .fontWeight(.semibold)
        }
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
