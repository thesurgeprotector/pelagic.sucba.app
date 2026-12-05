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
                .navigationTitle("Map")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(.visible, for: .navigationBar)
                .navigationDestination(for: UUID.self) { DiveDetailView(diveID: $0) }
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button(satellite ? "Map" : "Satellite", systemImage: satellite ? "map" : "globe.americas") { satellite.toggle() }
                    }
                }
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
                    Marker(pin.title, systemImage: "water.waves", coordinate: pin.coordinate)
                        .tint(.teal)
                        .tag(pin.id)
                }
            }
            .mapStyle(satellite ? .hybrid(elevation: .realistic) : .standard(elevation: .realistic))
            .mapControls {
                MapCompass()
                MapScaleView()
            }
            .overlay(alignment: .topTrailing) {
                Button("Show All Dives", systemImage: "scope") { fitPins() }
                    .labelStyle(.iconOnly)
                    .padding(10)
                    .background(.regularMaterial, in: Circle())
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

    /// Frames every pin, with room around them (at least ~20 km across).
    private func fitPins() {
        let points = pins.map { MKMapPoint($0.coordinate) }
        guard let first = points.first else { return }
        var rect = MKMapRect(origin: first, size: MKMapSize(width: 0, height: 0))
        for point in points.dropFirst() {
            rect = rect.union(MKMapRect(origin: point, size: MKMapSize(width: 0, height: 0)))
        }
        let minimum = 20_000 * MKMapPointsPerMeterAtLatitude(first.coordinate.latitude)
        let width = max(rect.width * 1.4, minimum), height = max(rect.height * 1.4, minimum)
        let framed = MKMapRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
        withAnimation { position = .rect(framed) }
    }

    private func reload() {
        do {
            let firstLoad = dives == nil
            dives = try env.dives.allDives()
            if firstLoad { fitPins() }
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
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
