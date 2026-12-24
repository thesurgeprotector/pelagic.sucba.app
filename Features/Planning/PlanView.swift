import SwiftUI
import PelagicKit

/// A planned dive's page: outlook, gas plan, packing list and, after the
/// dive, a draft log. Pro (`divePlanning`); without it plans stay readable.
struct PlanView: View {
    let planID: UUID
    @Environment(AppEnvironment.self) private var env
    @State private var phase = Phase.loading

    private enum Phase {
        case loading
        case loaded(plan: DivePlan, logged: DiveLog?, history: [DiveLog], locker: [GearLockerItem])
        case missing
        case failed(String)
    }

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded(let plan, let logged, let history, let locker):
                PlanPage(plan: plan, logged: logged, history: history, locker: locker)
            case .missing:
                ContentUnavailableView("Plan not found", systemImage: "questionmark.circle", description: Text("It may have been deleted."))
            case .failed(let message):
                ContentUnavailableView {
                    Label("Couldn't open this plan", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again") { load() }
                }
            }
        }
        .task(id: env.dives.revision) { load() }
    }

    private func load() {
        do {
            guard let plan = try env.dives.divePlan(id: planID) else {
                phase = .missing
                return
            }
            let history = try env.dives.allDives()
            phase = .loaded(plan: plan, logged: plan.loggedDiveID.flatMap { id in history.first { $0.id == id } }, history: history, locker: try env.dives.lockerItems())
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}

private struct PlanPage: View {
    let plan: DivePlan
    /// The dive this plan became, if it is still in the log.
    let logged: DiveLog?
    let history: [DiveLog]
    let locker: [GearLockerItem]

    @Environment(AppEnvironment.self) private var env
    @Environment(\.dateTimePreferences) private var dateTime
    @Environment(\.dismiss) private var dismiss
    @State private var report: ForecastService.Report?
    @State private var isLoading = true
    @State private var attempt = 0
    @State private var editing = false
    @State private var logging = false
    @State private var confirmingDelete = false
    @State private var saveError: String?

    private var units: UnitPreferences { env.preferences.units }
    private var canEdit: Bool { env.entitlements.access(to: .divePlanning).canEdit }

    /// The forecast to fetch: place, water and country.
    private struct Lookup: Equatable {
        var coordinate: Coordinate?
        var water: WaterType
        var country: String?
        var attempt: Int
    }

    private var lookup: Lookup {
        Lookup(coordinate: plan.coordinate(registry: env.sites.registry), water: plan.water,
               country: plan.location.countryCode ?? env.sites.registry.site(for: plan.location)?.countryCode, attempt: attempt)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let logged {
                    NavigationLink { DiveDetailView(diveID: logged.id) } label: {
                        Label("Logged. Open the dive", systemImage: "checkmark.circle.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                } else if plan.startTime <= .now {
                    Button { logging = true } label: { Label("Log This Dive", systemImage: "square.and.pencil").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                }
                if !canEdit {
                    ProBadge(text: String(localized: "Planning dives is part of \(Brand.proName). Your plans stay here to read."))
                }
                PlanOutlookCard(plan: plan, outlook: PlanOutlook.make(for: plan, forecast: report?.forecast, alerts: report?.alerts ?? [], registry: env.sites.registry),
                                report: report, isLoading: isLoading, units: units, retry: { attempt += 1 })
                GasPlanCard(plan: plan, usualRMV: GasPlan.usualRMV(in: history), units: units, edit: canEdit ? { editing = true } : nil)
                PackingCard(plan: plan, locker: locker, units: units, canEdit: canEdit, save: save)
                PlanSpeciesCard(plan: plan, history: history)
                if !plan.notes.isEmpty {
                    Card(title: "Notes", systemImage: "note.text") { Text(verbatim: plan.notes).font(.subheadline) }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Planned Dive")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .task(id: lookup) { await loadForecast() }
        .onChange(of: plan.timeZoneIdentifier) { moveToPlaceZone() }
        .sheet(isPresented: $editing) { PlanEditor(plan: plan, mode: .edit, onSave: save) }
        .sheet(isPresented: $logging) { LogDiveView(dive: plan.draftLog(), mode: .new, onSave: log) }
        .confirmationDialog("Delete this plan?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete Plan", role: .destructive, action: delete)
        }
        .alert("Couldn't save", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveError ?? "")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(plan.title ?? String(localized: "Planned dive")).font(.largeTitle.bold())
            Text(dateTime.fullDateAndTime(plan.startTime, timeZone: plan.timeZone)).font(.headline).foregroundStyle(.tint)
            if !plan.location.siteName.isEmpty, !plan.location.placeDescription.isEmpty {
                Text(plan.location.placeDescription).font(.subheadline).foregroundStyle(.secondary)
            }
            if !plan.buddies.isEmpty {
                Label(ListFormatter.localizedString(byJoining: plan.buddies), systemImage: "person.2").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu("More", systemImage: "ellipsis.circle") {
                Button("Edit Plan", systemImage: "pencil") { editing = true }.disabled(!canEdit)
                if logged == nil { Button("Log This Dive", systemImage: "square.and.pencil") { logging = true } }
                Button("Delete Plan", systemImage: "trash", role: .destructive) { confirmingDelete = true }
            }
        }
    }

    private func loadForecast() async {
        defer { if !Task.isCancelled { isLoading = false } }
        report = nil
        guard let coordinate = lookup.coordinate, plan.startTime.addingTimeInterval(DivePlan.upcomingGrace) > .now else { return }
        isLoading = true
        guard let found = try? await env.forecasts.report(at: coordinate, includeSea: plan.water != .fresh, countryCode: lookup.country), !Task.isCancelled else { return }
        report = found
        moveToPlaceZone()
    }

    /// The forecast knows the place's time zone: 9:00 means 9:00 there.
    /// Works from the stored plan, which may have changed while loading.
    private func moveToPlaceZone() {
        guard canEdit, logged == nil, let forecast = report?.forecast, forecast.timeZoneIdentifier != nil,
              let stored = try? env.dives.divePlan(id: plan.id), let placed = stored.placed(in: forecast.timeZone) else { return }
        save(placed)
    }

    private func save(_ plan: DivePlan) {
        do { try env.dives.savePlan(plan) } catch { saveError = error.localizedDescription }
    }

    /// Logging is free; the plan only remembers which dive it became.
    private func log(_ dive: DiveLog) {
        do {
            try env.dives.save(dive)
            var done = plan
            done.loggedDiveID = dive.id
            try env.dives.savePlan(done)
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func delete() {
        do {
            try env.dives.deletePlan(id: plan.id)
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}

private struct PlanPreview: View {
    let env: AppEnvironment
    let plan: DivePlan
    init(_ plan: DivePlan, units: UnitPreferences = .metric, tier: Tier = .pro, forecasts: PreviewForecasts.Mode = .sample) {
        self.plan = plan
        env = .preview(units: units, tier: tier, forecasts: forecasts, plans: [plan])
    }
    var body: some View { NavigationStack { PlanView(planID: plan.id) }.environment(env) }
}

#Preview("Plan") { PlanPreview(SampleForecast.plans()[0]) }
#Preview("Plan, advisory, imperial, dark") { PlanPreview(SampleForecast.plans()[0], units: .imperial, forecasts: .warning).preferredColorScheme(.dark) }
#Preview("Little filled in, no pin") { PlanPreview(SampleForecast.plans()[1]) }
#Preview("Loading") { PlanPreview(SampleForecast.plans()[0], forecasts: .loading) }
#Preview("Offline") { PlanPreview(SampleForecast.plans()[0], forecasts: .offline) }
#Preview("Pro lapsed") { PlanPreview(SampleForecast.plans()[0], tier: .free) }
#Preview("Not found") { NavigationStack { PlanView(planID: UUID()) }.environment(AppEnvironment.preview()) }
