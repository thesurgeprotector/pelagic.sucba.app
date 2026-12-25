import SwiftUI
import PelagicKit

/// A plan's page: its dives with their limits and gas, outlook, packing
/// list and, after each dive, a draft log. Pro (`divePlanning`); without it plans stay readable.
struct PlanView: View {
    let planID: UUID
    @Environment(AppEnvironment.self) private var env
    @State private var phase = Phase.loading

    private enum Phase {
        case loading
        case loaded(plan: DivePlan, otherPlans: [DivePlan], history: [DiveLog], locker: [GearLockerItem])
        case missing
        case failed(String)
    }

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded(let plan, let otherPlans, let history, let locker):
                PlanPage(plan: plan, otherPlans: otherPlans, history: history, locker: locker)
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
            phase = .loaded(plan: plan, otherPlans: try env.dives.divePlans(), history: try env.dives.allDives(), locker: try env.dives.lockerItems())
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}

private struct PlanPage: View {
    let plan: DivePlan
    let otherPlans: [DivePlan]
    let history: [DiveLog]
    let locker: [GearLockerItem]

    @Environment(AppEnvironment.self) private var env
    @Environment(\.dateTimePreferences) private var dateTime
    @Environment(\.dismiss) private var dismiss
    @State private var report: ForecastService.Report?
    @State private var isLoading = true
    @State private var attempt = 0
    @State private var editing = false
    @State private var logging: DiveSchedule.Stage?
    /// The dive the gas plan and time chart are about.
    @State private var selectedDive: UUID?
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
        let usualRMV = GasPlan.usualRMV(in: history)
        page(DiveSchedule.make(for: plan, history: history, otherPlans: otherPlans, usualRMV: usualRMV), usualRMV: usualRMV)
    }

    @ViewBuilder
    private func cards(_ schedule: DiveSchedule, next: DiveSchedule.Stage?, usualRMV: Double?) -> some View {
        header
        if schedule.stages.count == 1, let next, next.start <= .now {
            Button { logging = next } label: { Label("Log This Dive", systemImage: "square.and.pencil").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
        }
        if !canEdit {
            ProBadge(text: String(localized: "Planning dives is part of \(Brand.proName). Your plans stay here to read."))
        }
        PlannedDivesCard(plan: plan, schedule: schedule, units: units, edit: canEdit ? { editing = true } : nil, addDive: canEdit && next != nil ? { addDive() } : nil, log: { logging = $0 })
        MaxTimesCard(plan: plan, schedule: schedule, units: units, selected: $selectedDive)
        GasPlanCard(plan: plan, schedule: schedule, usualRMV: usualRMV, units: units, selected: $selectedDive, edit: canEdit ? { editing = true } : nil)
        PlanOutlookCard(plan: plan, outlook: PlanOutlook.make(for: plan, forecast: report?.forecast, alerts: report?.alerts ?? [], registry: env.sites.registry),
                        report: report, isLoading: isLoading, units: units, retry: { attempt += 1 })
        PackingCard(plan: plan, locker: locker, units: units, canEdit: canEdit, save: save)
        PlanSpeciesCard(plan: plan, history: history)
        if !plan.notes.isEmpty {
            Card(title: "Notes", systemImage: "note.text") { Text(verbatim: plan.notes).font(.subheadline) }
        }
    }

    private func page(_ schedule: DiveSchedule, usualRMV: Double?) -> some View {
        let next = schedule.stages.first(where: { !$0.isLogged })
        return ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 16) {
                cards(schedule, next: next, usualRMV: usualRMV)
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Planned Dive")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar(next: next) }
        .task(id: lookup) { await loadForecast() }
        .onChange(of: plan.timeZoneIdentifier) { moveToPlaceZone() }
        .sheet(isPresented: $editing) { PlanEditor(plan: plan, mode: .edit, onSave: save) }
        .sheet(item: $logging) { stage in
            LogDiveView(dive: plan.draftLog(of: stage.dive, start: stage.start), mode: .new) { log($0, as: stage.id) }
        }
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
    private func toolbar(next: DiveSchedule.Stage?) -> some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu("More", systemImage: "ellipsis.circle") {
                Button("Edit Plan", systemImage: "pencil") { editing = true }.disabled(!canEdit)
                if let next {
                    Button(plan.moreDives.isEmpty ? String(localized: "Log This Dive") : String(localized: "Log Dive \(next.number)"), systemImage: "square.and.pencil") { logging = next }
                }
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
        guard canEdit, !plan.dives.contains(where: { $0.loggedDiveID != nil }), let forecast = report?.forecast, forecast.timeZoneIdentifier != nil,
              let stored = try? env.dives.divePlan(id: plan.id), let placed = stored.placed(in: forecast.timeZone) else { return }
        save(placed)
    }

    private func save(_ plan: DivePlan) {
        do { try env.dives.savePlan(plan) } catch { saveError = error.localizedDescription }
    }

    /// Logging is free; the plan only remembers which dives it became.
    private func log(_ dive: DiveLog, as planned: UUID) {
        do {
            try env.dives.save(dive)
            var done = plan
            done.setLogged(dive.id, for: planned)
            try env.dives.savePlan(done)
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func addDive() {
        var changed = plan
        changed.addDive()
        save(changed)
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
