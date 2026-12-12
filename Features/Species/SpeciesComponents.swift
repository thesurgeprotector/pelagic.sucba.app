import SwiftUI
import MapKit
import Charts
import PelagicKit

// Pieces shared by the species picker, species page and life list.

extension Color {
    /// Range shades (Serge, 2026-12-12): red, light orange, light yellow.
    static let rangeCommon = Color(red: 0.85, green: 0.27, blue: 0.17)
    static let rangeSeen = Color(red: 0.97, green: 0.64, blue: 0.36)
    static let rangeRare = Color(red: 0.98, green: 0.89, blue: 0.56)
    /// Report sources in the month chart.
    static let reportSightings = Color(red: 0.12, green: 0.44, blue: 0.56)
    static let reportUnconfirmed = Color(red: 0.35, green: 0.61, blue: 0.71)
    static let reportSurvey = Color(red: 0.61, green: 0.76, blue: 0.82)

    static func range(_ level: SpeciesRange.Level) -> Color {
        switch level {
        case .common: .rangeCommon
        case .seen: .rangeSeen
        case .rare: .rangeRare
        }
    }
}

/// "VU Vulnerable" pill, coloured by how threatened.
struct IUCNBadge: View {
    let status: IUCNStatus

    var body: some View {
        HStack(spacing: 4) {
            Text(status.rawValue).fontWeight(.bold)
            Text(status.label)
        }
        .font(.caption)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(background, in: Capsule())
        .foregroundStyle(foreground)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Threat status: \(status.label)"))
    }

    private var background: Color {
        switch status {
        case .criticallyEndangered, .extinctInTheWild, .extinct: Color(red: 0.85, green: 0.2, blue: 0.16)
        case .endangered: Color(red: 0.95, green: 0.6, blue: 0.24)
        case .vulnerable: Color(red: 0.97, green: 0.84, blue: 0.42)
        case .nearThreatened: Color(red: 0.8, green: 0.88, blue: 0.6)
        case .leastConcern: Color.green.opacity(0.2)
        case .dataDeficient, .notEvaluated: Color(.tertiarySystemFill)
        }
    }

    private var foreground: Color {
        switch status {
        case .criticallyEndangered, .extinctInTheWild, .extinct: .white
        case .endangered, .vulnerable, .nearThreatened: .black
        default: .primary
        }
    }
}

/// "Likely in the area this month" / "Unlikely…".
struct LikelihoodBadge: View {
    let likelihood: Likelihood
    var compact = false

    var body: some View {
        Text(compact ? (likelihood == .likely ? "Likely" : "Unlikely") : likelihood.label)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(likelihood == .likely ? Color.rangeCommon : Color.rangeRare, in: Capsule())
            .foregroundStyle(likelihood == .likely ? Color.white : Color.black)
    }
}

/// Square photo of the species, or its group's symbol when there's none.
struct SpeciesThumbnail: View {
    let profile: SpeciesProfile?
    var systemImage = "fish"
    var size: CGFloat = 52

    var body: some View {
        Group {
            if let url = profile?.photos.first?.url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    case .failure: symbol
                    default: ProgressView()
                    }
                }
            } else {
                symbol
            }
        }
        .frame(width: size, height: size)
        .background(Color(.tertiarySystemFill))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var symbol: some View {
        Image(systemName: systemImage).font(.title3).foregroundStyle(.secondary)
    }
}

/// Up to three credited photos, side by side, swiping sideways.
struct SpeciesPhotoStrip: View {
    let profile: SpeciesProfile

    var body: some View {
        if profile.photos.isEmpty {
            HStack(spacing: 12) {
                Image(systemName: "camera").foregroundStyle(.secondary)
                Text("No photo yet").font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 120)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        } else {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(profile.photos, id: \.url) { photo in
                        VStack(alignment: .leading, spacing: 4) {
                            AsyncImage(url: photo.url) { phase in
                                switch phase {
                                case .success(let image): image.resizable().scaledToFill()
                                case .failure: Image(systemName: "photo").font(.title2).foregroundStyle(.secondary)
                                default: ProgressView()
                                }
                            }
                            .frame(width: 260, height: 190)
                            .background(Color(.tertiarySystemFill))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            HStack(spacing: 4) {
                                Text(photo.credit ?? String(localized: "Anonymous"))
                                Text("·")
                                Link(photo.license, destination: photo.licenseURL)
                                Text("·")
                                Link("iNaturalist", destination: photo.sourceURL)
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(width: 260, alignment: .leading)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
        }
    }
}

/// Filled range areas in three shades, with the dive area ringed.
struct SpeciesRangeMap: View {
    let range: SpeciesRange
    var place: Coordinate?

    var body: some View {
        Map(initialPosition: .rect(frame), interactionModes: [.pan, .zoom]) {
            ForEach(SpeciesRange.Level.allCases, id: \.self) { level in
                ForEach(Array(range.polygons(level).enumerated()), id: \.offset) { _, polygon in
                    MapPolygon(Self.mkPolygon(polygon))
                        .foregroundStyle(Color.range(level).opacity(0.85))
                }
            }
            if let place {
                Annotation("", coordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)) {
                    Circle()
                        .strokeBorder(.primary, lineWidth: 2.5)
                        .background(Circle().fill(.primary.opacity(0.0001)))
                        .overlay(Circle().fill(.primary).frame(width: 6, height: 6))
                        .frame(width: 22, height: 22)
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
    }

    static func mkPolygon(_ polygon: RangePolygon) -> MKPolygon {
        func coords(_ ring: [Coordinate]) -> [CLLocationCoordinate2D] {
            ring.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        }
        let holes = polygon.holes.map { ring -> MKPolygon in
            let c = coords(ring)
            return MKPolygon(coordinates: c, count: c.count)
        }
        let outer = coords(polygon.outer)
        return MKPolygon(coordinates: outer, count: outer.count, interiorPolygons: holes)
    }

    /// The whole range plus the place, or the world for ocean-wide ranges.
    private var frame: MKMapRect {
        var points = range.allPoints
        if let place { points.append(place) }
        guard !points.isEmpty else { return .world }
        let lons = points.map(\.longitude)
        if (lons.max()! - lons.min()!) > 200 { return .world }
        var rect = MKMapRect.null
        for p in points {
            let mp = MKMapPoint(CLLocationCoordinate2D(latitude: p.latitude, longitude: p.longitude))
            rect = rect.union(MKMapRect(x: mp.x, y: mp.y, width: 0, height: 0))
        }
        return rect.insetBy(dx: -rect.width * 0.12 - 50_000, dy: -rect.height * 0.12 - 50_000)
    }
}

/// Map key for the three shades.
struct RangeKey: View {
    var body: some View {
        HStack(spacing: 12) {
            ForEach(SpeciesRange.Level.allCases.reversed(), id: \.self) { level in
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 3).fill(Color.range(level)).frame(width: 12, height: 12)
                    Text(level.label)
                }
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }
}

/// Reports near the place by month, stacked by source. Only the current
/// month's letter is highlighted; the bars keep their colours (Serge).
struct MonthReportsChart: View {
    let reports: AreaSpeciesReports
    let currentMonth: Int

    private struct Bar: Identifiable {
        let month: Int
        let source: String
        let count: Int
        var id: String { "\(month)-\(source)" }
    }

    private var bars: [Bar] {
        (1...12).flatMap { m in
            [Bar(month: m, source: String(localized: "Sightings"), count: reports.sightings[m - 1]),
             Bar(month: m, source: String(localized: "Unconfirmed"), count: reports.unconfirmed[m - 1]),
             Bar(month: m, source: String(localized: "Survey records"), count: reports.survey[m - 1])]
        }
    }

    var body: some View {
        Chart(bars) { bar in
            BarMark(x: .value("Month", bar.month), y: .value("Reports", bar.count), width: .ratio(0.7))
                .foregroundStyle(by: .value("Source", bar.source))
        }
        .chartForegroundStyleScale([
            String(localized: "Sightings"): Color.reportSightings,
            String(localized: "Unconfirmed"): Color.reportUnconfirmed,
            String(localized: "Survey records"): Color.reportSurvey,
        ])
        .chartXScale(domain: 0.5...12.5)
        .chartXAxis {
            AxisMarks(values: Array(1...12)) { value in
                AxisValueLabel(centered: false) {
                    if let m = value.as(Int.self) {
                        Text(Self.letter(m))
                            .fontWeight(m == currentMonth ? .heavy : .regular)
                            .foregroundStyle(m == currentMonth ? Color.rangeCommon : Color.secondary)
                    }
                }
            }
        }
        .chartLegend(position: .bottom, alignment: .leading)
        .frame(height: 170)
        .accessibilityLabel(Text("Reports by month"))
    }

    static func letter(_ month: Int) -> String {
        let symbols = Calendar.current.veryShortMonthSymbols
        return (1...12).contains(month) ? symbols[month - 1] : ""
    }
}

extension SpeciesDatabase {
    /// SF Symbol for a species' group.
    func systemImage(for profile: SpeciesProfile?) -> String {
        category(id: profile?.category)?.systemImage ?? "fish"
    }
}

// MARK: - Previews

#Preview("Badges") {
    VStack(alignment: .leading, spacing: 10) {
        ForEach(IUCNStatus.allCases, id: \.self) { IUCNBadge(status: $0) }
        LikelihoodBadge(likelihood: .likely)
        LikelihoodBadge(likelihood: .unlikely)
    }
    .padding()
}

#Preview("Range and chart, dark") {
    let db = SpeciesDatabase.bundled
    let horn = db.profile(id: "worms:276694")
    VStack {
        if let horn {
            SpeciesRangeMap(range: horn.range, place: db.areas.first?.center).frame(height: 240)
            RangeKey()
            if let reports = db.areas.first?.reports(for: horn.id) {
                MonthReportsChart(reports: reports, currentMonth: 12)
            }
        }
    }
    .padding()
    .preferredColorScheme(.dark)
}
