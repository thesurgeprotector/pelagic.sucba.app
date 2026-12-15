import SwiftUI
import MapKit
import CoreLocation
import PelagicKit

/// The globe behind the Dive Log (Serge, 2026-12-15: it replaces the Map
/// tab). Your dives, your map lists and dive sites, as chosen in Map
/// Settings. It is still while the dive list covers it and comes alive when
/// the list is pulled down: then the map settings, map type and location
/// buttons show, and the dive card at the bottom flies the globe to its dive.
/// It opens inclined and close in, on your latest dive.
struct DiveMapView: View {
    @Environment(AppEnvironment.self) private var env
    var registry: DiveSiteRegistry = .bundled
    let dives: [DiveLog]
    /// The map can be moved and tapped (the list is pulled down).
    var interactive = true
    /// The dive the card at the bottom is on.
    @Binding var focused: UUID?
    /// Room the dive list takes at the bottom, so controls stay above it.
    var bottomInset: CGFloat = 0
    let openDive: (UUID) -> Void
    let openSite: (RegistrySite) -> Void

    @State private var selected: UUID?
    @State private var satellite = true
    @State private var position: MapCameraPosition = .automatic
    @State private var showingSettings = false
    /// The camera is placed once; after that it stays where the diver left it.
    @State private var placedCamera = false
    @State private var location = LocationAccess()
    /// Bumped as the camera moves, so the still dots follow it.
    @State private var cameraTick = 0

    private var layers: MapLayers { env.preferences.mapLayers }
    /// Dive sites show only on the live globe; the still one shows your dives.
    private var sitePins: [RegistrySite] { interactive ? layers.sites(from: registry) : [] }
    private var divePins: [MapLayers.DivePin] { layers.divePins(from: dives) }

    private struct DiveAnnotation: Identifiable {
        let id: UUID
        let title: String
        let coordinate: CLLocationCoordinate2D
        let color: Color
    }

    private var diveAnnotations: [DiveAnnotation] {
        divePins.compactMap { pin in
            pin.dive.location.coordinate.map {
                DiveAnnotation(id: pin.dive.id, title: pin.dive.displayTitle ?? String(localized: "Dive"),
                               coordinate: CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude),
                               color: pin.list?.color.color ?? .teal)
            }
        }
    }

    /// The opening view (Serge, 2026-12-15): inclined, close enough to see
    /// your part of the world, looking north. Centred south of your dives so
    /// they sit in the top half, above the list; else on the Caribbean.
    /// `fullScreen`: the list is pulled down, so the globe moves down into
    /// the whole screen, a little closer (Serge, 2026-12-15).
    static func openingCamera(for dives: [DiveLog], fullScreen: Bool = false) -> MapCamera {
        let points = spots(dives.compactMap(\.location.coordinate))
        let lon = points.isEmpty ? -80 : points.map(\.longitude).reduce(0, +) / Double(points.count)
        let lat = points.isEmpty ? 22 : points.map(\.latitude).reduce(0, +) / Double(points.count)
        if fullScreen {
            return MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: max(-70, lat - 5), longitude: lon + 4),
                             distance: 12_500_000, heading: 0, pitch: 28)
        }
        return MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: max(-70, lat - 12), longitude: lon + 4),
                         distance: 14_500_000, heading: 0, pitch: 22)
    }

    /// Dive spots once each (dives within about 50 km count as one spot).
    static func spots(_ coordinates: [Coordinate]) -> [Coordinate] {
        var seen = Set<String>()
        return coordinates.filter { seen.insert("\(($0.latitude * 2).rounded())|\(($0.longitude * 2).rounded())").inserted }
    }

    var body: some View {
        MapReader { proxy in
        Map(position: $position, selection: $selected) {
            UserAnnotation()
            // Inexact sites: the mapped outline of the reef, atoll or island
            // when there is one (Serge, 2026-12-12), else a shaded circle;
            // never a pin that can land on an island.
            ForEach(sitePins.filter { !$0.pin.isExact && $0.outline == nil }) { site in
                MapCircle(center: CLLocationCoordinate2D(latitude: site.latitude, longitude: site.longitude),
                          radius: site.pin.areaRadiusMeters ?? 3_000)
                    .foregroundStyle(.orange.opacity(0.18))
                    .stroke(.orange.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round, dash: [5, 4]))
            }
            ForEach(SiteOutlineRing.rings(of: sitePins)) { ring in
                MapPolygon(coordinates: ring.coordinates)
                    .foregroundStyle(.orange.opacity(0.18))
                    .stroke(.orange.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round, dash: [5, 4]))
            }
            ForEach(sitePins) { site in
                Annotation(site.name, coordinate: CLLocationCoordinate2D(latitude: site.latitude, longitude: site.longitude), anchor: .center) {
                    SitePin(selected: selected == site.id, exact: site.pin.isExact)
                }
                .annotationTitles(.hidden)
                .tag(site.id)
            }
            if interactive {
                ForEach(diveAnnotations) { pin in
                    Annotation(pin.title, coordinate: pin.coordinate, anchor: .bottom) {
                        DivePin(selected: selected == pin.id, color: pin.color)
                    }
                    .tag(pin.id)
                }
            }
        }
        // The still globe is pure imagery: no labels on top of the dive dots.
        .mapStyle(!interactive ? .imagery(elevation: .realistic) : satellite ? .hybrid(elevation: .realistic) : .standard(elevation: .realistic))
        .mapControls {}
        // Still globe: one round dot per spot, drawn over the map rather than
        // as MapKit annotations, which a still map sometimes leaves out.
        .onMapCameraChange(frequency: .continuous) { cameraTick &+= 1 }
        .overlay {
            if !interactive {
                StillDots(points: Self.spots(divePins.compactMap(\.dive.location.coordinate)), proxy: proxy, tick: cameraTick)
                    .allowsHitTesting(false)
            }
        }
        }
        // The globe runs up under the bar; the buttons stay below it.
        .ignoresSafeArea(edges: .top)
        .onAppear { placeCameraOnce() }
        .overlay(alignment: .topTrailing) {
            if interactive {
                VStack(spacing: 14) {
                    Button("Map Settings", systemImage: "square.3.layers.3d") { showingSettings = true }
                    Divider().frame(width: 24)
                    Button(satellite ? "Map" : "Satellite", systemImage: satellite ? "map" : "globe.americas") { satellite.toggle() }
                    Divider().frame(width: 24)
                    Button("Current Location", systemImage: location.isDenied ? "location.slash" : "location") { goToCurrentLocation() }
                }
                .labelStyle(.iconOnly)
                .font(.title3)
                .buttonStyle(.plain)
                .padding(12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding()
                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .topTrailing)))
            }
        }
        .overlay(alignment: .bottom) {
            if interactive, let id = selected, let site = sitePins.first(where: { $0.id == id }) {
                SelectedSiteBar(site: site) { openSite(site) }
                    .padding()
                    .padding(.bottom, bottomInset)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: selected)
        .animation(.snappy, value: interactive)
        // The globe only flies while it is live (list pulled down); the
        // still globe keeps the wide, inclined opening view.
        .onChange(of: focused) { _, id in if interactive { fly(to: id) } }
        .onChange(of: interactive) { _, live in
            if live {
                // Pulled down: the globe glides into the full screen; the
                // dive cards fly it to a dive once swiped.
                withAnimation(.easeInOut(duration: 0.9)) { position = .camera(Self.openingCamera(for: dives, fullScreen: true)) }
            } else {
                selected = nil
                withAnimation(.easeInOut(duration: 1.0)) { position = .camera(Self.openingCamera(for: dives)) }
            }
        }
        .onChange(of: selected) { _, id in
            if let id, divePins.contains(where: { $0.dive.id == id }), focused != id { focused = id }
        }
        .sheet(isPresented: $showingSettings) { MapSettingsView(registry: registry) }
        .alert("Location is off", isPresented: $location.showDeniedAlert) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("To see where you are on the map, allow location access in Settings.")
        }
    }

    /// Flies to a dive, inclined, closer than the opening view.
    private func fly(to id: UUID?) {
        guard let id, let dive = dives.first(where: { $0.id == id }), let c = dive.location.coordinate else { return }
        if interactive, selected != id { selected = id }
        withAnimation(.easeInOut(duration: 1.4)) {
            position = .camera(MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: c.latitude - 0.6, longitude: c.longitude),
                                         distance: 450_000, heading: 0, pitch: 50))
        }
    }

    private func goToCurrentLocation() {
        location.request {
            withAnimation { position = .userLocation(fallback: position) }
        }
    }

    private func placeCameraOnce() {
        guard !placedCamera else { return }
        placedCamera = true
        position = .camera(Self.openingCamera(for: dives))
    }
}

/// The still globe's dive dots, placed where the map draws each spot.
private struct StillDots: View {
    let points: [Coordinate]
    let proxy: MapProxy
    /// Changes with the camera; read so the dots redraw as it moves.
    let tick: Int

    var body: some View {
        let _ = tick
        ZStack(alignment: .topLeading) {
            ForEach(Array(points.enumerated()), id: \.offset) { _, c in
                if let p = proxy.convert(CLLocationCoordinate2D(latitude: c.latitude, longitude: c.longitude), to: .local) {
                    Circle().fill(.orange).frame(width: 12, height: 12)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .shadow(color: .black.opacity(0.4), radius: 2)
                        .position(p)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Asks for "while using" location the first time the diver taps the
/// location button, and remembers a refusal so the button can explain it.
@MainActor
@Observable
final class LocationAccess {
    private let manager = CLLocationManager()
    var showDeniedAlert = false

    var isDenied: Bool {
        let status = manager.authorizationStatus
        return status == .denied || status == .restricted
    }

    /// Runs `then` when location can be used (asking first if needed).
    func request(then: @escaping () -> Void) {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
            then() // The map follows once the diver allows it.
        case .denied, .restricted:
            showDeniedAlert = true
        default:
            then()
        }
    }
}

extension MapListColor {
    var color: Color {
        switch self {
        case .purple: .purple
        case .pink: .pink
        case .red: .red
        case .yellow: .yellow
        case .green: .green
        case .blue: .blue
        case .indigo: .indigo
        }
    }

    var title: String {
        switch self {
        case .purple: String(localized: "Purple")
        case .pink: String(localized: "Pink")
        case .red: String(localized: "Red")
        case .yellow: String(localized: "Yellow")
        case .green: String(localized: "Green")
        case .blue: String(localized: "Blue")
        case .indigo: String(localized: "Indigo")
        }
    }
}

/// A dive pin that always draws, whatever the zoom. Teal for My Dives,
/// the list's color for a dive shown by a map list.
private struct DivePin: View {
    let selected: Bool
    var color: Color = .teal

    var body: some View {
        Image(systemName: "fish.fill")
            .resizable()
            .scaledToFit()
            .frame(width: selected ? 22 : 16, height: selected ? 22 : 16)
            .foregroundStyle(.white)
            .accessibilityLabel(Text("Dive"))
            .frame(width: selected ? 38 : 28, height: selected ? 38 : 28)
            .background(color, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2))
            .shadow(radius: 3)
            .animation(.snappy, value: selected)
    }
}

/// One ring of a site's outline, identifiable for `ForEach` in map content.
struct SiteOutlineRing: Identifiable {
    let id: String
    let coordinates: [CLLocationCoordinate2D]

    static func rings(of sites: [RegistrySite]) -> [SiteOutlineRing] {
        sites.flatMap { site in
            (site.outline ?? []).enumerated().map { index, ring in
                SiteOutlineRing(id: "\(site.id)-\(index)",
                                coordinates: ring.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) })
            }
        }
    }
}

/// A registry site: smaller than a dive pin, so your own dives stand out.
/// An inexact site is a hollow marker in the middle of its shaded area.
private struct SitePin: View {
    let selected: Bool
    var exact = true

    var body: some View {
        Image(systemName: "water.waves")
            .font(.system(size: selected ? 13 : 9, weight: .bold))
            .foregroundStyle(exact ? Color.white : Color.orange)
            .accessibilityLabel(exact ? Text("Dive site") : Text("Dive site, exact spot not published"))
            .frame(width: selected ? 30 : 20, height: selected ? 30 : 20)
            .background(exact ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.regularMaterial), in: Circle())
            .overlay(Circle().stroke(exact ? Color.white : Color.orange, lineWidth: 1.5))
            .shadow(radius: 2)
            .animation(.snappy, value: selected)
    }
}

/// The card at the bottom of the map for a tapped dive site.
private struct SelectedSiteBar: View {
    let site: RegistrySite
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(site.name).font(.headline)
                    Text("\(Countries.flag(for: site.countryCode)) \(site.placeDescription())").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .padding(14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// The card at the bottom of the map for the tapped dive.
private struct SelectedDiveBar: View {
    @Environment(\.dateTimePreferences) private var dateTime
    let dive: DiveLog
    var list: MapList? = nil
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(dive.displayTitle ?? String(localized: "Untitled dive")).font(.headline)
                    HStack(spacing: 6) {
                        Text(dateTime.date(dive.startTime, timeZone: dive.timeZone))
                        if let list {
                            Text(verbatim: "·")
                            Label(list.name, systemImage: "circle.fill").labelStyle(ListTagLabelStyle(color: list.color.color))
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .padding(14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// One dive card at a time, scrolled vertically (Serge, 2026-12-15).
struct DiveCardPager: View {
    @Environment(\.dateTimePreferences) private var dateTime
    @Environment(AppEnvironment.self) private var env
    let dives: [DiveLog]
    @Binding var focused: UUID?
    let open: (UUID) -> Void
    static let height: CGFloat = 84

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 0) {
                ForEach(dives) { dive in
                    Button { open(dive.id) } label: { card(dive) }
                        .buttonStyle(.plain)
                        .frame(height: Self.height)
                        .id(dive.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $focused)
        .frame(height: Self.height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(alignment: .trailing) {
            if let index = dives.firstIndex(where: { $0.id == (focused ?? dives.first?.id) }) {
                Text("\(index + 1)/\(dives.count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 12)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 8)
            }
        }
        .sensoryFeedback(.selection, trigger: focused)
    }

    private func card(_ dive: DiveLog) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(dive.displayTitle ?? String(localized: "Untitled dive")).font(.headline).lineLimit(1)
                if let place = dive.listLocation {
                    Text("\(dive.location.resolvedCountry()?.flag ?? "") \(place)").font(.subheadline).lineLimit(1)
                }
                HStack(spacing: 6) {
                    Text(dateTime.date(dive.startTime, timeZone: dive.timeZone))
                    if let depth = dive.details.maxDepthMeters { Text(verbatim: "·"); Text(Formatting.measure(depth, .length, env.preferences.units)) }
                    if let duration = dive.details.durationSeconds { Text(verbatim: "·"); Text(Formatting.duration(duration)) }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// A small colored dot before a list's name.
struct ListTagLabelStyle: LabelStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.font(.system(size: 7)).foregroundStyle(color)
            configuration.title
        }
    }
}

#Preview("Globe, live") {
    DiveMapView(dives: SampleDives.all, focused: .constant(nil), openDive: { _ in }, openSite: { _ in })
        .environment(AppEnvironment.preview())
}

#Preview("Globe, still, dark") {
    DiveMapView(dives: [], interactive: false, focused: .constant(nil), openDive: { _ in }, openSite: { _ in })
        .environment(AppEnvironment.preview(dives: []))
        .preferredColorScheme(.dark)
}
