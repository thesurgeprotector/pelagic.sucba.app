import SwiftUI
import PelagicKit

/// The top of the Stats page (after Flighty's Passport, in our own design):
/// a world map with the period's dives, the countries' flags, and the big
/// numbers, with a passport-style line along the bottom.
struct PassportHeroCard: View {
    let stats: DiveStats
    let diverName: String
    let units: UnitPreferences
    @Environment(\.displayScale) private var displayScale
    @State private var shareImage: SharedImage?

    private var periodLabel: String {
        switch stats.period {
        case .allTime: String(localized: "All-Time")
        case .year(let year): String(year)
        }
    }

    var body: some View {
        card
            .overlay(alignment: .topTrailing) {
                Button {
                    shareImage = render()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(.white.opacity(0.15), in: Circle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("Share"))
                .padding(12)
            }
            .sheet(item: $shareImage) { ShareSheet(items: [$0.image]) }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 14) {
            WorldDotsMap(pins: stats.dives.compactMap(\.location.coordinate))
                .frame(height: 150)
            if !stats.countryCodes.isEmpty {
                flags
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("\(periodLabel) \(Brand.appName) Logbook".uppercased())
                    .font(.headline.weight(.heavy))
                    .foregroundStyle(Color(red: 0.55, green: 0.8, blue: 1))
                Text("LOGBOOK · REGISTRO · CARNET")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.5))
            }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                GridRow {
                    heroNumber("\(stats.diveCount)", "DIVES")
                    heroNumber(StatsFormat.daysHours(stats.totalSeconds), "UNDERWATER")
                }
                GridRow {
                    heroNumber(stats.deepestMeters.map { Formatting.measure($0, .length, units) } ?? "–", "DEEPEST")
                    HStack(spacing: 16) {
                        heroNumber("\(stats.siteCount)", "SITES")
                        heroNumber("\(stats.countryCodes.count)", "COUNTRIES")
                    }
                }
            }
            Text(machineLine)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .accessibilityHidden(true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Color(red: 0.04, green: 0.16, blue: 0.3), Color(red: 0.02, green: 0.3, blue: 0.42)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    private var flags: some View {
        let shown = stats.countryCodes.prefix(14)
        return HStack(spacing: -6) {
            ForEach(Array(shown), id: \.self) { code in
                Text(verbatim: Countries.flag(for: code))
                    .font(.title3)
                    .frame(width: 30, height: 30)
                    .background(.white.opacity(0.12), in: Circle())
            }
            if stats.countryCodes.count > shown.count {
                Text("+\(stats.countryCodes.count - shown.count)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.leading, 12)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(stats.countryCodes.count) countries"))
    }

    private func heroNumber(_ value: String, _ caption: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(caption).font(.caption.weight(.bold)).foregroundStyle(Color(red: 0.55, green: 0.8, blue: 1))
            Text(value).font(.system(.title, design: .rounded).weight(.bold)).monospacedDigit().foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .combine)
    }

    /// A machine-readable-style line, in our own format.
    private var machineLine: String {
        let name = diverName.uppercased().map { $0.isLetter ? String($0) : "<" }.joined()
        let app = Brand.appName.uppercased().filter(\.isLetter)
        let first = "\(periodLabel.uppercased().filter { $0.isLetter || $0.isNumber })<<\(name.isEmpty ? "DIVER" : name)<<DIVES\(stats.diveCount)<<<\(app)"
        let codes = stats.countryCodes.prefix(8).joined(separator: "<")
        let second = "LOG<<\(codes.isEmpty ? "OCEAN" : codes)<<SITES\(stats.siteCount)<<<<<<<<<<<<"
        return first + "\n" + second
    }

    @MainActor private func render() -> SharedImage? {
        let renderer = ImageRenderer(content: card.frame(width: 380).padding(12).background(Color.black))
        renderer.scale = max(displayScale, 2)
        return renderer.uiImage.map(SharedImage.init)
    }
}

/// The world drawn in fine horizontal lines (land only), with a dot for
/// each dive. Equirectangular, trimmed to 60° S...80° N.
struct WorldDotsMap: View {
    let pins: [Coordinate]
    var land: [[Coordinate]] = WorldMap.bundled.land

    var body: some View {
        Canvas { context, size in
            let south = -60.0, north = 80.0
            func point(_ c: Coordinate) -> CGPoint {
                CGPoint(x: (c.longitude + 180) / 360 * size.width, y: (north - c.latitude) / (north - south) * size.height)
            }
            var landPath = Path()
            for ring in land {
                guard let first = ring.first else { continue }
                landPath.move(to: point(first))
                for c in ring.dropFirst() { landPath.addLine(to: point(c)) }
                landPath.closeSubpath()
            }
            // Land as lines, clipped to the coastline.
            context.drawLayer { layer in
                layer.clip(to: landPath)
                var y = 0.0
                while y < size.height {
                    var line = Path()
                    line.move(to: CGPoint(x: 0, y: y))
                    line.addLine(to: CGPoint(x: size.width, y: y))
                    layer.stroke(line, with: .color(.white.opacity(0.45)), lineWidth: 0.8)
                    y += 2.4
                }
            }
            for pin in pins {
                let p = point(pin)
                let dot = CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7)
                context.fill(Path(ellipseIn: dot.insetBy(dx: -2, dy: -2)), with: .color(.orange.opacity(0.35)))
                context.fill(Path(ellipseIn: dot), with: .color(.orange))
                context.stroke(Path(ellipseIn: dot), with: .color(.white), lineWidth: 1)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("World map with \(pins.count) dives"))
    }
}

#Preview("Hero") {
    ScrollView {
        PassportHeroCard(stats: DiveStats(dives: SampleDives.all, period: .allTime), diverName: "Sample Diver", units: .metric)
            .padding()
    }
}

#Preview("Hero, empty, dark") {
    PassportHeroCard(stats: DiveStats(dives: [], period: .year(2026)), diverName: "", units: .imperial)
        .padding()
        .preferredColorScheme(.dark)
}
