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
    private var registry: DiveSiteRegistry { env.sites.registry }
    let dives: [DiveLog]
    /// The map can be moved and tapped (the list is pulled down).
    var interactive = true
    /// No dive list over the map, so it opens centred on the whole screen.
    var opensFullScreen = false
    /// The dive the card at the bottom is on.
    @Binding var focused: UUID?
    /// The tab bar's height, so the site card stays above it.
    var bottomInset: CGFloat = 0
    /// The status bar's height, when the map is laid out under it.
    var topInset: CGFloat = 0
    let openDive: (UUID) -> Void
    let openSite: (RegistrySite) -> Void
    /// Opens the Dive Log settings from the gear in the top-left corner.
    var openSettings: (() -> Void)? = nil
    /// A dive site was tapped or the search opened (true), or both let go
    /// (false), so the Dive Log can slide away meanwhile (Serge, 2026-12-19).
    var siteSelectionChanged: (Bool) -> Void = { _ in }
    /// The search bar opened (true) or closed (false).
    var searchChanged: (Bool) -> Void = { _ in }

    @State private var selected: UUID?
    /// Satellite (true, the default) or the plain map.
    @State private var satellite: Bool?
    @State private var position: MapCameraPosition = .automatic
    @State private var showingSettings = false
    /// The dive site search bar is open over the map (Serge, 2026-12-30).
    @State private var searching = false
    /// The site last picked in the search, drawn even if its list is off.
    @State private var foundSite: UUID?
    /// The camera is placed once; after that it stays where the diver left it.
    @State private var placedCamera = false

    private var layers: MapLayers { env.preferences.mapLayers }
    /// Dive sites show only on the live globe; the still one shows your dives.
    /// Always drawn, so coming down from full screen adds nothing.
    private var pins: SitePinCache.Pins { SitePinCache.shared.pins(layers, registry, found: foundSite) }
    private var sitePins: [RegistrySite] { pins.all }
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
                               color: GlowColor.color(for: pin.kind()))
            }
        }
    }

    /// The opening view (Serge, 2026-12-15): inclined, looking north, on
    /// the start chosen in Map Settings (Serge, 2026-12-18: the latest dive
    /// by default, or a continent or ocean). Aimed south of the target so it
    /// sits in the top half, above the list. `fullScreen`: the list is pulled
    /// down, so the globe moves down into the whole screen, a little closer.
    static func openingCamera(for dives: [DiveLog], start: GlobeStart = .latestDive, fullScreen: Bool = false) -> MapCamera {
        let target = start.target(dives: dives)
        let lat = target.latitude, lon = target.longitude
        let far = 1.0
        if fullScreen {
            return MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: max(-70, lat - 5), longitude: lon),
                             distance: 12_500_000 * far, heading: 0, pitch: 28)
        }
        return MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: max(-70, lat - 12), longitude: lon),
                         distance: 14_500_000 * far, heading: 0, pitch: 22)
    }

    /// Dive spots once each (dives within about 50 km count as one spot).
    static func spots(_ coordinates: [Coordinate]) -> [Coordinate] {
        var seen = Set<String>()
        return coordinates.filter { seen.insert("\(($0.latitude * 2).rounded())|\(($0.longitude * 2).rounded())").inserted }
    }

    var body: some View {
        Map(position: $position, selection: $selected) {
            UserAnnotation()
            // Inexact sites: the mapped outline of the reef, atoll or island
            // when there is one (Serge, 2026-12-12), else a shaded circle;
            // never a pin that can land on an island.
            ForEach(pins.circles) { site in
                MapCircle(center: CLLocationCoordinate2D(latitude: site.latitude, longitude: site.longitude),
                          radius: site.pin.areaRadiusMeters ?? 3_000)
                    .foregroundStyle(.orange.opacity(0.18))
                    .stroke(.orange.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round, dash: [5, 4]))
            }
            ForEach(pins.rings) { ring in
                MapPolygon(coordinates: ring.coordinates)
                    .foregroundStyle(.orange.opacity(0.18))
                    .stroke(.orange.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round, dash: [5, 4]))
            }
            ForEach(sitePins) { site in
                Annotation(site.name, coordinate: CLLocationCoordinate2D(latitude: site.latitude, longitude: site.longitude), anchor: .center) {
                    GlowDot(color: GlowColor.siteList, selected: selected == site.id, size: 7)
                        .accessibilityLabel(site.pin.isExact ? Text("Dive site") : Text("Dive site, exact spot not published"))
                }
                .annotationTitles(.hidden)
                .tag(site.id)
            }
            // Glowing dots, no icons (Serge, 2026-12-18): logbook dives
            // green, map lists their colour, planned dives blue.
            ForEach(diveAnnotations) { pin in
                Annotation(pin.title, coordinate: pin.coordinate, anchor: .center) {
                    GlowDot(color: pin.color, selected: selected == pin.id)
                        .accessibilityLabel(Text(pin.title))
                }
                .annotationTitles(.hidden)
                .tag(pin.id)
            }
        }
        // The still globe is pure imagery: no labels on top of the dive dots.
        // Day (default): the plain map, lit everywhere. Night: satellite
        // imagery, which MapKit lights with the real day and night.
        .mapStyle(style)
        .mapControls {}
        // The globe runs up under the bar; the buttons stay below it.
        .ignoresSafeArea(edges: .top)
        .onAppear { placeCameraOnce() }
        .overlay(alignment: .topTrailing) {
            if interactive, !searching {
                VStack(spacing: 14) {
                    Button("Map Settings", systemImage: "square.3.layers.3d") { showingSettings = true }
                    Divider().frame(width: 24)
                    Button(isSatellite ? "Map" : "Satellite", systemImage: isSatellite ? "map" : "globe.americas") { satellite = !isSatellite }
                }
                .labelStyle(.iconOnly)
                .font(.title3)
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 16)
                // A rounded pill in Liquid Glass (Serge, 2026-12-19).
                .glassPill()
                .padding()
                .padding(.top, topInset)
                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .topTrailing)))
            }
        }
        // Round glass buttons, top left: dive site search (Serge, 2026-12-30)
        // above settings (Serge, 2026-12-19).
        .overlay(alignment: .topLeading) {
            if interactive, !searching {
                VStack(spacing: 12) {
                    Button { openSearch() } label: { roundIcon("Search Dive Sites", "magnifyingglass") }
                    if let openSettings {
                        Button(action: openSettings) { roundIcon("Settings", "gearshape") }
                    }
                }
                .buttonStyle(.plain)
                .padding()
                .padding(.top, topInset)
                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .topLeading)))
            }
        }
        // The search button opens into a bar across the top of the map.
        .overlay(alignment: .top) {
            if interactive, searching {
                SiteSearchBar(registry: registry, pick: show) { searching = false }
                    .padding()
                    .padding(.top, topInset)
                    .transition(.opacity.combined(with: .scale(scale: 0.3, anchor: .topLeading)))
            }
        }
        // The tapped site's card sits in the bottom third; the Dive Log has
        // slid out of the way for it.
        .overlay(alignment: .bottom) {
            Group {
                if let site = selectedSite {
                    SelectedSiteBar(site: site) { openSite(site) }
                } else if let pin = selectedDivePin {
                    SelectedDiveBar(dive: pin.dive, list: pin.list) { openDive(pin.dive.id) }
                }
            }
            .padding()
            // The map runs under the tab bar, and the Dive Log rests just
            // behind it; the card sits right above both.
            .padding(.bottom, bottomInset)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
        // The keyboard slides over the map instead of resizing it.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onChange(of: hasSelectionCard || searching) { _, needsMap in siteSelectionChanged(needsMap) }
        .onChange(of: searching) { _, open in searchChanged(open) }
        .animation(.snappy, value: selected)
        .animation(.snappy, value: searching)
        .animation(.snappy, value: interactive)
        // The globe only flies while it is live (list pulled down); the
        // still globe keeps the wide, inclined opening view.
        .onChange(of: focused) { _, id in if interactive { fly(to: id) } }
        // The globe stays where the diver left it as the sheet moves
        // (Serge, 2026-12-19: adjustable at every stop).
        .onChange(of: interactive) { _, live in if !live { selected = nil; searching = false } }
        .onChange(of: layers.start) { _, start in
            withAnimation(.easeInOut(duration: 1.2)) { position = .camera(Self.openingCamera(for: dives, start: start, fullScreen: opensFullScreen)) }
        }
        .onChange(of: selected) { _, id in
            if id != nil { searching = false } // a dot tapped behind the search
            if let id, divePins.contains(where: { $0.dive.id == id }), focused != id { focused = id }
        }
        .sheet(isPresented: $showingSettings) { MapSettingsView() }
    }

    private func roundIcon(_ title: LocalizedStringKey, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .labelStyle(.iconOnly)
            .font(.title3)
            .frame(width: 48, height: 48)
            .contentShape(Circle())
            .glassPill()
    }

    private func openSearch() {
        selected = nil
        searching = true
    }

    /// A site picked in the search: the globe flies there and its card shows.
    private func show(_ site: RegistrySite) {
        foundSite = site.id
        selected = site.id
        searching = false
        // Far enough out to fit a whole region, such as Raja Ampat.
        let span = site.outlineBounds.map { DiveSites.distanceMeters($0.southWest, $0.northEast) } ?? 0
        let distance = max(450_000, span * 2.5)
        withAnimation(.easeInOut(duration: 1.4)) {
            position = .camera(MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: max(-85, site.latitude - 0.6 * distance / 450_000), longitude: site.longitude),
                                         distance: distance, heading: 0, pitch: 50))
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

    private var isSatellite: Bool { satellite ?? true }

    private var selectedDivePin: MapLayers.DivePin? {
        guard interactive, let selected else { return nil }
        return divePins.first { $0.dive.id == selected }
    }

    private var hasSelectionCard: Bool { selectedSite != nil || selectedDivePin != nil }

    private var selectedSite: RegistrySite? {
        guard interactive, let selected else { return nil }
        return sitePins.first { $0.id == selected }
    }

    /// The satellite globe (Serge, 2026-12-19: back to the globe). Covered
    /// by the full list it's plain imagery; otherwise satellite with labels,
    /// or the plain map from the map button.
    private var style: MapStyle {
        // One style at every stop: switching it as the sheet came down from
        // full screen reloaded every label, a visible twitch (2026-12-19).
        isSatellite ? .hybrid(elevation: .realistic) : .standard(elevation: .realistic)
    }

    private func placeCameraOnce() {
        guard !placedCamera else { return }
        placedCamera = true
        position = .camera(Self.openingCamera(for: dives, start: layers.start, fullScreen: opensFullScreen))
        // MapKit sometimes skips annotations placed before its first frame;
        // setting the camera again once it has drawn brings them in.
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            var camera = Self.openingCamera(for: dives, start: layers.start, fullScreen: opensFullScreen)
            camera.distance += 1 // a real change, so MapKit redraws
            position = .camera(camera)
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
        case .orange: .orange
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
        case .orange: String(localized: "Orange")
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

/// Pin colours (Serge, 2026-12-18).
enum GlowColor {
    static let logbook = Color.green
    static let planned = Color.blue
    static let siteList = Color.orange

    static func color(for kind: MapLayers.DivePin.Kind) -> Color {
        switch kind {
        case .logbook: logbook
        case .planned: planned
        case .list(let color): color.color
        }
    }
}

/// A glowing dot instead of an icon: a bright core in a soft halo.
struct GlowDot: View {
    let color: Color
    var selected = false
    var size: CGFloat = 10

    var body: some View {
        let core = selected ? size * 1.5 : size
        let halo = core * 3
        ZStack {
            // A gradient halo, not a blur, so hundreds of sites stay smooth.
            Circle()
                .fill(RadialGradient(colors: [color.opacity(0.75), color.opacity(0.25), color.opacity(0)],
                                     center: .center, startRadius: core * 0.3, endRadius: halo / 2))
                .frame(width: halo, height: halo)
            Circle().fill(color).frame(width: core, height: core)
            Circle().fill(.white.opacity(0.9)).frame(width: core * 0.4, height: core * 0.4)
        }
        .frame(width: max(30, halo), height: max(30, halo))
        .contentShape(Circle())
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
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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

/// The site dots, circles and outlines, worked out once per layer setting
/// and handed back as the same arrays every time. The map is redrawn on
/// every move of the Dive Log sheet; fresh arrays there made SwiftUI
/// compare every dive site field by field, about 100 ms each time on the
/// phone (2026-12-23).
@MainActor
final class SitePinCache {
    static let shared = SitePinCache()

    struct Pins {
        var all: [RegistrySite]
        var circles: [RegistrySite]
        var rings: [SiteOutlineRing]
    }

    private var key: (layers: MapLayers, count: Int, revision: Int, found: UUID?)?
    private var cached = Pins(all: [], circles: [], rings: [])

    func pins(_ layers: MapLayers, _ registry: DiveSiteRegistry, found: UUID? = nil) -> Pins {
        if let key, key.layers == layers, key.count == registry.sites.count, key.revision == registry.revision, key.found == found { return cached }
        let all = layers.sites(from: registry, found: found)
        cached = Pins(all: all,
                      circles: all.filter { !$0.pin.isExact && $0.outline == nil },
                      rings: SiteOutlineRing.rings(of: all.filter { !$0.isRegion }))
        key = (layers, registry.sites.count, registry.revision, found)
        return cached
    }
}
