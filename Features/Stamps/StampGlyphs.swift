import SwiftUI
import PelagicKit

/// A stamp's centre picture: an SF Symbol, or one of our own drawings where
/// no symbol fits (Serge, 2026-12-15: a tank for dive counts, a shipwreck,
/// a cave). Drawn in the current foreground style.
struct StampSymbol: View {
    let name: String

    var body: some View {
        switch name {
        case "pelagic.tank":
            Image("GearTank").renderingMode(.template).resizable().scaledToFit()
        case "pelagic.wreck":
            WreckGlyph().aspectRatio(1.2, contentMode: .fit)
        case "pelagic.cave":
            CaveGlyph().aspectRatio(1.2, contentMode: .fit)
        default:
            Image(systemName: name).resizable().scaledToFit().fontWeight(.semibold)
        }
    }
}

/// A ship's hull settled on the seabed, listing, with a broken mast.
struct WreckGlyph: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * w, y: y * h) }
            let style = GraphicsContext.Shading.style(.foreground)

            // Seabed.
            var bed = Path()
            bed.move(to: p(0.02, 0.88))
            bed.addCurve(to: p(0.5, 0.86), control1: p(0.18, 0.82), control2: p(0.34, 0.9))
            bed.addCurve(to: p(0.98, 0.86), control1: p(0.66, 0.82), control2: p(0.82, 0.9))
            context.stroke(bed, with: style, style: StrokeStyle(lineWidth: max(1, w * 0.045), lineCap: .round))

            // Hull and deckhouse, tilted as if resting on its side.
            var ship = Path()
            ship.move(to: p(0.08, 0.5))
            ship.addLine(to: p(0.92, 0.5))
            ship.addLine(to: p(0.8, 0.8))
            ship.addLine(to: p(0.2, 0.8))
            ship.closeSubpath()
            ship.addRect(CGRect(x: 0.42 * w, y: 0.34 * h, width: 0.24 * w, height: 0.17 * h))
            // Portholes, cut out.
            for x in [0.3, 0.45, 0.6, 0.75] {
                ship.addEllipse(in: CGRect(x: (x - 0.035) * w, y: 0.59 * h, width: 0.07 * w, height: 0.07 * w))
            }
            let tilt = CGAffineTransform(translationX: 0.5 * w, y: 0.65 * h).rotated(by: -0.18).translatedBy(x: -0.5 * w, y: -0.65 * h)
            context.fill(ship.applying(tilt), with: style, style: FillStyle(eoFill: true))

            // Broken mast.
            var mast = Path()
            mast.move(to: p(0.3, 0.5))
            mast.addLine(to: p(0.27, 0.22))
            mast.addLine(to: p(0.4, 0.12))
            context.stroke(mast.applying(tilt), with: style, style: StrokeStyle(lineWidth: max(1, w * 0.05), lineCap: .round, lineJoin: .round))
        }
    }
}

/// A rock face with a dark arched cave mouth and a few stalactites.
struct CaveGlyph: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * w, y: y * h) }
            var rock = Path()
            rock.move(to: p(0.02, 0.92))
            rock.addLine(to: p(0.06, 0.5))
            rock.addLine(to: p(0.22, 0.3))
            rock.addLine(to: p(0.38, 0.14))
            rock.addLine(to: p(0.56, 0.2))
            rock.addLine(to: p(0.74, 0.1))
            rock.addLine(to: p(0.9, 0.34))
            rock.addLine(to: p(0.98, 0.92))
            rock.closeSubpath()
            // The mouth, cut out.
            rock.move(to: p(0.24, 0.92))
            rock.addCurve(to: p(0.5, 0.42), control1: p(0.24, 0.62), control2: p(0.34, 0.42))
            rock.addCurve(to: p(0.76, 0.92), control1: p(0.66, 0.42), control2: p(0.76, 0.62))
            rock.closeSubpath()
            context.fill(rock, with: .style(.foreground), style: FillStyle(eoFill: true))
            // Stalactites hanging inside the mouth.
            var drips = Path()
            for (x, len) in [(0.38, 0.12), (0.5, 0.17), (0.62, 0.1)] {
                drips.move(to: p(x - 0.035, 0.46))
                drips.addLine(to: p(x, 0.46 + len))
                drips.addLine(to: p(x + 0.035, 0.46))
                drips.closeSubpath()
            }
            context.fill(drips, with: .style(.foreground))
        }
    }
}

/// Text set along the top and bottom of an ellipse, like the ring of a
/// rubber stamp. The top runs left to right over the top; the bottom reads
/// left to right along the bottom, upright.
struct CurvedText: View {
    var top: String?
    var bottom: String?
    /// Font size in points.
    var size: CGFloat
    var weight: Font.Weight = .heavy
    var design: Font.Design = .rounded
    /// Distance from the frame's edge to the middle of the text.
    var inset: CGFloat
    /// Extra space between letters, in points.
    var tracking: CGFloat = 0.6
    /// Most of the ellipse's perimeter one line may take before it shrinks.
    var maxShare: CGFloat = 0.4

    var body: some View {
        Canvas { context, canvasSize in
            let a = canvasSize.width / 2 - inset
            let b = canvasSize.height / 2 - inset
            guard a > 0, b > 0 else { return }
            let centre = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
            let arc = EllipseArc(a: a, b: b)
            if let top, !top.isEmpty { draw(top, onTop: true, arc: arc, centre: centre, in: &context) }
            if let bottom, !bottom.isEmpty { draw(bottom, onTop: false, arc: arc, centre: centre, in: &context) }
        }
        .accessibilityHidden(true)
    }

    private func draw(_ text: String, onTop: Bool, arc: EllipseArc, centre: CGPoint, in context: inout GraphicsContext) {
        func resolved(_ fontSize: CGFloat) -> [(GraphicsContext.ResolvedText, CGFloat)] {
            text.map { character in
                let glyph = context.resolve(Text(String(character)).font(.system(size: fontSize, weight: weight, design: design)).foregroundStyle(.foreground))
                return (glyph, glyph.measure(in: CGSize(width: 1000, height: 1000)).width + tracking)
            }
        }
        var glyphs = resolved(size)
        let total = glyphs.map(\.1).reduce(0, +)
        let room = arc.perimeter * maxShare
        if total > room {
            // Too long for the ring: shrink to fit rather than wrap.
            glyphs = resolved(size * room / total)
        }
        let width = glyphs.map(\.1).reduce(0, +)
        let mid = onTop ? -Double.pi / 2 : Double.pi / 2
        let centreLength = arc.length(to: mid)
        var run: CGFloat = 0
        for (glyph, advance) in glyphs {
            let offset = run + advance / 2 - width / 2
            run += advance
            // Top: clockwise from the left; bottom: anticlockwise, so it reads left to right.
            let theta = arc.angle(atLength: onTop ? centreLength + offset : centreLength - offset)
            let point = CGPoint(x: centre.x + arc.a * cos(theta), y: centre.y + arc.b * sin(theta))
            var tangent = atan2(arc.b * cos(theta), -arc.a * sin(theta))
            if !onTop { tangent += .pi }
            var layer = context
            layer.translateBy(x: point.x, y: point.y)
            layer.rotate(by: .radians(tangent))
            layer.draw(glyph, at: .zero, anchor: .center)
        }
    }
}

/// Arc length on an ellipse, tabulated so letters can be spaced evenly.
/// Angles run from -3π/2 to 3π/2 so both the top and the bottom have room
/// either side.
struct EllipseArc {
    let a: CGFloat
    let b: CGFloat
    private let thetas: [Double]
    private let lengths: [Double]
    let perimeter: CGFloat

    init(a: CGFloat, b: CGFloat, samples: Int = 720) {
        self.a = a
        self.b = b
        var thetas: [Double] = []
        var lengths: [Double] = []
        var total = 0.0
        let start = -1.5 * Double.pi
        let step = 3 * Double.pi / Double(samples)
        var previous = CGPoint(x: a * cos(start), y: b * sin(start))
        for i in 0...samples {
            let theta = start + Double(i) * step
            let point = CGPoint(x: a * cos(theta), y: b * sin(theta))
            total += hypot(point.x - previous.x, point.y - previous.y)
            previous = point
            thetas.append(theta)
            lengths.append(total)
        }
        self.thetas = thetas
        self.lengths = lengths
        perimeter = total / 1.5
    }

    func length(to theta: Double) -> Double {
        interpolate(theta, from: thetas, to: lengths)
    }

    func angle(atLength length: Double) -> Double {
        interpolate(length, from: lengths, to: thetas)
    }

    private func interpolate(_ x: Double, from xs: [Double], to ys: [Double]) -> Double {
        guard let first = xs.first, let last = xs.last else { return 0 }
        if x <= first { return ys[0] }
        if x >= last { return ys[ys.count - 1] }
        var low = 0, high = xs.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if xs[mid] <= x { low = mid } else { high = mid }
        }
        let span = xs[high] - xs[low]
        let t = span == 0 ? 0 : (x - xs[low]) / span
        return ys[low] + (ys[high] - ys[low]) * t
    }
}

#Preview("Glyphs") {
    HStack(spacing: 24) {
        StampSymbol(name: "pelagic.tank").frame(width: 60, height: 60)
        StampSymbol(name: "pelagic.wreck").frame(width: 60, height: 60)
        StampSymbol(name: "pelagic.cave").frame(width: 60, height: 60)
    }
    .foregroundStyle(.brown)
    .padding()
}

#Preview("Curved text, dark") {
    ZStack {
        Circle().stroke(.teal, lineWidth: 3)
        CurvedText(top: "FIRST SPLASH", bottom: "15 DEC 2026", size: 16, inset: 22)
    }
    .foregroundStyle(.teal)
    .frame(width: 200, height: 200)
    .padding()
    .preferredColorScheme(.dark)
}
