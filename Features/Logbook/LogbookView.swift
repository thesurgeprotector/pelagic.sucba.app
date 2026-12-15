import SwiftUI
import PelagicKit

/// Root screen (Serge, 2026-12-15): the globe behind, the dive list (newest
/// first) in a panel over it with three stops. Half: the globe on the top
/// half. Pushed up: the list fills the screen and the search bar comes up
/// (any term: site, place, buddy, notes, species, gear, tags). Pulled down
/// (or the globe tapped): the map fills the screen and comes alive, and the
/// dives stick to the bottom as one card that scrolls a dive at a time.
/// Light or dark follows the system.
struct LogbookView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var stop = PanelStop.half
    @State private var drag: CGFloat = 0
    @State private var focused: UUID?
    private var expanded: Bool { stop == .full }
    @State private var query = ""
    @FocusState private var searchFocused: Bool
    @State private var dives: [DiveLog]?
    @State private var numbers: [UUID: Int] = [:]
    @State private var loadError: String?
    @State private var path = NavigationPath()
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
                .navigationDestination(for: RegistrySite.self) { DiveSiteDetailView(site: $0, registry: .bundled) }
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

    /// The panel's three stops.
    enum PanelStop { case peek, half, full }

    /// Height of the panel when pulled down: grabber plus one dive card.
    private static let peekHeight: CGFloat = 122

    private func panelTop(_ stop: PanelStop, height: CGFloat) -> CGFloat {
        switch stop {
        case .full: 0
        case .half: height * 0.5
        case .peek: height - Self.peekHeight
        }
    }

    /// Rounded glass corners, square once the list fills the screen.
    private var panelRadius: CGFloat { stop == .full && drag <= 0 ? 0 : 28 }

    /// Half way up, the globe is centred in the space above the list; pulled
    /// down, it slides with the list to fill the screen. With the list full
    /// screen it sits whole behind the frosted glass.
    private func globeOffset(top: CGFloat, height: CGFloat) -> CGFloat {
        let half = panelTop(.half, height: height), peek = panelTop(.peek, height: height)
        guard peek > half, half > 0 else { return 0 }
        let lift = -(height - half) / 2
        if top < half { return lift * max(0, top / half) } // full list: the whole globe behind the glass
        return lift * (1 - min(1, (top - half) / (peek - half)))
    }

    private func home(_ dives: [DiveLog]) -> some View {
        let duplicates = Set(DiveNumbering.duplicates(in: numbers).keys)
        let shown = DiveSearch.filter(dives, query: query)
        return GeometryReader { proxy in
            let height = proxy.size.height
            let top = max(0, panelTop(stop, height: height) + drag)
            ZStack(alignment: .top) {
                DiveMapView(dives: dives, interactive: stop == .peek, focused: $focused, bottomInset: Self.peekHeight,
                            openDive: { path.append($0) }, openSite: { path.append($0) })
                    .ignoresSafeArea(edges: .top)
                    // The globe sits centred in the space above the panel and
                    // follows it down as the list is pulled, into the full screen.
                    .offset(y: globeOffset(top: top, height: height))
                    .allowsHitTesting(stop == .peek)
                if stop == .half {
                    // Tapping the globe pulls the list down and lets the map fill.
                    Color.clear
                        .frame(height: max(0, top))
                        .contentShape(Rectangle())
                        .onTapGesture { move(to: .peek) }
                        .accessibilityElement()
                        .accessibilityLabel(Text("Globe of your dives"))
                        .accessibilityHint(Text("Shows the globe full screen"))
                        .accessibilityAddTraits(.isButton)
                }
                VStack(spacing: 0) {
                    panelHeader(count: dives.count)
                        .contentShape(Rectangle())
                        .gesture(panelDrag(height: height))
                    if stop == .peek {
                        DiveCardPager(dives: dives, focused: $focused) { path.append($0) }
                            .padding(.horizontal, 12)
                            .transition(.opacity)
                    } else {
                        list(shown, duplicates: duplicates, height: height)
                    }
                }
                .frame(height: max(Self.peekHeight, height - top), alignment: .top)
                .background { FrostedPanel() }
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: panelRadius, topTrailingRadius: panelRadius, style: .continuous))
                .overlay {
                    UnevenRoundedRectangle(topLeadingRadius: panelRadius, topTrailingRadius: panelRadius, style: .continuous)
                        .strokeBorder(.white.opacity(stop == .full ? 0 : 0.55), lineWidth: 0.75)
                }
                .shadow(color: .black.opacity(stop == .full ? 0 : 0.18), radius: 16, y: -2)
                .offset(y: top)
            }
            .onAppear { if focused == nil { focused = dives.first?.id } }
        }
    }

    /// The list. Half way up, dragging it moves the panel; at the top it
    /// scrolls, and pulling down past the top brings it back to half.
    private func list(_ shown: [DiveLog], duplicates: Set<Int>, height: CGFloat) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if shown.isEmpty {
                    ContentUnavailableView.search(text: query).padding(.vertical, 40)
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
            }
        }
        .scrollDisabled(stop != .full)
        .scrollDismissesKeyboard(.immediately)
        .simultaneousGesture(panelDrag(height: height), including: stop == .full ? .subviews : .all)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top < -70
        } action: { _, pulledPastTop in
            if pulledPastTop, stop == .full { move(to: .half) }
        }
    }

    /// Follows the finger, then settles on the nearest stop the throw points at.
    private func panelDrag(height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in drag = value.translation.height }
            .onEnded { value in
                let landing = panelTop(stop, height: height) + value.predictedEndTranslation.height
                let stops: [PanelStop] = [.full, .half, .peek]
                let nearest = stops.min { abs(panelTop($0, height: height) - landing) < abs(panelTop($1, height: height) - landing) } ?? .half
                move(to: nearest)
            }
    }

    private func move(to newStop: PanelStop) {
        if newStop != .full { searchFocused = false }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
            stop = newStop
            drag = 0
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
            } else if stop == .half {
                Text(count == 1 ? String(localized: "1 dive") : String(localized: "\(count) dives"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text("Show the list full screen")) { move(to: .full) }
        .accessibilityAction(named: Text("Show the globe")) { move(to: .peek) }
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

/// The dive list's frosted glass: white (or black in dark mode), half see
/// through, over a blur of the globe (Serge, 2026-12-15).
private struct FrostedPanel: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            Color(.systemBackground).opacity(colorScheme == .dark ? 0.45 : 0.55)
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
