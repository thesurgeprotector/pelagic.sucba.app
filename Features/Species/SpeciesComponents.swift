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

/// "Likely", "Possible" or "Unlikely" in the area this month.
struct LikelihoodBadge: View {
    let likelihood: Likelihood
    var compact = false

    var body: some View {
        Text(compact ? likelihood.shortLabel : likelihood.label)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(background, in: Capsule())
            .foregroundStyle(likelihood == .likely ? Color.white : Color.black)
    }

    private var background: Color {
        switch likelihood {
        case .likely: .rangeCommon
        case .possible: .rangeSeen
        case .unlikely: .rangeRare
        }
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
        Image(speciesSymbol: systemImage).font(.title3).foregroundStyle(.secondary)
    }
}

/// Up to three credited photos, side by side, swiping sideways.
struct SpeciesPhotoStrip: View {
    let profile: SpeciesProfile
    @State private var opened: OpenedPhoto?

    struct OpenedPhoto: Identifiable {
        let index: Int
        var id: Int { index }
    }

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
                            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .onTapGesture { opened = OpenedPhoto(index: profile.photos.firstIndex(of: photo) ?? 0) }
                            .accessibilityAddTraits(.isButton)
                            .accessibilityHint(Text("Opens the photo full screen"))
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
            .fullScreenCover(item: $opened) { opened in
                SpeciesPhotoViewer(photos: profile.photos, title: profile.commonName, selection: opened.index)
            }
        }
    }
}

/// The species' photos full screen: swipe between them, pinch or
/// double-tap to zoom, credit underneath.
struct SpeciesPhotoViewer: View {
    let photos: [SpeciesPhoto]
    let title: String
    @State var selection: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TabView(selection: $selection) {
                ForEach(Array(photos.enumerated()), id: \.offset) { index, photo in
                    VStack(spacing: 10) {
                        ZoomablePhoto(url: photo.largeURL, fallback: photo.url)
                        HStack(spacing: 4) {
                            Text(photo.credit ?? String(localized: "Anonymous"))
                            Text("·")
                            Link(photo.license, destination: photo.licenseURL)
                            Text("·")
                            Link("iNaturalist", destination: photo.sourceURL)
                        }
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.8))
                        .tint(.white)
                        .lineLimit(1)
                        .padding(.horizontal)
                        .padding(.bottom, 36)
                    }
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: photos.count > 1 ? .always : .never))
            .background(.black)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.black, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

/// One photo that fills the screen and zooms with a pinch or double tap.
struct ZoomablePhoto: View {
    let url: URL
    var fallback: URL?
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var useFallback = false

    var body: some View {
        AsyncImage(url: useFallback ? (fallback ?? url) : url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFit()
                    .scaleEffect(scale)
                    .offset(offset)
                    .gesture(zoom.simultaneously(with: pan))
                    .onTapGesture(count: 2) { withAnimation(.spring) { reset(to: scale > 1 ? 1 : 2.5) } }
            case .failure:
                if !useFallback, fallback != nil {
                    ProgressView().onAppear { useFallback = true }
                } else {
                    ContentUnavailableView("Photo didn't load", systemImage: "photo", description: Text("Check your connection and try again."))
                }
            default:
                ProgressView().tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    private var zoom: some Gesture {
        MagnifyGesture()
            .onChanged { scale = min(5, max(1, lastScale * $0.magnification)) }
            .onEnded { _ in
                lastScale = scale
                if scale <= 1 { withAnimation(.spring) { reset(to: 1) } }
            }
    }

    private var pan: some Gesture {
        DragGesture(minimumDistance: scale > 1 ? 0 : 10_000)
            .onChanged { offset = CGSize(width: lastOffset.width + $0.translation.width, height: lastOffset.height + $0.translation.height) }
            .onEnded { _ in lastOffset = offset }
    }

    private func reset(to newScale: CGFloat) {
        scale = newScale
        lastScale = newScale
        if newScale == 1 {
            offset = .zero
            lastOffset = .zero
        }
    }
}

/// Filled range areas in three shades, with the dive area ringed.
///
/// Drawn with MKMapView in map points rather than coordinates: a range
/// that crosses the date line keeps going east past 180° instead of
/// stopping there (`dateLineCut`), which coordinates can't express (they
/// wrap back to -180 and the area gets drawn the long way round).
struct SpeciesRangeMap: UIViewRepresentable {
    let range: SpeciesRange
    var place: Coordinate?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat)
        configuration.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = configuration
        load(into: map, coordinator: context.coordinator)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        guard context.coordinator.loaded != Loaded(range: range, place: place) else { return }
        map.removeOverlays(map.overlays)
        load(into: map, coordinator: context.coordinator)
    }

    struct Loaded: Equatable {
        let range: SpeciesRange
        let place: Coordinate?
    }

    private func load(into map: MKMapView, coordinator: Coordinator) {
        coordinator.loaded = Loaded(range: range, place: place)
        let cut = range.dateLineCut(including: place.map { [$0] } ?? [])
        // One overlay per shade. MapKit only draws past 180° for an overlay
        // whose bounds start inside the world and run over its right edge;
        // a polygon lying wholly past it is skipped. Grouping a shade's
        // areas into one multipolygon gives bounds that span the date line.
        for level in SpeciesRange.Level.allCases {
            let polygons = range.polygons(level).map { Self.mkPolygon(SpeciesRange.shifted($0, cut: cut)) }
            guard !polygons.isEmpty else { continue }
            let shape = MKMultiPolygon(polygons)
            shape.title = level.rawValue
            map.addOverlay(shape, level: .aboveRoads)
        }
        let frame = Self.frame(range: range, place: place, cut: cut)
        if let place {
            let p = Self.mapPoint(SpeciesRange.shifted(place, cut: cut))
            let ring = max(frame.width, frame.height) * 0.018
            let outer = MKCircle(mapRect: MKMapRect(x: p.x - ring, y: p.y - ring, width: ring * 2, height: ring * 2))
            outer.title = "ring"
            let dot = MKCircle(mapRect: MKMapRect(x: p.x - ring * 0.3, y: p.y - ring * 0.3, width: ring * 0.6, height: ring * 0.6))
            dot.title = "dot"
            map.addOverlays([outer, dot], level: .aboveLabels)
        }
        map.setVisibleMapRect(frame, animated: false)
    }

    /// Map point for a coordinate without wrapping: longitudes past 180°
    /// land east of the world's right edge.
    static func mapPoint(_ c: Coordinate) -> MKMapPoint {
        let world = MKMapSize.world.width
        let y = MKMapPoint(CLLocationCoordinate2D(latitude: min(85, max(-85, c.latitude)), longitude: 0)).y
        return MKMapPoint(x: (c.longitude + 180) / 360 * world, y: y)
    }

    static func mkPolygon(_ polygon: RangePolygon) -> MKPolygon {
        let holes = polygon.holes.map { ring -> MKPolygon in
            let points = ring.map(mapPoint)
            return MKPolygon(points: points, count: points.count)
        }
        let outer = polygon.outer.map(mapPoint)
        return MKPolygon(points: outer, count: outer.count, interiorPolygons: holes)
    }

    /// The whole range plus the place. A range wider than about half the
    /// world gets a world-wide view centred on the dive (or on the range),
    /// so the dive is never off the edge.
    static func frame(range: SpeciesRange, place: Coordinate?, cut: Double?) -> MKMapRect {
        var points = range.allPoints.map { mapPoint(SpeciesRange.shifted($0, cut: cut)) }
        let placePoint = place.map { mapPoint(SpeciesRange.shifted($0, cut: cut)) }
        if let placePoint { points.append(placePoint) }
        guard !points.isEmpty else { return .world }
        var rect = MKMapRect.null
        for p in points { rect = rect.union(MKMapRect(origin: p, size: MKMapSize(width: 0, height: 0))) }
        let world = MKMapSize.world
        if rect.width > world.width * 200 / 360 {
            let midX = placePoint?.x ?? rect.midX
            let height = min(world.height, rect.height * 1.25)
            return MKMapRect(x: midX - world.width / 2, y: max(0, rect.midY - height / 2), width: world.width, height: height)
        }
        return rect.insetBy(dx: -rect.width * 0.12 - 50_000, dy: -rect.height * 0.12 - 50_000)
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
        var loaded: Loaded?

        func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
            if let circle = overlay as? MKCircle {
                let renderer = MKCircleRenderer(circle: circle)
                if circle.title == "dot" {
                    renderer.fillColor = .label
                } else {
                    renderer.strokeColor = .label
                    renderer.lineWidth = 2.5
                }
                return renderer
            }
            if let polygon = overlay as? MKMultiPolygon {
                let renderer = MKMultiPolygonRenderer(multiPolygon: polygon)
                let level = SpeciesRange.Level(rawValue: polygon.title ?? "") ?? .rare
                renderer.fillColor = UIColor(Color.range(level)).withAlphaComponent(0.85)
                renderer.strokeColor = nil
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }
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
        // Months are categories ("01"..."12"): bar widths need a band
        // scale, and a numeric x axis draws them zero wide (no bars).
        Chart(bars) { bar in
            BarMark(x: .value("Month", Self.key(bar.month)), y: .value("Reports", bar.count), width: .ratio(0.7))
                .foregroundStyle(by: .value("Source", bar.source))
        }
        .chartForegroundStyleScale([
            String(localized: "Sightings"): Color.reportSightings,
            String(localized: "Unconfirmed"): Color.reportUnconfirmed,
            String(localized: "Survey records"): Color.reportSurvey,
        ])
        .chartXScale(domain: (1...12).map(Self.key))
        .chartXAxis {
            AxisMarks(values: (1...12).map(Self.key)) { value in
                AxisValueLabel {
                    if let m = value.as(String.self).flatMap({ Int($0) }) {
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

    static func key(_ month: Int) -> String { String(format: "%02d", month) }

    static func letter(_ month: Int) -> String {
        let symbols = Calendar.current.veryShortMonthSymbols
        return (1...12).contains(month) ? symbols[month - 1] : ""
    }
}

extension Image {
    /// A species group's symbol: an icon in the app's asset catalog when
    /// there is one by that name (the octopus, which SF Symbols lacks),
    /// else the SF Symbol.
    init(speciesSymbol name: String) {
        if UIImage(named: name) != nil {
            self.init(name)
        } else {
            self.init(systemName: name)
        }
    }
}

/// A label whose icon is a species group's symbol.
struct SpeciesSymbolLabel: View {
    let title: String
    let symbol: String

    var body: some View {
        Label { Text(title) } icon: { Image(speciesSymbol: symbol) }
    }
}

extension SpeciesDatabase {
    /// Symbol (SF Symbol or app icon) for a species' group.
    func systemImage(for profile: SpeciesProfile?) -> String {
        category(id: profile?.category)?.systemImage ?? "fish"
    }
}

// MARK: - Previews

#Preview("Photo viewer, dark") {
    let db = SpeciesDatabase.bundled
    if let profile = db.species.first(where: { $0.photos.count > 1 }) {
        SpeciesPhotoViewer(photos: profile.photos, title: profile.commonName, selection: 0)
    }
}

#Preview("Badges") {
    VStack(alignment: .leading, spacing: 10) {
        ForEach(IUCNStatus.allCases, id: \.self) { IUCNBadge(status: $0) }
        ForEach(Likelihood.allCases, id: \.self) { LikelihoodBadge(likelihood: $0) }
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
