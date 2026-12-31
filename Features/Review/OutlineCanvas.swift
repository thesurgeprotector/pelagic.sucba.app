import SwiftUI
import MapKit
import PelagicKit

/// The map under the outline editor. The shape is map content; its points
/// are drawn on top so they can be dragged while the map still pans and
/// zooms around them.
struct OutlineCanvas: View {
    let site: RegistrySite
    @Binding var edit: OutlineEdit
    let tool: OutlineEditorView.Tool
    @Binding var tapped: [Coordinate]
    @Binding var selected: OutlineShape.PointID?
    let satellite: Bool
    /// A freehand line, and how far a point may be off to be dropped.
    let finishedStroke: ([Coordinate], Double) -> Void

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
            Map(initialPosition: .region(openingRegion), interactionModes: [.pan, .zoom]) { content }
                .mapStyle(satellite ? .hybrid(elevation: .flat) : .standard(elevation: .flat))
                .mapControls { MapScaleView() }
                .onMapCameraChange(frequency: .continuous) { region = $0.region }
                .onTapGesture(coordinateSpace: .named(Self.space)) { tap($0, map) }
                .overlay { if tool == .adjust { handles(map) } }
                .overlay { if tool == .draw { drawing(map) } }
                .coordinateSpace(.named(Self.space))
                // Last, so the map, the points and the coordinate space all
                // fill the same frame. The map draws under the top bar either
                // way; without this the points sat a bar's height off it.
                .ignoresSafeArea(edges: .top)
        }
    }

    // MARK: Map content

    @MapContentBuilder
    private var content: some MapContent {
        if edit.isChanged {
            // What the app shows now, faint, to compare with.
            ForEach(rings(edit.original, "old")) { ring in
                MapPolygon(coordinates: ring.coordinates)
                    .foregroundStyle(.clear)
                    .stroke(.white.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
            }
        }
        if edit.shape.isEmpty, let radius = site.pin.areaRadiusMeters {
            MapCircle(center: site.coordinate.location, radius: radius)
                .foregroundStyle(.orange.opacity(0.1))
                .stroke(.orange.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
        }
        ForEach(rings(edit.shape, "new")) { ring in
            MapPolygon(coordinates: ring.coordinates)
                .foregroundStyle(.orange.opacity(0.2))
                .stroke(.orange, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
        if tapped.count > 1 {
            MapPolyline(coordinates: tapped.map(\.location)).stroke(.yellow, lineWidth: 2.5)
        }
        ForEach(Array(tapped.enumerated()), id: \.offset) { _, point in
            Annotation("Corner", coordinate: point.location, anchor: .center) { OutlineDot(color: .yellow) }.annotationTitles(.hidden)
        }
        Annotation(site.name, coordinate: site.coordinate.location, anchor: .center) {
            GlowDot(color: .orange, size: 7).allowsHitTesting(false)
        }
        .annotationTitles(.hidden)
    }

    private func rings(_ shape: OutlineShape, _ prefix: String) -> [SiteOutlineRing] {
        shape.rings.enumerated().map { SiteOutlineRing(id: "\(prefix)-\($0.offset)", coordinates: $0.element.map(\.location)) }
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
        case .tap: if let c = map.convert(point, from: .named(Self.space)) { tapped.append(Coordinate(c)) }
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
