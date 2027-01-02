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
    @State private var plans: [DivePlan] = []
    @State private var newPlan: DivePlan?
    @State private var showingConnect = false
    @State private var showingImport = false
    @State private var showingHealth = false
    @State private var showingTimer = false
    @State private var showingSettings = false
    @State private var stopBeforeSite = PanelStop.half
    /// The map's dive site search is open.
    @State private var searchingMap = false
    /// The dive swiped open to show Delete, and the one waiting for a yes.
    @State private var swipe = RowSwipe()
    @State private var deleting: DiveLog?
    @State private var deletingPlan: DivePlan?
    @State private var deleteError: String?
    /// The finger's live pull on the sheet, shared with the bits that
    /// follow it (the search bar's fade) without redrawing the rest.
    @State private var pull = PanelPull()
    @State private var statusBarInset: CGFloat = 0
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationTitle("Dive Log")
                .navigationBarTitleDisplayMode(.inline)
                // With dives, the title and buttons live in the sheet, like
                // Flighty (Serge, 2026-12-19); the bar shows only without them.
                .toolbar(dives?.isEmpty == false && loadError == nil ? .hidden : .visible, for: .navigationBar)
                .navigationDestination(for: UUID.self) { DiveDetailView(diveID: $0) }
                .navigationDestination(for: RegistrySite.self) { DiveSiteDetailView(site: $0, registry: env.sites.registry) }
                .navigationDestination(for: PlanLink.self) { $0.destination }
                .navigationDestination(for: ExploreSitesView.Link.self) { _ in
                    ExploreSitesView(dives: dives ?? [], openDive: { path.append($0) }, openSite: { path.append($0) })
                }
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
        // The stack's own top inset is the status bar alone (its navigation
        // bar sits inside it), measured here by SwiftUI and kept for the
        // home screen, which lays itself out under the status bar.
        .background {
            GeometryReader { proxy in
                Color.clear.onChange(of: proxy.safeAreaInsets.top, initial: true) { _, top in
                    if top > 0 { statusBarInset = top }
                }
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
        .planEditor($newPlan) { path.append(PlanLink.plan($0)) }
        .deletingPlan($deletingPlan)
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
        .sheet(isPresented: $showingHealth) { HealthImportView() }
        .sheet(isPresented: $showingTimer) { DiveTimerView() }
        .onChange(of: env.router.link, initial: true) { _, link in follow(link) }
        .sheet(isPresented: $showingSettings) { LogbookSettingsView() }
        .confirmationDialog("Delete this dive?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { dive in
            Button("Delete", role: .destructive) { delete(dive) }
            Button("Delete and Don't Remind Me Again", role: .destructive) {
                env.preferences.confirmSwipeDelete = false
                delete(dive)
            }
        } message: { dive in
            Text("\(dive.displayTitle ?? String(localized: "Untitled dive")), \(env.preferences.dateTime.date(dive.startTime, timeZone: dive.timeZone)). Dives after it that are numbered automatically will move up by one.")
        }
        .alert("Couldn't delete the dive", isPresented: Binding(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } }), presenting: deleteError) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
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
                    Text("Log your first dive in under a minute, or look around the map first.")
                } actions: {
                    Button("Log a Dive") { startNewDive() }
                        .buttonStyle(.borderedProminent)
                    // Looking around needs no dive first (Serge, 2026-12-30).
                    Button("Explore Dive Sites", systemImage: "map") { path.append(ExploreSitesView.Link()) }
                        .buttonStyle(.bordered)
                    Button("Import from Another App") { showingImport = true }
                    if !plans.isEmpty {
                        Button("Planned Dives (\(plans.count))") { path.append(PlanLink.all) }
                    }
                    Button("Import from Apple Health") { showingHealth = true }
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

    /// The panel's three stops, plus hidden: slid right off the screen
    /// while a tapped dive site's card shows (Serge, 2026-12-19).
    enum PanelStop { case hidden, peek, half, full }
    /// Share of the screen the sheet keeps when pulled down: Flighty's
    /// bottom third, the same list pushed down (Serge, 2026-12-19).
    static let peekShare: CGFloat = 0.3
    /// Water, not a click: a long, bounce-free settle (Serge, 2026-12-19).
    static let settle = Animation.interpolatingSpring(duration: 0.6, bounce: 0)
    /// Room the search bar takes under the title once the list is full.
    static let searchSlot: CGFloat = 52

    /// Where the sheet's top edge rests at each stop, from the top of the
    /// area under the status bar. Hidden rests just behind the tab bar,
    /// a plain white edge under the tapped place's card (Serge, 2026-12-19).
    static func panelTop(_ stop: PanelStop, height: CGFloat) -> CGFloat {
        switch stop {
        case .full: 0
        case .half: height * 0.5
        case .peek: height * (1 - peekShare)
        case .hidden: height + 8
        }
    }

    private func home(_ dives: [DiveLog]) -> some View {
        let duplicates = Set(DiveNumbering.duplicates(in: numbers).keys)
        let shown = DiveSearch.filter(dives, query: query)
        return GeometryReader { proxy in
            // Measured from the top of the screen with the status bar held
            // apart, so the navigation bar hiding again on the way back from
            // a dive never resizes the globe or the sheet mid-slide; the tab
            // bar stays up on dive pages for the same reason (2026-12-19).
            let status = statusBarInset
            let bottom = proxy.safeAreaInsets.bottom
            let height = proxy.size.height - status
            ZStack(alignment: .top) {
                // Movable whenever it shows (Serge, 2026-12-18). It never
                // depends on the drag, so dragging doesn't redraw it.
                DiveMapView(dives: dives, interactive: stop != .full, focused: $focused, bottomInset: bottom, topInset: status,
                            openDive: { path.append($0) }, openSite: { path.append($0) },
                            openSettings: { showingSettings = true },
                            siteSelectionChanged: siteSelectionChanged,
                            searchChanged: { open in withAnimation(Self.settle) { searchingMap = open } })
                    .allowsHitTesting(stop != .full)
                DivePanel(stop: $stop, pull: pull, swipe: swipe, height: height, bottomInset: bottom,
                          onStopChange: {
                              if $0 != .full { searchFocused = false }
                              swipe.close()
                          }) {
                    panelHeader(count: dives.count, height: height)
                } content: {
                    // The same list at every stop, just pushed down (Serge,
                    // 2026-12-19): nothing hides or changes shape. It rises
                    // into the search bar's room until the list is full.
                    list(shown, duplicates: duplicates, bottomInset: bottom)
                        .modifier(PanelReveal(base: Self.panelTop(stop, height: height), pull: pull, height: height, effect: .lift(Self.searchSlot)))
                }
                .padding(.top, status)
                // The hidden sheet rests just behind the tab bar, where it
                // would peek out around the keyboard's round corners.
                .opacity(searchingMap ? 0 : 1)
            }
            // Each dive's site picture is made ahead of time, newest first,
            // so a dive page shows its place the moment it opens.
            .task(id: dives.count) {
                try? await Task.sleep(for: .seconds(1.5))
                let pins = dives.compactMap(\.location.coordinate)
                await HeroSnapshotCache.shared.prefetch(pins, size: CGSize(width: proxy.size.width, height: DiveHero.height), scale: displayScale)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        // Typing in the map's search must not squeeze the globe or lift the
        // hidden sheet; the full list still makes room for the keyboard.
        .ignoresSafeArea(.keyboard, edges: stop == .full ? [] : .bottom)
    }

    /// Tapping a dive site, or searching for one, slides the Dive Log off
    /// the bottom so the card or the results have room; letting it go
    /// brings the log back.
    private func siteSelectionChanged(_ selected: Bool) {
        withAnimation(Self.settle) {
            if selected {
                if stop != .hidden { stopBeforeSite = stop }
                stop = .hidden
            } else if stop == .hidden {
                stop = stopBeforeSite
            }
        }
    }

    /// The list. Below full it doesn't scroll, so a drag anywhere moves the
    /// panel; at the top it scrolls, and pulling down past the top brings
    /// the panel back to half.
    private func list(_ shown: [DiveLog], duplicates: Set<Int>, bottomInset: CGFloat) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if query.isEmpty { UpcomingPlans(plans: DivePlan.upcoming(plans), swipe: swipe, open: { path.append($0) }, delete: { deletingPlan = $0 }) }
                if shown.isEmpty {
                    ContentUnavailableView.search(text: query).padding(.vertical, 40)
                }
                ForEach(shown) { dive in
                    Button {
                        // With a row swiped open, a tap only closes it.
                        if swipe.row == nil { path.append(dive.id) } else { swipe.close() }
                    } label: {
                        DiveRow(dive: dive, number: numbers[dive.id], isDuplicateNumber: numbers[dive.id].map(duplicates.contains) ?? false, units: env.preferences.units)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .swipeToDelete(id: dive.id, swipe: swipe) {
                        if env.preferences.confirmSwipeDelete { deleting = dive } else { delete(dive) }
                    }
                    Divider().padding(.leading, 80)
                }
            }
        }
        // The sheet runs on under the tab bar; keep the last dive clear of it.
        .contentMargins(.bottom, bottomInset + 16, for: .scrollContent)
        .scrollDisabled(stop != .full)
        .scrollDismissesKeyboard(.immediately)
        .onScrollPhaseChange { _, phase in
            if phase == .interacting { swipe.close() }
        }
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
            Button("Start Dive Timer", systemImage: "stopwatch") { showingTimer = true }
            Button("Import from File", systemImage: "square.and.arrow.down") { showingImport = true }
            Button("Import from Apple Health", systemImage: "applewatch") { showingHealth = true }
            Button("Connect Dive Computer", systemImage: "antenna.radiowaves.left.and.right") { showingConnect = true }
            Divider()
            if env.entitlements.access(to: .divePlanning).canEdit {
                Button("Plan a Dive", systemImage: "calendar.badge.plus") { newPlan = env.newPlan() }
            }
            Button("Planned Dives", systemImage: "calendar") { path.append(PlanLink.all) }
        }
    }

    /// The sheet's head, like Flighty's: a big title with round buttons, the
    /// dive count under it, then the search bar once the list fills the screen.
    private func panelHeader(count: Int, height: CGFloat) -> some View {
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
                // Settings is the glass gear on the map (Serge, 2026-12-19:
                // hidden with the list full screen).
                Menu { addMenu } label: {
                    Image(systemName: "plus").sheetCircle()
                }
                .accessibilityLabel(Text("Add"))
                ProfileButton(size: 46)
            }
            Group {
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
                // Fades in step with the sheet: slowly on a slow pull
                // (Serge, 2026-12-19). Usable once it's (nearly) all there.
                .modifier(PanelReveal(base: Self.panelTop(stop, height: height), pull: pull, height: height, effect: .fade))
                .allowsHitTesting(expanded)
                .accessibilityHidden(!expanded)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 22)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text("Show the list full screen")) { withAnimation(Self.settle) { stop = .full } }
        .accessibilityAction(named: Text("Show the globe")) { withAnimation(Self.settle) { stop = .peek } }
    }

    /// Goes where a widget, shortcut or the Lock Screen timer asked.
    private func follow(_ link: AppLink?) {
        guard let link, link != .gear, link != .review, link != .siteEdits else { return } // others follow those
        env.router.link = nil
        if dives == nil { reload() } // the app may have just launched
        switch link {
        case .dive(let id): path = dives?.contains { $0.id == id } == true ? NavigationPath([id]) : NavigationPath()
        case .newDive: startNewDive()
        case .diveTimer: showingTimer = true
        case .log, .gear, .review, .siteEdits: path = NavigationPath()
        }
    }

    private func startNewDive() {
        let dive = DiveAutofill.newDive(startTime: .now, timeZone: .current, history: dives ?? [], defaults: env.preferences.logging, units: env.preferences.units)
        // Default kit (Gear Locker settings): last dive's gear, a saved kit, or none.
        newDive = GearDefaults.applying(GearDefaults.startingGear(on: dive.startTime, history: dives ?? [], settings: env.preferences.gear, locker: try? env.dives.lockerItems()), to: dive)
    }

    private func delete(_ dive: DiveLog) {
        do {
            try env.deleteDive(dive)
        } catch {
            deleteError = error.localizedDescription
        }
    }

    private func reload() {
        do {
            dives = try env.dives.allDives()
            plans = try env.dives.divePlans()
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
    let pull: PanelPull
    let swipe: RowSwipe
    let height: CGFloat
    let bottomInset: CGFloat
    var onStopChange: (LogbookView.PanelStop) -> Void = { _ in }
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content
    /// The finger's pull lives outside this view's state: only the small
    /// offset modifier reads it, so a drag frame moves one layer and
    /// never re-evaluates the header or the list.
    /// True while the sheet glides to a stop: a touch on the list then
    /// catches or flicks the sheet and never opens a dive by accident.
    @State private var settling = false
    /// This drag turned out to be a sideways swipe on a dive: the sheet
    /// stays where it is until the finger lifts.
    @State private var yielded = false

    private func top(_ stop: LogbookView.PanelStop) -> CGFloat {
        LogbookView.panelTop(stop, height: height)
    }

    var body: some View {
        // Over the globe the sheet floats a little in from the edges; full
        // screen it runs edge to edge. The inset is drawn by the shape, not
        // by padding, so going full screen never lays the list out again.
        let shape = PanelShape(inset: stop == .full ? 0 : 10, radius: 38)
        VStack(spacing: 0) {
            header
                .contentShape(Rectangle())
                .gesture(dragGesture)
            content
                .frame(maxHeight: .infinity, alignment: .top)
                .gesture(dragGesture, including: stop == .full ? .subviews : .all)
                .overlay {
                    if settling {
                        Color.clear.contentShape(Rectangle()).gesture(dragGesture)
                    }
                }
        }
        // Sliding down behind the tab bar it fades to plain white: no
        // title, no icons (Serge, 2026-12-19).
        .modifier(PanelReveal(base: top(stop), pull: pull, height: height, effect: .fadeOutBelowPeek))
        .frame(height: height + bottomInset, alignment: .top)
        .clipShape(shape)
        // The shadow belongs to the sheet's shape alone, so it is drawn
        // once rather than traced around every row each frame.
        .background {
            shape.fill(Color(.systemBackground))
                .shadow(color: .black.opacity(0.15), radius: 14, y: -1)
        }
        .modifier(PanelOffset(pull: pull, base: top(stop), lowest: top(.peek)))
        // Stops set elsewhere (a tapped site, pulling the list past its top)
        // arrive inside their own animation; carry them into the pull.
        .onChange(of: stop) { _, new in
            if pull.base != top(new) { withAnimation(LogbookView.settle) { pull.base = top(new) } }
        }
        .onChange(of: height) { pull.base = top(stop) }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { value in
                if swipe.isDragging, !yielded {
                    yielded = true
                    withAnimation(LogbookView.settle) { pull.y = 0 }
                }
                if !yielded { pull.y = value.translation.height }
            }
            .onEnded { value in
                if yielded {
                    yielded = false
                    return
                }
                // Where the finger's momentum would carry the sheet, then
                // the stop nearest that point: a gentle push drifts back, a
                // real throw sails on past the middle.
                let velocity = value.velocity.height
                let here = top(stop) + value.translation.height
                let thrown = here + velocity * 0.2
                let next = [LogbookView.PanelStop.full, .half, .peek].min {
                    abs(top($0) - thrown) < abs(top($1) - thrown)
                } ?? stop
                // Hand the finger's speed to a bounce-free spring, so the
                // sheet keeps moving as it was and eases to rest.
                let distance = top(next) - here
                let relative = abs(distance) > 1 ? velocity / distance : 0
                settling = true
                // No bounce at all: the throw's speed is handed over only
                // partly, so the sheet can't overshoot its stop and spring
                // back (Serge, 2026-12-23: still too bouncy).
                let spring: Animation = .interpolatingSpring(duration: 0.65, bounce: 0, initialVelocity: max(-5, min(5, relative)))
                withAnimation(spring) {
                    stop = next
                    pull.base = top(next)
                    pull.y = 0
                } completion: {
                    settling = false
                }
                onStopChange(next)
            }
    }
}

/// Something that follows the sheet's position frame by frame, finger or
/// spring: animatable on the stop, reading the live pull itself.
struct PanelReveal: ViewModifier {
    enum Effect {
        /// Fades in from half (none) to full (all there).
        case fade
        /// Sits this far up, over the search bar's room, until full.
        case lift(CGFloat)
        /// Fades out between the bottom stop and resting behind the tab bar.
        case fadeOutBelowPeek
    }

    var base: CGFloat
    let pull: PanelPull
    let height: CGFloat
    let effect: Effect

    func body(content: Content) -> some View {
        let y = (pull.base ?? base) + pull.y
        let half = LogbookView.panelTop(.half, height: height)
        let shown = min(1, max(0, 1 - y / half))
        switch effect {
        case .fade:
            // Grows down from under the title as the list makes room, so
            // the first dive never overlaps it on the way.
            content.opacity(shown).scaleEffect(x: 1, y: max(0.001, shown), anchor: .top)
        case .lift(let slot):
            content.offset(y: -(1 - shown) * slot)
        case .fadeOutBelowPeek:
            let peek = LogbookView.panelTop(.peek, height: height)
            let hidden = LogbookView.panelTop(.hidden, height: height)
            content.opacity(min(1, max(0, (hidden - y) / (hidden - peek))))
        }
    }
}

/// The live drag distance, observed only by what follows the sheet.
@MainActor @Observable
final class PanelPull {
    var y: CGFloat = 0
    /// The stop's top edge, kept here beside the pull so a release changes
    /// both in one update. Split across two updates (the stop in the view,
    /// the pull here), the sheet first sprang back toward the old stop and
    /// then turned for the new one: the bounce on release (2026-12-23).
    var base: CGFloat?
}

/// Moves the sheet: its stop plus the finger's pull, resisting like a
/// scroll view past the top and bottom stops.
private struct PanelOffset: ViewModifier {
    let pull: PanelPull
    let base: CGFloat
    let lowest: CGFloat

    func body(content: Content) -> some View {
        let raw = (pull.base ?? base) + pull.y
        let y = raw < 0 ? raw / 3 : (raw > lowest && base <= lowest ? lowest + (raw - lowest) / 3 : raw)
        content.offset(y: y)
    }
}

/// The sheet's outline: big round top corners, inset from the sides over
/// the globe. Animatable, so the inset slides instead of re-laying out.
private struct PanelShape: Shape {
    var inset: CGFloat
    var radius: CGFloat

    var animatableData: CGFloat {
        get { inset }
        set { inset = newValue }
    }

    func path(in rect: CGRect) -> Path {
        UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius, style: .continuous)
            .path(in: rect.insetBy(dx: inset, dy: 0))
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

/// The next two planned dives above the logged ones.
private struct UpcomingPlans: View {
    let plans: [DivePlan]
    let swipe: RowSwipe
    let open: (PlanLink) -> Void
    let delete: (DivePlan) -> Void
    private static let shown = 2

    var body: some View {
        ForEach(plans.prefix(Self.shown)) { plan in
            Button {
                // With a row swiped open, a tap only closes it.
                if swipe.row == nil { open(.plan(plan.id)) } else { swipe.close() }
            } label: {
                PlanRow(plan: plan, amongDives: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .swipeToDelete(id: plan.id, swipe: swipe) { delete(plan) }
            Divider().padding(.leading, 80)
        }
        if plans.count > Self.shown {
            NavigationLink("All Planned Dives (\(plans.count))", value: PlanLink.all)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
            Divider()
        }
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

#Preview("Empty, dark") {
    LogbookView().environment(AppEnvironment.preview(dives: [])).preferredColorScheme(.dark)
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
