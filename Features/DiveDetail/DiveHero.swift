import SwiftUI
import MapKit
import PelagicKit

/// Top of the dive page: a full-bleed satellite map of the site (or an
/// ocean gradient when there is no pin) with the title, place and date
/// laid over it.
struct DiveHero: View {
    @Environment(\.dateTimePreferences) private var dateTime
    let dive: DiveLog
    let number: Int?
    let openMap: () -> Void
    let addLocation: () -> Void

    static let height: CGFloat = 340

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            backdrop
            LinearGradient(
                stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.75), location: 1)],
                startPoint: .top, endPoint: .bottom
            )
            .allowsHitTesting(false)
            titleBlock
                .padding(.leading, 20)
                .padding(.trailing, 72)
                .padding(.bottom, 20)
            cornerButton
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    /// The site from above, as a still satellite picture made off the main
    /// thread (Serge, 2026-12-19: a live map stalled the page while it
    /// loaded). It fades in over the ocean; the page scrolls meanwhile.
    @ViewBuilder
    private var backdrop: some View {
        if let coordinate = dive.location.coordinate {
            ZStack {
                ocean
                HeroSnapshot(coordinate: coordinate)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: openMap)
        } else {
            ocean
        }
    }

    private var ocean: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.02, green: 0.35, blue: 0.55), Color(red: 0.01, green: 0.12, blue: 0.28)], startPoint: .top, endPoint: .bottom)
            Image(systemName: "water.waves")
                .font(.system(size: 120, weight: .ultraLight))
                .foregroundStyle(.white.opacity(0.12))
                .offset(x: 90, y: -30)
        }
    }

    /// Bottom-right: full-screen map, or "Add location" when there's no pin.
    @ViewBuilder
    private var cornerButton: some View {
        if dive.location.coordinate != nil {
            Button("Open map", systemImage: "arrow.up.left.and.arrow.down.right", action: openMap)
                .labelStyle(.iconOnly)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(11)
                .background(.ultraThinMaterial, in: Circle())
        } else {
            Button("Add location", systemImage: "mappin.and.ellipse", action: addLocation)
                .labelStyle(.iconOnly)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(11)
                .background(.ultraThinMaterial, in: Circle())
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let number {
                Text("Dive \(number)")
                    .font(.caption.weight(.bold))
                    .textCase(.uppercase)
                    .tracking(1)
                    .foregroundStyle(.white.opacity(0.8))
            }
            Text(dive.displayTitle ?? String(localized: "Untitled dive"))
                .font(.largeTitle.bold())
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            if let place = placeLine {
                Text(place).font(.headline).lineLimit(1)
            }
            HStack(spacing: 8) {
                Text(dateTime.fullDateAndTime(dive.startTime, timeZone: dive.timeZone))
                if let rating = dive.notes.rating {
                    Text(String(repeating: "★", count: rating))
                        .foregroundStyle(.yellow)
                        .accessibilityLabel(Text("\(rating) of 5 stars"))
                }
            }
            .font(.subheadline)
            .foregroundStyle(.white.opacity(0.85))
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.35), radius: 6, y: 1)
    }

    /// "🇵🇭 Anilao, Batangas, Philippines" style line, skipping the site
    /// when it is already the title.
    private var placeLine: String? {
        let location = dive.location
        let flag = location.resolvedCountry()?.flag ?? ""
        let line = dive.listLocation ?? ""
        let text = [flag, line].filter { !$0.isEmpty }.joined(separator: " ")
        return text.isEmpty ? nil : text
    }
}

/// Full-screen interactive map of the site.
struct DiveMapSheet: View {
    let location: DiveLocation
    @Environment(\.dismiss) private var dismiss
    @State private var style = Style.satellite

    enum Style: String, CaseIterable, Identifiable {
        case satellite, standard
        var id: Self { self }
    }

    var body: some View {
        NavigationStack {
            if let coordinate = location.coordinate {
                let point = CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
                Map(initialPosition: .region(MKCoordinateRegion(center: point, latitudinalMeters: 4_000, longitudinalMeters: 4_000))) {
                    Marker(location.siteName.isEmpty ? String(localized: "Dive site") : location.siteName, systemImage: "water.waves", coordinate: point)
                }
                .mapStyle(style == .satellite ? .hybrid(elevation: .realistic) : .standard(elevation: .realistic))
                .mapControls {
                    MapCompass()
                    MapScaleView()
                    MapUserLocationButton()
                }
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(location.siteName.isEmpty ? String(localized: "Dive site") : location.siteName)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                    ToolbarItem(placement: .principal) {
                        Picker("Map style", selection: $style) {
                            Text("Satellite").tag(Style.satellite)
                            Text("Map").tag(Style.standard)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 180)
                    }
                    ToolbarItem(placement: .bottomBar) {
                        if let url = Self.mapsURL(for: coordinate, name: location.siteName) {
                            Link(destination: url) { Label("Open in Maps", systemImage: "map") }
                        }
                    }
                }
            } else {
                ContentUnavailableView("No map pin", systemImage: "mappin.slash", description: Text("Add a pin to this dive to see it on the map."))
            }
        }
    }
}

extension DiveMapSheet {
    /// Apple Maps link with a dropped pin at the site.
    static func mapsURL(for coordinate: Coordinate, name: String) -> URL? {
        var components = URLComponents(string: "https://maps.apple.com/")
        components?.queryItems = [
            URLQueryItem(name: "ll", value: "\(coordinate.latitude),\(coordinate.longitude)"),
            URLQueryItem(name: "q", value: name.isEmpty ? String(localized: "Dive site") : name),
        ]
        return components?.url
    }
}

#Preview("Hero with map") {
    ScrollView {
        DiveHero(dive: SampleDives.morningReef, number: 41, openMap: {}, addLocation: {})
            .frame(height: DiveHero.height)
    }
    .ignoresSafeArea(edges: .top)
}

#Preview("Hero without pin, dark") {
    ScrollView {
        DiveHero(dive: SampleDives.blank, number: nil, openMap: {}, addLocation: {})
            .frame(height: DiveHero.height)
    }
    .ignoresSafeArea(edges: .top)
    .preferredColorScheme(.dark)
}

#Preview("Map sheet") {
    DiveMapSheet(location: SampleDives.morningReef.location)
}

/// A still, tilted satellite picture of a dive site with its pin, drawn
/// by MapKit's snapshotter in the background and kept for the session, so
/// opening the dive again shows it at once.
private struct HeroSnapshot: View {
    let coordinate: Coordinate
    @Environment(\.displayScale) private var scale
    @State private var shot: HeroSnapshotCache.Shot?

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                if let shot {
                    Image(uiImage: shot.image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                    Image(systemName: "mappin.circle.fill")
                        .font(.title)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.accentColor)
                        .shadow(radius: 4)
                        .position(x: shot.pin.x, y: shot.pin.y - 14)
                }
            }
            .transition(.opacity)
            .task(id: HeroSnapshotCache.key(coordinate, proxy.size)) {
                let size = proxy.size
                guard size.width > 0, size.height > 0 else { return }
                if let cached = HeroSnapshotCache.shared.shot(for: coordinate, size: size) {
                    shot = cached
                    return
                }
                guard let made = await HeroSnapshotCache.shared.make(for: coordinate, size: size, scale: scale) else { return }
                withAnimation(.easeOut(duration: 0.35)) { shot = made }
            }
        }
    }
}

@MainActor
final class HeroSnapshotCache {
    static let shared = HeroSnapshotCache()

    struct Shot {
        let image: UIImage
        let pin: CGPoint
    }

    private var shots: [String: Shot] = [:]

    static func key(_ c: Coordinate, _ size: CGSize) -> String {
        "\(c.latitude),\(c.longitude),\(Int(size.width))x\(Int(size.height))"
    }

    func shot(for c: Coordinate, size: CGSize) -> Shot? { shots[Self.key(c, size)] }

    func make(for c: Coordinate, size: CGSize, scale: CGFloat) async -> Shot? {
        let point = CLLocationCoordinate2D(latitude: c.latitude, longitude: c.longitude)
        let options = MKMapSnapshotter.Options()
        options.camera = MKMapCamera(lookingAtCenter: point, fromDistance: 9_000, pitch: 40, heading: 0)
        options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        options.size = size
        options.scale = scale
        let snapshotter = MKMapSnapshotter(options: options)
        let made: (UIImage, CGPoint)? = await withCheckedContinuation { done in
            snapshotter.start(with: .main) { snapshot, _ in
                done.resume(returning: snapshot.map { ($0.image, $0.point(for: point)) })
            }
        }
        guard let (image, pin) = made else { return nil }
        let shot = Shot(image: image, pin: pin)
        if shots.count > 40 { shots.removeAll() }
        shots[Self.key(c, size)] = shot
        return shot
    }
}
