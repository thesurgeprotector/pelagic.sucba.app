import SwiftUI
import PelagicKit

/// Make or change a planned dive. Only the time is required.
struct PlanEditor: View {
    enum Mode { case new, edit }

    let mode: Mode
    let onSave: (DivePlan) -> Void
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var draft: DivePlan
    @State private var history: [DiveLog] = []
    @State private var locker: [GearLockerItem] = []
    @State private var otherPlans: [DivePlan] = []
    /// The suggested start, until the diver picks their own.
    @State private var suggestedStart: Date?

    init(plan: DivePlan, mode: Mode, onSave: @escaping (DivePlan) -> Void) {
        self.mode = mode
        self.onSave = onSave
        _draft = State(initialValue: plan)
        _suggestedStart = State(initialValue: mode == .new ? plan.startTime : nil)
    }

    private var units: UnitPreferences { env.preferences.units }

    var body: some View {
        let suggestions = DiveAutofill.suggestions(from: history)
        let sites = PastDiveSites(dives: history)
        let usualRMV = GasPlan.usualRMV(in: history)
        let schedule = DiveSchedule.make(for: draft, history: history, otherPlans: otherPlans, usualRMV: usualRMV)
        NavigationStack {
            Form {
                Section("Where") {
                    LocationFields(location: $draft.location, suggestions: suggestions, sites: sites, fillsOnAppear: mode == .new)
                }
                Section {
                    DatePicker("Entry time", selection: $draft.startTime)
                        .environment(\.timeZone, draft.timeZone)
                } header: {
                    Text("When")
                } footer: {
                    Text("In the dive site's local time.")
                }
                Section {
                    PlannedDepthFields(maxDepthMeters: $draft.maxDepthMeters, averageDepthMeters: $draft.averageDepthMeters, durationSeconds: $draft.durationSeconds, stage: schedule.stages.first, units: units)
                    Picker("Water", selection: $draft.water) {
                        ForEach(WaterType.allCases, id: \.self) { Text(Labels.water($0)).tag($0) }
                    }
                    Picker("Caution", selection: $draft.caution) {
                        Text("Less cautious").tag(DiveCaution.low)
                        Text("Medium").tag(DiveCaution.medium)
                        Text("More cautious").tag(DiveCaution.high)
                    }
                } header: {
                    Text(draft.moreDives.isEmpty ? "Dive" : "Dive 1")
                } footer: {
                    Text("Leave the dive time empty to have it worked out from both depths, your gas and the no-stop limit. Without an average depth the whole dive counts at the max depth, which is the cautious choice.")
                }
                Section {
                    TankPicker(spec: $draft.tank.tank, units: units)
                    AirNitroxFields(mix: $draft.tank.mix)
                    SafeDepthRow(mix: draft.tank.mix, stage: schedule.stages.first, units: units)
                    MeasureField(title: "Start pressure", value: $draft.tank.startPressureBar, kind: .pressure, units: units, suggestion: suggestions.startPressureBar)
                    BreathingRateField(value: $draft.rmvLitersPerMinute, usual: usualRMV, units: units)
                } header: {
                    Text("Gas")
                } footer: {
                    Text("Leave the breathing rate empty to use the usual one from your logged dives.")
                }
                MoreDivesSection(draft: $draft, schedule: schedule, suggestions: suggestions, sites: sites, units: units)
                Section("Gear") {
                    GearFields(gear: $draft.gear, units: units, suggestions: suggestions, locker: lockerContext)
                }
                Section("Buddies and Notes") {
                    NameMenuRow(title: "Buddies", choices: PastPeople(dives: history).buddies, selection: $draft.buddies, multiple: true, addTitle: "Add New Buddy…",
                                placeholder: "Buddy's name", emptyText: "Buddies you dive with show up here. Friends join this list once you add them.")
                    TextField("Notes", text: $draft.notes, axis: .vertical).lineLimit(2...8)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(mode == .new ? "Plan a Dive" : "Edit Plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(draft)
                        dismiss()
                    }
                    .bold()
                }
            }
            .onChange(of: draft.location.coordinate) {
                let untouched = draft.startTime == suggestedStart
                draft = draft.movedToPlace(untouchedStart: untouched)
                if untouched { suggestedStart = draft.startTime }
            }
            .task {
                history = (try? env.dives.allDives()) ?? []
                locker = (try? env.dives.lockerItems()) ?? []
                otherPlans = (try? env.dives.divePlans()) ?? []
            }
        }
    }

    private var lockerContext: GearLockerContext {
        var options: [GearKind: [GearOption]] = [:]
        for kind in GearKind.allCases { options[kind] = GearOptions.options(for: kind, locker: locker, dives: history) }
        return GearLockerContext(options: options, canSave: false, pending: .constant([]))
    }
}

/// Liters or cubic feet a minute at the surface, with the logbook's usual
/// rate as the hint.
private struct BreathingRateField: View {
    @Binding var value: Double?
    let usual: Double?
    let units: UnitPreferences

    var body: some View {
        LabeledContent("Breathing rate (RMV)") {
            HStack(spacing: 4) {
                TextField(usual.map(text) ?? "–", value: shown, format: .number.precision(.fractionLength(0...digits)))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                Text(verbatim: "\(units.volumeSymbol)/min").foregroundStyle(.secondary)
            }
        }
    }

    private var digits: Int { units.volume == .liters ? 1 : 2 }
    private func text(_ liters: Double) -> String {
        units.displayVolume(liters).formatted(.number.precision(.fractionLength(0...digits)))
    }

    private var shown: Binding<Double?> {
        Binding(get: { value.map(units.displayVolume) }, set: { value = $0.map(units.storedVolume) })
    }
}

#Preview("New plan") {
    PlanEditor(plan: .new(history: SampleDives.all, gear: nil), mode: .new) { _ in }
        .environment(AppEnvironment.preview())
}

#Preview("Edit, imperial, dark") {
    PlanEditor(plan: SampleForecast.plans()[0], mode: .edit) { _ in }
        .environment(AppEnvironment.preview(units: .imperial))
        .preferredColorScheme(.dark)
}
