import SwiftUI
import PelagicKit

/// The dive page. Opens right after saving a new dive, with prompts to add
/// what is still missing (location, gear, buddies, notes).
struct DiveDetailView: View {
    let diveID: UUID
    @Environment(AppEnvironment.self) private var env
    @State private var phase: Phase
    /// Previews pin a phase (loading, error) instead of reading the store.
    private let pinned: Bool

    init(diveID: UUID, previewPhase: Phase? = nil) {
        self.diveID = diveID
        self._phase = State(initialValue: previewPhase ?? .loading)
        self.pinned = previewPhase != nil
    }

    enum Phase {
        case loading
        case loaded(dive: DiveLog, number: Int?, all: [DiveLog])
        case missing
        case failed(String)
    }

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded(let dive, let number, let all):
                DivePage(dive: dive, number: number, allDives: all)
            case .missing:
                ContentUnavailableView("Dive not found", systemImage: "questionmark.circle", description: Text("It may have been deleted."))
            case .failed(let message):
                ContentUnavailableView {
                    Label("Couldn't open this dive", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again") { load() }
                }
            }
        }
        // Loaded before the first frame, so the push slides in the page
        // itself rather than a spinner that is then swapped out mid-slide.
        .onAppear { if !pinned, case .loading = phase { load() } }
        .task(id: env.dives.revision) {
            if !pinned, loadedRevision != env.dives.revision { load() }
        }
    }

    @State private var loadedRevision: Int?

    private func load() {
        loadedRevision = env.dives.revision
        do {
            guard let dive = try env.dives.dive(id: diveID) else {
                phase = .missing
                return
            }
            phase = .loaded(dive: dive, number: try env.dives.numbers(automatic: env.preferences.logAutomation.diveNumbers)[dive.id], all: try env.dives.allDives())
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}

/// The loaded page: map hero, stats, profile, then one card per part of
/// the dive. Cards with nothing logged become "Add" prompts.
private struct DivePage: View {
    let dive: DiveLog
    let number: Int?
    let allDives: [DiveLog]

    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var editRequest: EditRequest?
    @State private var confirmingDelete = false
    @State private var showingMap = false
    @State private var saveError: String?
    @State private var showsAllCards = false

    private var units: UnitPreferences { env.preferences.units }
    private var otherDives: [DiveLog] { allDives.filter { $0.id != dive.id } }
    private var automation: LogAutomationSettings { env.preferences.logAutomation }

    /// Sun, moon and tide. Sun and moon are worked out fresh, so they are
    /// Pro (conditions); a tide already looked up stays visible either way.
    private var sky: DiveSky? {
        var settings = automation
        let isPro = env.entitlements.access(to: .conditions).canEdit
        if !isPro {
            settings.sunTags = false
            settings.moonPhase = false
        }
        guard var sky = DiveSky.make(for: dive, settings: settings) else { return nil }
        if !isPro {
            sky.missingTide = nil
            if sky.tide == nil { return nil }
        }
        return sky
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                StretchyHeader(height: DiveHero.height) {
                    DiveHero(dive: dive, number: number, openMap: { showingMap = true }, addLocation: { edit(.location) })
                }
                VStack(spacing: 12) {
                    if let saveError {
                        Label(saveError, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    cards
                    if showsAllCards { deleteButton }
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 32)
            }
        }
        .task {
            guard !showsAllCards else { return }
            try? await Task.sleep(for: .milliseconds(380))
            showsAllCards = true
        }
        .scrollDismissesKeyboard(.interactively)
        // The tab bar stays, so going back never re-lays out the Dive Log
        // under the slide (Serge, 2026-12-19: Back must be immediate).
        .background(Color(.systemGroupedBackground))
        .ignoresSafeArea(edges: .top)
        // Its own state, so passing the hero redraws only the bar, not
        // every card (that redraw was the stall while scrolling, 2026-12-19).
        .modifier(HeroTitleBar(title: dive.displayTitle ?? String(localized: "Dive")))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { editRequest = EditRequest(section: nil) }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
            }
        }
        .sheet(item: $editRequest) { request in
            LogDiveView(dive: dive, mode: .edit, focus: request.section) { updated in
                save(updated)
            }
        }
        .sheet(isPresented: $showingMap) { DiveMapSheet(location: dive.location) }
        .confirmationDialog("Delete this dive?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { delete() }
        } message: {
            Text("Dives after it that are numbered automatically will move up by one.")
        }
    }

    /// Cards in the order chosen in Settings (Dive Page).
    private var cards: some View {
        // The first two cards come with the page; the rest are built just
        // after the push, below the fold, so opening a dive doesn't stall.
        let visible = env.preferences.divePage.visibleCards
        return ForEach(showsAllCards ? visible : Array(visible.prefix(2))) { card in
            // Species' search suggestions float over the cards below it.
            self.card(card).zIndex(card == .species ? 1 : 0)
        }
    }

    @ViewBuilder
    private func card(_ card: DivePageLayout.Card) -> some View {
        switch card {
        case .stats:
            DiveStatsGrid(dive: dive, stats: env.preferences.divePage.stats, units: units, surfaceInterval: SurfaceInterval.seconds(for: dive, in: allDives, automatic: automation.surfaceInterval), showsConsumption: automation.gasConsumption)
        case .profile:
            if let profile = DiveProfile.make(for: dive) {
                DiveProfileCard(
                    profile: profile,
                    tanks: dive.gas.tanks,
                    units: units,
                    ascentLimit: env.preferences.ascentRateLimitMetersPerMinute,
                    access: env.entitlements.access(to: .profileChart),
                    settings: Binding(get: { env.preferences.profileChart }, set: { env.preferences.profileChart = $0 })
                )
            } else {
                AddCard(title: "Add depth and time for a profile", systemImage: "chart.xyaxis.line") { edit(.details) }
            }
        case .gas:
            GasCard(dive: dive, units: units, showsGasUsed: automation.gasConsumption) { edit(.gas) }
        case .gear:
            if dive.gear == DiveGear() {
                AddCard(title: "Add gear", systemImage: "backpack") { edit(.gear) }
            } else {
                GearCard(gear: dive.gear, units: units) { edit(.gear) }
            }
        case .diveType:
            DetailsCard(dive: dive, units: units) { edit(.details) }
        case .conditions:
            ConditionsCard(environment: dive.environment, units: units, timeZone: dive.timeZone, sky: sky) { edit(.environment) }
        case .photos:
            DivePhotosCard(dive: dive, access: env.entitlements.access(to: .photos), store: env.photos, save: save)
        case .species:
            DiveSpeciesCard(dive: dive, otherDives: otherDives, showsLikely: automation.likelySpecies, save: save)
        case .buddies:
            if dive.people == DivePeople() {
                AddCard(title: "Add buddies", systemImage: "person.2") { edit(.people) }
            } else {
                BuddiesCard(people: dive.people, certifications: env.diver.profile.certifications) { edit(.people) }
            }
        case .notes:
            if dive.notes == DiveNotes() {
                AddCard(title: "Add notes and rating", systemImage: "note.text") { edit(.notes) }
            } else {
                NotesCard(notes: dive.notes) { edit(.notes) }
            }
        case .site:
            if dive.location.isEmpty {
                AddCard(title: "Add location", systemImage: "mappin.and.ellipse") { edit(.location) }
            } else {
                SiteCard(location: dive.location) { edit(.location) }
            }
        }
    }

    private var deleteButton: some View {
        Button("Delete Dive", role: .destructive) { confirmingDelete = true }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.top, 12)
    }

    private func edit(_ section: LogSection) {
        editRequest = EditRequest(section: section)
    }

    private func save(_ updated: DiveLog) {
        do {
            try env.dives.save(updated)
            saveError = nil
        } catch {
            saveError = String(localized: "Couldn't save: \(error.localizedDescription)")
        }
    }

    private func delete() {
        do {
            for photo in dive.photos { try? env.photos.delete(id: photo.id) }
            try env.dives.delete(id: dive.id)
            dismiss()
        } catch {
            saveError = String(localized: "Couldn't delete: \(error.localizedDescription)")
        }
    }
}

/// Which section the edit sheet opens on (nil: none expanded).
private struct EditRequest: Identifiable {
    let section: LogSection?
    var id: String { section?.rawValue ?? "all" }
}

/// The navigation bar over the dive page: clear over the hero, then with
/// its background and the dive's title once the hero has scrolled under it.
private struct HeroTitleBar: ViewModifier {
    let title: String
    @State private var pastHero = false

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top > DiveHero.height - 100
            } action: { _, past in
                withAnimation(.easeInOut(duration: 0.2)) { pastHero = past }
            }
            .toolbarBackground(pastHero ? .visible : .hidden, for: .navigationBar)
            .navigationTitle(pastHero ? title : "")
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// A header that stretches when the page is pulled down, Slopes-style.
/// Done as a visual effect, so scrolling never rebuilds the hero's map.
private struct StretchyHeader<Content: View>: View {
    let height: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .visualEffect { view, proxy in
                let pull = max(0, proxy.frame(in: .scrollView).minY)
                return view.scaleEffect(1 + pull / height, anchor: .bottom)
            }
    }
}

#Preview("Full dive") {
    NavigationStack { DiveDetailView(diveID: SampleDives.morningReef.id) }
        .environment(AppEnvironment.preview())
}

#Preview("Computer dive, dark") {
    NavigationStack { DiveDetailView(diveID: SampleDives.computerLogged.id) }
        .environment(AppEnvironment.preview(dives: SampleDives.all + [SampleDives.computerLogged]))
        .preferredColorScheme(.dark)
}

#Preview("Free tier, imperial") {
    NavigationStack { DiveDetailView(diveID: SampleDives.morningReef.id) }
        .environment(AppEnvironment.preview(units: .imperial, tier: .free))
}

#Preview("Just logged, dark") {
    NavigationStack { DiveDetailView(diveID: SampleDives.blank.id) }
        .environment(AppEnvironment.preview(dives: [SampleDives.blank]))
        .preferredColorScheme(.dark)
}

#Preview("Loading") {
    NavigationStack { DiveDetailView(diveID: UUID(), previewPhase: .loading) }
        .environment(AppEnvironment.preview())
}

#Preview("Error, dark") {
    NavigationStack { DiveDetailView(diveID: UUID(), previewPhase: .failed("The logbook file could not be read.")) }
        .environment(AppEnvironment.preview())
        .preferredColorScheme(.dark)
}

#Preview("Missing") {
    NavigationStack { DiveDetailView(diveID: UUID()) }
        .environment(AppEnvironment.preview(dives: []))
}
