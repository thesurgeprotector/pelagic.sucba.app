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
                // With dives, the title and buttons live in the sheet, like
                // Flighty (Serge, 2026-12-19); the bar shows only without them.
                .toolbar(dives?.isEmpty == false && loadError == nil ? .hidden : .visible, for: .navigationBar)
                .navigationDestination(for: UUID.self) { DiveDetailView(diveID: $0) }
                .navigationDestination(for: RegistrySite.self) { DiveSiteDetailView(site: $0, registry: .bundled) }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Settings", systemImage: "gearshape") { showingSettings = true }
                    }
                    ToolbarItem(placement: .topBarTrailing) { ProfileButton() }
                    ToolbarItem(placement: .primaryAction) {
                        Menu("Add", systemImage: "plus") { addMenu }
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
    /// Share of the screen the sheet keeps when pulled down: the title and
    /// one dive card, Flighty's bottom third (Serge, 2026-12-19).
    static let peekShare: CGFloat = 0.3
    static let settle = Animation.interpolatingSpring(duration: 0.42, bounce: 0.12)

    private func home(_ dives: [DiveLog]) -> some View {
        let duplicates = Set(DiveNumbering.duplicates(in: numbers).keys)
        let shown = DiveSearch.filter(dives, query: query)
        return GeometryReader { proxy in
            ZStack(alignment: .top) {
                // Movable whenever it shows, half or full (Serge, 2026-12-18).
                // It never depends on the drag, so dragging doesn't redraw it.
                DiveMapView(dives: dives, interactive: stop == .peek, focused: $focused, bottomInset: proxy.size.height * Self.peekShare,
                            openDive: { path.append($0) }, openSite: { path.append($0) })
                    .allowsHitTesting(stop != .full)
                DivePanel(stop: $stop, height: proxy.size.height, bottomInset: proxy.safeAreaInsets.bottom,
                          onStopChange: { if $0 != .full { searchFocused = false } }) {
                    panelHeader(count: dives.count)
                } content: {
                    ZStack(alignment: .top) {
                        // The list stays laid out under the card, so nothing
                        // rebuilds mid-slide.
                        list(shown, duplicates: duplicates, bottomInset: proxy.safeAreaInsets.bottom)
                            .opacity(stop == .peek ? 0 : 1)
                            .allowsHitTesting(stop != .peek)
                        if stop == .peek {
                            DiveCardPager(dives: dives, focused: $focused) { path.append($0) }
                                .padding(.horizontal, 16)
                                .padding(.top, 4)
                                .transition(.opacity)
                        }
                    }
                }
            }
            .onAppear { if focused == nil { focused = dives.first?.id } }
        }
    }

    /// The list. Below full it doesn't scroll, so a drag anywhere moves the
    /// panel; at the top it scrolls, and pulling down past the top brings
    /// the panel back to half.
    private func list(_ shown: [DiveLog], duplicates: Set<Int>, bottomInset: CGFloat) -> some View {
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
        // The sheet runs on under the tab bar; keep the last dive clear of it.
        .contentMargins(.bottom, bottomInset + 16, for: .scrollContent)
        .scrollDisabled(stop != .full)
        .scrollDismissesKeyboard(.immediately)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top < -70
        } action: { _, pulledPastTop in
            if pulledPastTop, stop == .full {
                searchFocused = false
                withAnimation(Self.settle) { stop = .half }
            }
        }
    }

    private var addMenu: some View {
        Group {
            Button("Log a Dive", systemImage: "square.and.pencil") { startNewDive() }
            Button("Import from File", systemImage: "square.and.arrow.down") { showingImport = true }
            Button("Connect Dive Computer", systemImage: "antenna.radiowaves.left.and.right") { showingConnect = true }
        }
    }

    /// The sheet's head, like Flighty's: a big title with round buttons, the
    /// dive count under it, then the search bar once the list fills the screen.
    private func panelHeader(count: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Dive Log")
                        .font(.system(size: 34, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    Text(count == 1 ? String(localized: "1 dive") : String(localized: "\(count) dives"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button { showingSettings = true } label: {
                    Image(systemName: "gearshape").sheetCircle()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Settings"))
                Menu { addMenu } label: {
                    Image(systemName: "plus").sheetCircle()
                }
                .accessibilityLabel(Text("Add"))
                ProfileButton(size: 46)
            }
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
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text("Show the list full screen")) { withAnimation(Self.settle) { stop = .full } }
        .accessibilityAction(named: Text("Show the globe")) { withAnimation(Self.settle) { stop = .peek } }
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

/// The white sheet over the globe (Serge, 2026-12-18: white like Flighty's,
/// running on under the tab bar so it always fills the bottom of the
/// screen). It has a fixed size and only slides, so a drag moves one
/// layer and nothing is laid out again; the drag is measured on the
/// screen, not on the moving sheet, so it tracks the finger exactly.
struct DivePanel<Header: View, Content: View>: View {
    @Binding var stop: LogbookView.PanelStop
    let height: CGFloat
    let bottomInset: CGFloat
    var onStopChange: (LogbookView.PanelStop) -> Void = { _ in }
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content
    @State private var drag: CGFloat = 0
    /// Flighty's big round corners.
    private var radius: CGFloat { 38 }

    private func top(_ stop: LogbookView.PanelStop) -> CGFloat {
        switch stop {
        case .full: 0
        case .half: height * 0.5
        case .peek: height * (1 - LogbookView.peekShare)
        }
    }

    /// Past the first or last stop the sheet resists, like a scroll view.
    private var offset: CGFloat {
        let raw = top(stop) + drag
        let lowest = top(.peek)
        if raw < 0 { return raw / 3 }
        if raw > lowest { return lowest + (raw - lowest) / 3 }
        return raw
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .contentShape(Rectangle())
                .gesture(dragGesture)
            content
                .frame(maxHeight: .infinity, alignment: .top)
                .gesture(dragGesture, including: stop == .full ? .subviews : .all)
        }
        .frame(height: height + bottomInset, alignment: .top)
        // Over the globe the sheet floats a little in from the edges; full
        // screen it runs edge to edge.
        .background(Color(.systemBackground), in: UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius, style: .continuous))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 14, y: -1)
        .padding(.horizontal, stop == .full ? 0 : 10)
        .offset(y: offset)
        .sensoryFeedback(.impact(weight: .light), trigger: stop)
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                drag = value.translation.height
            }
            .onEnded { value in
                let order: [LogbookView.PanelStop] = [.full, .half, .peek]
                let index = order.firstIndex(of: stop) ?? 1
                let velocity = value.velocity.height
                let next: LogbookView.PanelStop
                if abs(velocity) > 500 {
                    // A flick goes one stop that way, two if it is hard.
                    let steps = abs(velocity) > 2_200 ? 2 : 1
                    next = order[max(0, min(order.count - 1, index + (velocity > 0 ? steps : -steps)))]
                } else {
                    let landing = top(stop) + value.translation.height
                    next = order.min { abs(top($0) - landing) < abs(top($1) - landing) } ?? stop
                }
                // Carry the finger's speed into the spring.
                let distance = top(next) - offset
                let relative = abs(distance) > 1 ? velocity / distance : 0
                withAnimation(.interpolatingSpring(duration: 0.42, bounce: 0.12, initialVelocity: max(-12, min(12, relative)))) {
                    stop = next
                    drag = 0
                }
                onStopChange(next)
            }
    }
}

private extension Image {
    /// A round button on the sheet, like Flighty's share button.
    func sheetCircle() -> some View {
        self.font(.system(size: 19, weight: .medium))
            .foregroundStyle(.primary)
            .frame(width: 46, height: 46)
            .background(Color(.systemBackground), in: Circle())
            .overlay(Circle().strokeBorder(Color(.separator), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
            .contentShape(Circle())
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
