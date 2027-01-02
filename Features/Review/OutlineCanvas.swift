import SwiftUI
import MapKit
import PelagicKit

/// The map under the outline editor. Everything that changes while editing is
/// drawn on top of the map, not as map content: MapKit left new shapes
/// undrawn until the map was moved (Mac test, 2026-12-31).
struct OutlineCanvas: View {
    let site: RegistrySite
    @Binding var edit: OutlineEdit
    let tool: OutlineEditorView.Tool
    @Binding var tapped: [Coordinate]
    @Binding var selected: OutlineShape.PointID?
    let satellite: Bool
    /// A freehand line, and how far a point may be off to be dropped.
    let finishedStroke: ([Coordinate], Double) -> Void

    @State private var position = MapCameraPosition.automatic
    @State private var camera: MapCamera?
    @State private var region: MKCoordinateRegion?
    @State private var stroke: [CGPoint] = []
    @State private var drag: Drag?

    private struct Drag: Equatable {
        /// The corner being moved.
        var point: OutlineShape.PointID
        /// The handle the finger is on: a corner, or the dot after one.
        var handle: Handle
        /// Where the point was on screen when the drag began.
        var from: CGPoint
    }

    private enum Handle: Hashable {
        case corner(OutlineShape.PointID)
        case middle(OutlineShape.PointID)
    }

    private struct Placed: Identifiable {
        let id: Handle
        let at: CGPoint
    }

    private static let space = "outline"
    /// More handles than this at once would be a smear: zoom in first.
    private static let mostHandles = 70

    var body: some View {
        MapReader { map in
            Map(position: $position, interactionModes: [.pan, .zoom]) { content }
                .mapStyle(satellite ? .hybrid(elevation: .flat) : .standard(elevation: .flat))
                .mapControls { MapScaleView() }
                .onMapCameraChange(frequency: .continuous) { region = $0.region; camera = $0.camera }
                // Alongside the map's own double-tap zoom, which otherwise
                // swallowed every second corner tapped quickly.
                .simultaneousGesture(SpatialTapGesture(coordinateSpace: .named(Self.space)).onEnded { tap($0.location, map) })
                .overlay { shapes(map).allowsHitTesting(false) }
                .overlay { if tool == .adjust { handles(map) } }
                .overlay { if tool == .draw { drawing(map) } }
                .coordinateSpace(.named(Self.space))
                // Last, so the map, the points and the coordinate space all
                // fill the same frame. The map draws under the top bar either
                // way; without this the points sat a bar's height off it.
                .ignoresSafeArea(edges: .top)
        }
        .onAppear { position = .region(openingRegion) }
        // MapKit keeps the old style until the camera moves, so move it a hair.
        .task(id: satellite) {
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled, var nudged = camera else { return }
            nudged.distance *= 1.001
            position = .camera(nudged)
        }
    }

    // MARK: Map content

    @MapContentBuilder
    private var content: some MapContent {
        if edit.original.isEmpty, let radius = site.pin.areaRadiusMeters {
            MapCircle(center: site.coordinate.location, radius: radius)
                .foregroundStyle(.orange.opacity(0.1))
                .stroke(.orange.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
        }
        Annotation(site.name, coordinate: site.coordinate.location, anchor: .center) {
            GlowDot(color: .orange, size: 7).allowsHitTesting(false)
        }
        .annotationTitles(.hidden)
    }

    // MARK: Shapes

    private func shapes(_ map: MapProxy) -> some View {
        // Read here so the shapes follow the map as it moves.
        let ready = region != nil
        let rings = ready ? edit.shape.rings.map { onScreen($0, map) } : []
        let old = ready && edit.isChanged ? edit.original.rings.map { onScreen($0, map) } : []
        let corners = ready ? onScreen(tapped, map) : []
        return Canvas { context, _ in
            // What the app shows now, faint, to compare with.
            for ring in old {
                context.stroke(Self.path(ring, closed: true), with: .color(.white.opacity(0.7)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
            }
            for ring in rings {
                let path = Self.path(ring, closed: true)
                context.fill(path, with: .color(.orange.opacity(0.2)), style: FillStyle(eoFill: true))
                context.stroke(path, with: .color(.orange), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            context.stroke(Self.path(corners, closed: false), with: .color(.yellow), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            for corner in corners {
                let dot = Path(ellipseIn: CGRect(x: corner.x - 7, y: corner.y - 7, width: 14, height: 14))
                context.fill(dot, with: .color(.white))
                context.stroke(dot, with: .color(.yellow), lineWidth: 2.5)
            }
        }
        .accessibilityHidden(true)
    }

    private func onScreen(_ line: [Coordinate], _ map: MapProxy) -> [CGPoint] {
        line.compactMap { map.convert($0.location, to: .named(Self.space)) }
    }

    private static func path(_ points: [CGPoint], closed: Bool) -> Path {
        Path { path in
            path.addLines(points)
            if closed, points.count > 2 { path.closeSubpath() }
        }
    }

    private var openingRegion: MKCoordinateRegion {
        if let bounds = site.outlineBounds {
            let sw = bounds.southWest, ne = bounds.northEast
            return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: (sw.latitude + ne.latitude) / 2, longitude: (sw.longitude + ne.longitude) / 2),
                                      span: MKCoordinateSpan(latitudeDelta: max(0.004, (ne.latitude - sw.latitude) * 2),
                                                             longitudeDelta: max(0.004, (ne.longitude - sw.longitude) * 1.4)))
        }
        let across = (site.pin.areaRadiusMeters ?? 1_000) * 3
        return MKCoordinateRegion(center: site.coordinate.location, latitudinalMeters: across, longitudinalMeters: across)
    }

    // MARK: Tap Points

    private func tap(_ point: CGPoint, _ map: MapProxy) {
        switch tool {
        case .tap:
            // A double tap is one corner (and zooms the map).
            if let last = tapped.last, let at = map.convert(last.location, to: .named(Self.space)), hypot(at.x - point.x, at.y - point.y) < 12 { return }
            if let c = map.convert(point, from: .named(Self.space)) { tapped.append(Coordinate(c)) }
        case .adjust: selected = nil
        case .draw: break
        }
    }

    // MARK: Adjust

    private func handles(_ map: MapProxy) -> some View {
        ZStack {
            ForEach(placedHandles(map)) { placed in
                Group {
                    switch placed.id {
                    case .corner(let id): OutlineDot(color: .orange, selected: selected == id || drag?.point == id)
                    case .middle: OutlineDot(color: .orange, small: true)
                    }
                }
                .onTapGesture { if case .corner(let id) = placed.id { selected = selected == id ? nil : id } }
                .gesture(move(placed, map))
                .position(placed.at)
            }
        }
    }

    /// The handles on screen, or none when there are too many to grab.
    private func placedHandles(_ map: MapProxy) -> [Placed] {
        guard let region else { return [] }
        var corners: [(id: OutlineShape.PointID, next: Coordinate, at: CGPoint)] = []
        for (r, ring) in edit.shape.rings.enumerated() {
            for (i, point) in ring.enumerated() where region.contains(point) {
                guard let at = map.convert(point.location, to: .named(Self.space)) else { continue }
                corners.append((.init(ring: r, index: i), ring[(i + 1) % ring.count], at))
                if corners.count > Self.mostHandles, drag == nil { return [] }
            }
        }
        // While a middle dot is dragged only that dot stays, so the view
        // under the finger is never replaced.
        if case .middle(let after)? = drag?.handle {
            guard let corner = corners.first(where: { $0.id == drag?.point }) else { return [] }
            return corners.filter { $0.id != corner.id }.map { Placed(id: .corner($0.id), at: $0.at) } + [Placed(id: .middle(after), at: corner.at)]
        }
        let middles: [Placed] = drag != nil ? [] : corners.compactMap { corner in
            guard let next = map.convert(corner.next.location, to: .named(Self.space)), hypot(next.x - corner.at.x, next.y - corner.at.y) > 56 else { return nil }
            return Placed(id: .middle(corner.id), at: CGPoint(x: (corner.at.x + next.x) / 2, y: (corner.at.y + next.y) / 2))
        }
        return middles + corners.map { Placed(id: .corner($0.id), at: $0.at) }
    }

    private func move(_ placed: Placed, _ map: MapProxy) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.space))
            .onChanged { value in
                if drag == nil {
                    edit.begin()
                    switch placed.id {
                    case .corner(let id):
                        drag = Drag(point: id, handle: placed.id, from: placed.at)
                    case .middle(let after):
                        guard let here = map.convert(placed.at, from: .named(Self.space)) else { return }
                        var added: OutlineShape.PointID?
                        edit.adjust { added = $0.insert(Coordinate(here), after: after) }
                        guard let added else { return }
                        drag = Drag(point: added, handle: placed.id, from: placed.at)
                    }
                    selected = nil
                }
                guard let drag else { return }
                let to = CGPoint(x: drag.from.x + value.translation.width, y: drag.from.y + value.translation.height)
                if let c = map.convert(to, from: .named(Self.space)) { edit.adjust { $0.move(drag.point, to: Coordinate(c)) } }
            }
            .onEnded { _ in drag = nil }
    }

    // MARK: Draw

    private func drawing(_ map: MapProxy) -> some View {
        Path { path in path.addLines(stroke) }
            .stroke(.yellow, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .onChanged { value in
                        if let last = stroke.last, hypot(value.location.x - last.x, value.location.y - last.y) < 3 { return }
                        stroke.append(value.location)
                    }
                    .onEnded { _ in finishStroke(map) }
            )
            .accessibilityLabel(Text("Drawing area"))
    }

    private func finishStroke(_ map: MapProxy) {
        let line = stroke.compactMap { map.convert($0, from: .named(Self.space)).map(Coordinate.init) }
        let start = stroke.first
        stroke = []
        // About 3 points on screen, whatever the zoom.
        guard let start, line.count > 2,
              let a = map.convert(start, from: .named(Self.space)),
              let b = map.convert(CGPoint(x: start.x + 30, y: start.y), from: .named(Self.space)) else { return }
        finishedStroke(line, DiveSites.distanceMeters(Coordinate(a), Coordinate(b)) / 10)
    }
}

/// A corner (or, small, a spot to add one), with room around it for a finger.
private struct OutlineDot: View {
    let color: Color
    var selected = false
    var small = false

    var body: some View {
        Circle()
            .fill(selected ? AnyShapeStyle(color) : AnyShapeStyle(.white.opacity(small ? 0.75 : 1)))
            .overlay(Circle().stroke(selected ? .white : color, lineWidth: small ? 1.5 : 2.5))
            .frame(width: small ? 9 : selected ? 20 : 15, height: small ? 9 : selected ? 20 : 15)
            .shadow(radius: 1)
            .frame(width: small ? 28 : 34, height: small ? 28 : 34)
            .contentShape(Circle())
    }
}

private extension Coordinate {
    var location: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
    init(_ c: CLLocationCoordinate2D) { self.init(latitude: c.latitude, longitude: c.longitude) }
}

private extension MKCoordinateRegion {
    func contains(_ c: Coordinate) -> Bool {
        abs(c.latitude - center.latitude) <= span.latitudeDelta / 2
            && abs(remainder(c.longitude - center.longitude, 360)) <= span.longitudeDelta / 2
    }
}
