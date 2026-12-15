import SwiftUI
import MapKit
import PelagicKit

/// Root screen (Serge, 2026-12-15): a globe on the top half with your dives,
/// the dive list, newest first, on the bottom half. Scrolling the list up
/// fills the screen and brings up the search bar (any term: site, place,
/// buddy, notes, species, gear, tags). Tapping the globe opens it full
/// screen. Light or dark follows the system.
struct LogbookView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var showingGlobe = false
    @State private var expanded = false
    @State private var query = ""
    @FocusState private var searchFocused: Bool
    @State private var dives: [DiveLog]?
    @State private var numbers: [UUID: Int] = [:]
    @State private var loadError: String?
    @State private var path: [UUID] = []
    @State private var newDive: DiveLog?
    @State private var showingConnect = false
    @State private var showingImport = false
    @State private var showingSettings = false

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationTitle("Dive Log")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(expanded || dives?.isEmpty != false ? .automatic : .hidden, for: .navigationBar)
                // Light title and buttons over the dark globe.
                .toolbarColorScheme(expanded || dives?.isEmpty != false ? nil : .dark, for: .navigationBar)
                .navigationDestination(for: UUID.self) { DiveDetailView(diveID: $0) }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Settings", systemImage: "gearshape") { showingSettings = true }
                    }
                    ToolbarItem(placement: .topBarTrailing) { ProfileButton() }
                    ToolbarItem(placement: .primaryAction) {
                        Menu("Add", systemImage: "plus") {
                            Button("Log a Dive", systemImage: "square.and.pencil") { startNewDive() }
                            Button("Import from File", systemImage: "square.and.arrow.down") { showingImport = true }
                            Button("Connect Dive Computer", systemImage: "antenna.radiowaves.left.and.right") { showingConnect = true }
                        }
                    }
                }
                .safeAreaInset(edge: .top) {
                    if env.storageError != nil { StorageWarning() }
                }
        }
        .sheet(item: $newDive) { dive in
            LogDiveView(dive: dive, mode: .new) { saved in
                do {
                    try env.dives.save(saved)
                    // Open the new dive's page so details can be added.
                    path.append(saved.id)
                } catch {
                    loadError = error.localizedDescription
                }
            }
        }
        .sheet(isPresented: $showingConnect) {
            ConnectComputerView {
                showingConnect = false
                // Let the first sheet finish closing before the next opens.
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    showingImport = true
                }
            }
        }
        .sheet(isPresented: $showingImport) { ImportView() }
        .fullScreenCover(isPresented: $showingGlobe) { DiveMapView() }
        .sheet(isPresented: $showingSettings) { LogbookSettingsView() }
        .task(id: env.dives.revision) { reload() }
        .onChange(of: env.preferences.logAutomation.diveNumbers) { reload() }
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
        } else if let dives {
            if dives.isEmpty {
                ContentUnavailableView {
                    Label("No dives yet", systemImage: "water.waves")
                } description: {
                    Text("Log your first dive. It takes under a minute.")
                } actions: {
                    Button("Log a Dive") { startNewDive() }
                        .buttonStyle(.borderedProminent)
                    Button("Import from Another App") { showingImport = true }
                    #if DEBUG
                    Button("Load Sample Dives (debug)") {
                        try? env.dives.save(SampleDives.all + [SampleDives.computerLogged])
                    }
                    .font(.footnote)
                    #endif
                }
            } else {
                home(dives)
            }
        } else {
            ProgressView("Loading dives…")
        }
    }

    /// Globe behind, list panel in front. The panel starts halfway down; a
    /// clear spacer above it shows the globe and opens it when tapped.
    private func home(_ dives: [DiveLog]) -> some View {
        let duplicates = Set(DiveNumbering.duplicates(in: numbers).keys)
        let shown = DiveSearch.filter(dives, query: query)
        return GeometryReader { proxy in
            let globeHeight = proxy.size.height * 0.5
            ZStack(alignment: .top) {
                HomeGlobe(dives: dives)
                    .frame(height: globeHeight + proxy.safeAreaInsets.top + 40)
                    .ignoresSafeArea(edges: .top)
                    .opacity(expanded ? 0 : 1)
                ScrollView {
                    LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                        Color.clear
                            .frame(height: globeHeight)
                            .contentShape(Rectangle())
                            .onTapGesture { showingGlobe = true }
                            .accessibilityElement()
                            .accessibilityLabel(Text("Globe of your dives"))
                            .accessibilityHint(Text("Opens the globe full screen"))
                            .accessibilityAddTraits(.isButton)
                        Section {
                            if shown.isEmpty {
                                ContentUnavailableView.search(text: query)
                                    .padding(.vertical, 40)
                            }
                            ForEach(shown) { dive in
                                NavigationLink(value: dive.id) {
                                    DiveRow(dive: dive, number: numbers[dive.id], isDuplicateNumber: numbers[dive.id].map(duplicates.contains) ?? false, units: env.preferences.units)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 10)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                Divider().padding(.leading, 72)
                            }
                            Color.clear.frame(height: max(0, proxy.size.height - CGFloat(shown.count) * 76))
                        } header: {
                            panelHeader(count: dives.count)
                        }
                        .background(Color(.systemBackground))
                    }
                }
                .scrollDismissesKeyboard(.immediately)
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top > globeHeight - 24
                } action: { _, isExpanded in
                    withAnimation(.snappy) { expanded = isExpanded }
                    if !isExpanded { searchFocused = false }
                }
            }
        }
    }

    /// The panel's top edge: a grabber, then the search bar once the list
    /// fills the screen.
    private func panelHeader(count: Int) -> some View {
        VStack(spacing: 8) {
            Capsule().fill(.secondary.opacity(0.5)).frame(width: 36, height: 5).padding(.top, 8)
            if expanded {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search sites, places, buddies, species, gear…", text: $query)
                        .focused($searchFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Clear search"))
                    }
                }
                .padding(10)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.horizontal, 16)
                .transition(.move(edge: .top).combined(with: .opacity))
            } else {
                Text(count == 1 ? String(localized: "1 dive") : String(localized: "\(count) dives"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(Color(.systemBackground))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: expanded ? 0 : 22, topTrailingRadius: expanded ? 0 : 22, style: .continuous))
    }

    private func startNewDive() {
        let dive = DiveAutofill.newDive(startTime: .now, timeZone: .current, history: dives ?? [], defaults: env.preferences.logging, units: env.preferences.units)
        // Default kit (Gear Locker settings): last dive's gear, a saved kit, or none.
        newDive = GearDefaults.applying(GearDefaults.startingGear(on: dive.startTime, history: dives ?? [], settings: env.preferences.gear, locker: try? env.dives.lockerItems()), to: dive)
    }

    private func reload() {
        do {
            dives = try env.dives.allDives()
            numbers = try env.dives.numbers(automatic: env.preferences.logAutomation.diveNumbers)
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }
}

private struct DiveRow: View {
    @Environment(\.dateTimePreferences) private var dateTime
    let dive: DiveLog
    let number: Int?
    let isDuplicateNumber: Bool
    let units: UnitPreferences

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(number.map { "#\($0)" } ?? "")
                .font(.headline.monospacedDigit())
                .foregroundStyle(isDuplicateNumber ? AnyShapeStyle(.orange) : AnyShapeStyle(.tint))
                .frame(minWidth: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(dive.displayTitle ?? String(localized: "Untitled dive"))
                    .font(.headline)
                if let place = dive.listLocation {
                    Label {
                        Text(place)
                    } icon: {
                        if let flag = dive.location.resolvedCountry()?.flag {
                            Text(verbatim: flag)
                        } else {
                            Image(systemName: "mappin.and.ellipse")
                        }
                    }
                    .font(.subheadline)
                    .labelStyle(.titleAndIcon)
                    .lineLimit(1)
                }
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if isDuplicateNumber {
                    Label("Another dive has this number", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String {
        var parts = [dateTime.date(dive.startTime, timeZone: dive.timeZone)]
        if let depth = dive.details.maxDepthMeters { parts.append(Formatting.measure(depth, .length, units)) }
        if let duration = dive.details.durationSeconds { parts.append(Formatting.duration(duration)) }
        return parts.joined(separator: " · ")
    }
}

/// The home screen's globe: a still, zoomed-out satellite globe with a pin
/// per dive, centred on your dives. Tapping it opens the full-screen globe.
private struct HomeGlobe: View {
    let dives: [DiveLog]

    private var coordinates: [Coordinate] { dives.compactMap(\.location.coordinate) }

    private var camera: MapCamera {
        let points = coordinates
        let lat = points.isEmpty ? 15 : points.map(\.latitude).reduce(0, +) / Double(points.count)
        let lon = points.isEmpty ? -40 : points.map(\.longitude).reduce(0, +) / Double(points.count)
        return MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon), distance: 24_000_000, heading: 0, pitch: 0)
    }

    var body: some View {
        Map(initialPosition: .camera(camera), interactionModes: []) {
            // Circles, not annotations: MapKit hides annotations that
            // overlap at globe scale, but always draws overlays.
            ForEach(Array(coordinates.enumerated()), id: \.offset) { _, c in
                MapCircle(center: CLLocationCoordinate2D(latitude: c.latitude, longitude: c.longitude), radius: 70_000)
                    .foregroundStyle(.orange)
                    .stroke(.white, lineWidth: 1.5)
            }
        }
        .mapStyle(.imagery(elevation: .realistic))
        .mapControls {}
        .allowsHitTesting(false)
        .background(Color.black)
        .accessibilityHidden(true)
    }
}

private struct StorageWarning: View {
    var body: some View {
        Label("Your logbook couldn't be opened, so new dives won't be kept after you close the app.", systemImage: "exclamationmark.triangle.fill")
            .font(.footnote)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.orange.opacity(0.15))
    }
}

#Preview("Dives") {
    LogbookView().environment(AppEnvironment.preview())
}

#Preview("Dives, dark") {
    LogbookView().environment(AppEnvironment.preview()).preferredColorScheme(.dark)
}

#Preview("Empty") {
    LogbookView().environment(AppEnvironment.preview(dives: []))
}

#Preview("Duplicate numbers") {
    LogbookView().environment(AppEnvironment.preview(dives: duplicateNumberSample))
}

private let duplicateNumberSample: [DiveLog] = {
    var a = SampleDives.morningReef
    a.manualNumber = 7
    var b = SampleDives.afternoonReef
    b.manualNumber = 7
    return [a, b]
}()
