import SwiftUI
import MapKit
import PelagicKit

/// Every dive with a map pin, on one map. Tap a pin to open the dive.
struct DiveMapView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var dives: [DiveLog]?
    @State private var loadError: String?
    @State private var selected: UUID?
    @State private var path: [UUID] = []
    @State private var satellite = true
    @State private var position: MapCameraPosition = .automatic

    private var pinned: [DiveLog] { (dives ?? []).filter { $0.location.coordinate != nil } }

    private struct Pin: Identifiable {
        let id: UUID
        let title: String
        let coordinate: CLLocationCoordinate2D
    }

    private var pins: [Pin] {
        pinned.compactMap { dive in
            dive.location.coordinate.map {
                Pin(id: dive.id, title: dive.displayTitle ?? String(localized: "Dive"), coordinate: CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude))
            }
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            content
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: UUID.self) { DiveDetailView(diveID: $0) }
        }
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
        } else if pinned.isEmpty {
            ContentUnavailableView("No dives on the map yet", systemImage: "mappin.slash", description: Text("Add a map pin to a dive's location and it shows up here."))
        } else {
            Map(position: $position, selection: $selected) {
                ForEach(pins) { pin in
                    Annotation(pin.title, coordinate: pin.coordinate, anchor: .bottom) {
                        DivePin(selected: selected == pin.id)
                    }
                    .tag(pin.id)
                }
            }
            .mapStyle(satellite ? .hybrid(elevation: .realistic) : .standard)
            .onAppear { fitPins() }
            .mapControls {
                MapCompass()
                MapScaleView()
            }
            .overlay(alignment: .topTrailing) {
                VStack(spacing: 10) {
                    ProfileButton()
                    Divider().frame(width: 24)
                    Button(satellite ? "Map" : "Satellite", systemImage: satellite ? "map" : "globe.americas") { satellite.toggle() }
                    Button("Show All Dives", systemImage: "scope") { fitPins() }
                }
                .labelStyle(.iconOnly)
                .font(.title3)
                .buttonStyle(.plain)
                .padding(12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding()
            }
            .safeAreaInset(edge: .bottom) {
                if let id = selected, let dive = pinned.first(where: { $0.id == id }) {
                    SelectedDiveBar(dive: dive) { path.append(dive.id) }
                        .padding()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: selected)
        }
    }

    /// Frames every pin with room around them (at least ~0.2° across).
    private func fitPins() {
        let coordinates = pins.map(\.coordinate)
        guard let first = coordinates.first else { return }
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

/// A dive pin that always draws, whatever the zoom.
private struct DivePin: View {
    let selected: Bool

    var body: some View {
        Image(systemName: "fish.fill")
            .resizable()
            .scaledToFit()
            .frame(width: selected ? 22 : 16, height: selected ? 22 : 16)
            .foregroundStyle(.white)
            .accessibilityLabel(Text("Dive"))
            .frame(width: selected ? 38 : 28, height: selected ? 38 : 28)
            .background(Color.teal, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2))
            .shadow(radius: 3)
            .animation(.snappy, value: selected)
    }
}

/// The card at the bottom of the map for the tapped pin.
private struct SelectedDiveBar: View {
    @Environment(\.dateTimePreferences) private var dateTime
    let dive: DiveLog
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(dive.displayTitle ?? String(localized: "Untitled dive")).font(.headline)
                    Text(dateTime.date(dive.startTime, timeZone: dive.timeZone)).font(.subheadline).foregroundStyle(.secondary)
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

#Preview("Map") {
    DiveMapView().environment(AppEnvironment.preview())
}

#Preview("Map, empty, dark") {
    DiveMapView().environment(AppEnvironment.preview(dives: [])).preferredColorScheme(.dark)
}
