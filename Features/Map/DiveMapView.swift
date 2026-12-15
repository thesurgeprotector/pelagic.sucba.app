import SwiftUI
import MapKit
import CoreLocation
import PelagicKit

/// The full-screen globe, opened by tapping the globe on the Dive Log
/// (Serge, 2026-12-15: it replaces the Map tab). Your dives, your map lists
/// and dive sites, as chosen in Map Settings (gear at the top left). One dive
/// card sits at the top, newest first; scroll it up or down, one dive at a
/// time, and the globe flies to that dive (vertical only, no sideways
/// carousel). Tap a pin to bring up its dive or site, tap a card to open it.
struct DiveMapView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    var registry: DiveSiteRegistry = .bundled
    /// The dive card the pager is on.
    @State private var focused: UUID?
    @State private var dives: [DiveLog]?
    @State private var loadError: String?
    @State private var selected: UUID?
    @State private var path = NavigationPath()
    @State private var satellite = true
    @State private var position: MapCameraPosition = .automatic
    @State private var showingSettings = false
    /// The camera is placed once; coming back from a site or dive page,
    /// or switching tabs, leaves it where the diver left it.
    @State private var placedCamera = false
    @State private var location = LocationAccess()

    private var layers: MapLayers { env.preferences.mapLayers }
    private var sitePins: [RegistrySite] { layers.sites(from: registry) }
    private var divePins: [MapLayers.DivePin] { layers.divePins(from: dives ?? []) }

    private struct DiveAnnotation: Identifiable {
        let id: UUID
        let title: String
        let coordinate: CLLocationCoordinate2D
        let color: Color
    }

    /// Dives for the card pager: those on the map, newest first.
    private var cardDives: [DiveLog] {
        divePins.map(\.dive).sorted { $0.startTime > $1.startTime }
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

    var body: some View {
        NavigationStack(path: $path) {
            content
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: UUID.self) { DiveDetailView(diveID: $0) }
                .navigationDestination(for: RegistrySite.self) { DiveSiteDetailView(site: $0, registry: registry) }
        }
        .sheet(isPresented: $showingSettings) { MapSettingsView(registry: registry) }
        .task(id: env.dives.revision) { reload() }
    }

    @ViewBuilder
    private var content: some View {
        if let loadError {
            ContentUnavailableView {
                Label("Couldn't load your dives", systemImage: "exclamationmark.triangle")
            } description: {
                Text(loadError)
            } actions: {
                Button("Try Again") { reload() }
            }
        } else if dives == nil {
            ProgressView()
        } else {
            map
        }
    }

    private var map: some View {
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
            ForEach(diveAnnotations) { pin in
                Annotation(pin.title, coordinate: pin.coordinate, anchor: .bottom) {
                    DivePin(selected: selected == pin.id, color: pin.color)
                }
                .tag(pin.id)
            }
        }
        .mapStyle(satellite ? .hybrid(elevation: .realistic) : .standard)
        .onAppear { placeCameraOnce() }
        .onMapCameraChange(frequency: .onEnd) { context in
            let camera = context.camera
            let viewport = MapViewport(latitude: camera.centerCoordinate.latitude, longitude: camera.centerCoordinate.longitude,
                                       distanceMeters: camera.distance, heading: camera.heading, pitch: camera.pitch)
            if viewport.isValid { env.preferences.mapViewport = viewport }
        }
        .mapControls {
            MapCompass()
            MapScaleView()
        }
        .safeAreaInset(edge: .top) {
            VStack(spacing: 10) {
                HStack {
                    Button { showingSettings = true } label: {
                        Image(systemName: "gearshape")
                            .font(.title3)
                            .frame(width: 44, height: 44)
                            .background(.regularMaterial, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Map Settings"))
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.title3.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .background(.regularMaterial, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Close"))
                }
                if !cardDives.isEmpty {
                    DiveCardPager(dives: cardDives, focused: $focused) { path.append($0) }
                }
                HStack {
                    Spacer()
                    VStack(spacing: 14) {
                        Button(satellite ? "Map" : "Satellite", systemImage: satellite ? "map" : "globe.americas") { satellite.toggle() }
                        Divider().frame(width: 24)
                        Button("Current Location", systemImage: location.isDenied ? "location.slash" : "location") { goToCurrentLocation() }
                    }
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .buttonStyle(.plain)
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .padding(.horizontal)
        }
        .onChange(of: focused) { _, id in
            guard let id, let dive = cardDives.first(where: { $0.id == id }), let c = dive.location.coordinate else { return }
            if selected != id { selected = id }
            withAnimation(.easeInOut(duration: 1.2)) {
                position = .camera(MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: c.latitude, longitude: c.longitude),
                                             distance: 400_000, heading: 0, pitch: 0))
            }
        }
        .onChange(of: selected) { _, id in
            if let id, cardDives.contains(where: { $0.id == id }), focused != id { focused = id }
        }
        .overlay {
            if divePins.isEmpty && sitePins.isEmpty {
                ContentUnavailableView {
                    Label("Nothing on the map", systemImage: "mappin.slash")
                } description: {
                    Text("Turn on My Dives or Dive Sites in Map Settings, or add a map pin to a dive.")
                } actions: {
                    Button("Map Settings") { showingSettings = true }
                }
                .padding()
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(40)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let id = selected, !cardDives.contains(where: { $0.id == id }), let pin = divePins.first(where: { $0.dive.id == id }) {
                SelectedDiveBar(dive: pin.dive, list: pin.list) { path.append(pin.dive.id) }
                    .padding()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if let id = selected, let site = sitePins.first(where: { $0.id == id }) {
                SelectedSiteBar(site: site) { path.append(site) }
                    .padding()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: selected)
        .alert("Location is off", isPresented: $location.showDeniedAlert) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("To see where you are on the map, allow location access in Settings.")
        }
    }

    private func goToCurrentLocation() {
        location.request {
            withAnimation { position = .userLocation(fallback: position) }
        }
    }

    /// First appearance only: reopen where the diver last left the map,
    /// or frame their dives the very first time.
    private func placeCameraOnce() {
        guard !placedCamera else { return }
        placedCamera = true
        if let saved = env.preferences.mapViewport, saved.isValid {
            position = .camera(MapCamera(
                centerCoordinate: CLLocationCoordinate2D(latitude: saved.latitude, longitude: saved.longitude),
                distance: saved.distanceMeters, heading: saved.heading, pitch: saved.pitch))
        } else {
            fitDives()
        }
    }

    /// Frames every dive pin with room around them (at least ~0.4° across).
    /// With no dive pins, shows the whole world.
    private func fitDives() {
        let coordinates = divePins.compactMap(\.dive.location.coordinate)
        guard let first = coordinates.first else {
            withAnimation { position = .automatic }
            return
        }
        var minLat = first.latitude, maxLat = first.latitude, minLon = first.longitude, maxLon = first.longitude
        for c in coordinates {
            minLat = min(minLat, c.latitude); maxLat = max(maxLat, c.latitude)
            minLon = min(minLon, c.longitude); maxLon = max(maxLon, c.longitude)
        }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        let span = MKCoordinateSpan(latitudeDelta: min(170, max(0.4, (maxLat - minLat) * 1.8)), longitudeDelta: min(360, max(0.4, (maxLon - minLon) * 1.8)))
        withAnimation { position = .region(MKCoordinateRegion(center: center, span: span)) }
    }

    private func reload() {
        do {
            dives = try env.dives.allDives()
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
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
private struct DiveCardPager: View {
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
        .onAppear { if focused == nil { focused = dives.first?.id } }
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

#Preview("Map") {
    DiveMapView().environment(AppEnvironment.preview())
}

#Preview("Map, no dives, dark") {
    DiveMapView().environment(AppEnvironment.preview(dives: [])).preferredColorScheme(.dark)
}

#Preview("Map, nothing shown") {
    DiveMapView(registry: DiveSiteRegistry(sites: [])).environment(AppEnvironment.preview(dives: []))
}
