import SwiftUI
import PelagicKit

/// Links to planning screens inside the Dive Log's stack.
enum PlanLink: Hashable, Identifiable {
    case all
    case plan(UUID)
    var id: Self { self }

    @MainActor @ViewBuilder var destination: some View {
        switch self {
        case .all: PlannedDivesView()
        case .plan(let id): PlanView(planID: id)
        }
    }
}

/// Every planned dive: coming up, then past and logged ones.
struct PlannedDivesView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var plans: [DivePlan]?
    @State private var loadError: String?
    @State private var newPlan: DivePlan?
    @State private var opened: PlanLink?
    /// The plan swiped to delete.
    @State private var deleting: DivePlan?

    private var canEdit: Bool { env.entitlements.access(to: .divePlanning).canEdit }

    var body: some View {
        Group {
            if let loadError {
                ContentUnavailableView {
                    Label("Couldn't load your plans", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(loadError)
                } actions: {
                    Button("Try Again") { reload() }
                }
            } else if let plans {
                if plans.isEmpty { empty } else { list(plans) }
            } else {
                ProgressView("Loading plans…")
            }
        }
        .navigationTitle("Planned Dives")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Plan a Dive", systemImage: "plus") { newPlan = env.newPlan() }.disabled(!canEdit)
            }
        }
        .task(id: env.dives.revision) { reload() }
        .planEditor($newPlan) { opened = .plan($0) }
        .navigationDestination(item: $opened) { $0.destination }
        .deletingPlan($deleting)
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("No planned dives", systemImage: "calendar.badge.plus")
        } description: {
            if canEdit {
                Text("Plan a dive to see its dive time and limits, forecast, gas and packing list.")
            } else {
                Text("Planning dives is part of \(Brand.proName).")
            }
        } actions: {
            if canEdit { Button("Plan a Dive") { newPlan = env.newPlan() }.buttonStyle(.borderedProminent) }
        }
    }

    private func list(_ plans: [DivePlan]) -> some View {
        List {
            if !canEdit {
                ProBadge(text: String(localized: "Planning dives is part of \(Brand.proName). Your plans stay here to read."))
            }
            section("Coming Up", DivePlan.upcoming(plans))
            section("Past", DivePlan.past(plans))
        }
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, _ plans: [DivePlan]) -> some View {
        if !plans.isEmpty {
            Section(title) {
                ForEach(plans) { plan in
                    NavigationLink { PlanView(planID: plan.id) } label: { PlanRow(plan: plan) }
                        .swipeActions(allowsFullSwipe: false) {
                            // No destructive role: it would take the row away
                            // before the diver has answered.
                            Button("Delete", systemImage: "trash") { deleting = plan }.tint(.red)
                        }
                }
            }
        }
    }

    private func reload() {
        do {
            plans = try env.dives.divePlans()
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }
}

struct PlanRow: View {
    let plan: DivePlan
    /// In the dive list: lines up with logged dives and says it's a plan.
    var amongDives = false
    @Environment(\.dateTimePreferences) private var dateTime

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: plan.isLogged ? "checkmark.circle.fill" : "calendar")
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(minWidth: amongDives ? 44 : 32, alignment: amongDives ? .leading : .center)
                .accessibilityLabel(plan.isLogged ? Text("Logged") : Text("Planned"))
            VStack(alignment: .leading, spacing: 2) {
                Text(plan.title ?? String(localized: "Planned dive")).font(.headline)
                Text(amongDives ? String(localized: "Planned · \(when)") : when).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var when: String { dateTime.dateAndTime(plan.startTime, timeZone: plan.timeZone) }
}

extension AppEnvironment {
    /// A new plan with the diver's usual setup and the gear a new dive
    /// would start with.
    func newPlan(at location: DiveLocation = DiveLocation(), water: WaterType? = nil) -> DivePlan {
        let history = (try? dives.allDives()) ?? []
        let gear = GearDefaults.startingGear(on: .now, history: history, settings: preferences.gear, locker: try? dives.lockerItems())?.gear
        var plan = DivePlan.new(at: location, history: history, gear: gear)
        if let water { plan.water = water }
        return plan
    }
}

extension View {
    /// Deletes the plan set here, after asking if the diver wants to be
    /// asked. For rows swiped to delete; the plan page always asks.
    func deletingPlan(_ plan: Binding<DivePlan?>) -> some View {
        modifier(PlanDeletion(plan: plan))
    }

    /// The editor for a new plan. `saved` gets its id once it is stored.
    func planEditor(_ plan: Binding<DivePlan?>, saved: @escaping (UUID) -> Void) -> some View {
        modifier(NewPlanSheet(plan: plan, saved: saved))
    }
}

private struct PlanDeletion: ViewModifier {
    @Binding var plan: DivePlan?
    @Environment(AppEnvironment.self) private var env
    @State private var asking = false
    @State private var deleteError: String?

    func body(content: Content) -> some View {
        content
            .onChange(of: plan?.id) {
                guard let plan else { return }
                if env.preferences.confirmSwipeDelete { asking = true } else { delete(plan) }
            }
            .onChange(of: asking) { if !asking { plan = nil } }
            .confirmationDialog("Delete this plan?", isPresented: $asking, titleVisibility: .visible, presenting: plan) { plan in
                Button("Delete", role: .destructive) { delete(plan) }
                Button("Delete and Don't Remind Me Again", role: .destructive) {
                    env.preferences.confirmSwipeDelete = false
                    delete(plan)
                }
            } message: { plan in
                Text("\(plan.title ?? String(localized: "Planned dive")), \(env.preferences.dateTime.date(plan.startTime, timeZone: plan.timeZone)). Dives you logged from it stay in your log.")
            }
            .alert("Couldn't delete the plan", isPresented: Binding(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } }), presenting: deleteError) { _ in
                Button("OK", role: .cancel) {}
            } message: { Text($0) }
    }

    private func delete(_ deleted: DivePlan) {
        do {
            try env.dives.deletePlan(id: deleted.id)
        } catch {
            deleteError = error.localizedDescription
        }
        plan = nil
    }
}

private struct NewPlanSheet: ViewModifier {
    @Binding var plan: DivePlan?
    let saved: (UUID) -> Void
    @Environment(AppEnvironment.self) private var env
    @State private var saveError: String?

    func body(content: Content) -> some View {
        content
            .sheet(item: $plan) { plan in
                PlanEditor(plan: plan, mode: .new) { made in
                    do {
                        try env.dives.savePlan(made)
                        saved(made.id)
                    } catch {
                        saveError = error.localizedDescription
                    }
                }
            }
            .alert("Couldn't save the plan", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "")
            }
    }
}

#Preview("Plans") {
    NavigationStack { PlannedDivesView() }.environment(AppEnvironment.preview(plans: SampleForecast.plans()))
}
#Preview("Empty, dark") {
    NavigationStack { PlannedDivesView() }.environment(AppEnvironment.preview()).preferredColorScheme(.dark)
}
#Preview("Empty, free") {
    NavigationStack { PlannedDivesView() }.environment(AppEnvironment.preview(tier: .free))
}
#Preview("Pro lapsed") {
    NavigationStack { PlannedDivesView() }.environment(AppEnvironment.preview(tier: .free, plans: SampleForecast.plans()))
}
