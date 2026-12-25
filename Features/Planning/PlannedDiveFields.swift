import SwiftUI
import PelagicKit

/// Depths and time of one dive. Time left empty is worked out, and shows as
/// the field's hint.
struct PlannedDepthFields: View {
    @Binding var maxDepthMeters: Double?
    @Binding var averageDepthMeters: Double?
    @Binding var durationSeconds: TimeInterval?
    let stage: DiveSchedule.Stage?
    let units: UnitPreferences

    var body: some View {
        MeasureField(title: "Max depth", value: $maxDepthMeters, kind: .length, units: units)
        if let stage { GasDepthWarning(stage: stage, units: units) }
        MeasureField(title: "Average depth", value: $averageDepthMeters, kind: .length, units: units)
        MinutesField(title: "Dive time", seconds: $durationSeconds, placeholder: automatic)
        if let stage {
            if let limit = stage.noStopMinutes.map({ Formatting.duration(Double($0) * 60) }) ?? (stage.hasNoLimit ? PlanText.noLimit : nil) {
                LabeledContent("No-stop limit", value: limit)
            }
            if averageDepthMeters != nil, let limit = stage.noStopMinutesAtMaxDepth {
                LabeledContent("No-stop at max depth", value: Formatting.duration(Double(limit) * 60))
            }
            ForEach(Array(stage.problemsAfterGasDepth.enumerated()), id: \.offset) { _, problem in
                Label(PlanText.problem(problem, stage: stage, units: units), systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
            }
        }
    }

    private var automatic: String? {
        guard let stage, stage.isAutomatic, let seconds = stage.durationSeconds else { return nil }
        return String(localized: "Auto: \(Int(seconds / 60))")
    }
}

/// How deep the chosen mix may go, next to where the mix is picked: red once
/// the planned depth is past it.
struct SafeDepthRow: View {
    let mix: GasMix
    let stage: DiveSchedule.Stage?
    let units: UnitPreferences

    var body: some View {
        if let limit = GasPlan.maxOperatingDepthMeters(for: mix) {
            let isPast = stage?.exceededGasLimitMeters != nil
            LabeledContent {
                Text(Formatting.depthLimit(limit, units)).foregroundStyle(isPast ? .red : .secondary)
            } label: {
                Text("Safe depth (ppO2 1.4)")
                if isPast, let depth = stage?.dive.maxDepthMeters {
                    Text("Your planned \(Formatting.depth(depth, units)) exceeds it.").foregroundStyle(.red)
                }
            }
            .fontWeight(isPast ? .semibold : nil)
        }
    }
}

/// The dives after the first, each opening its own page, and a button for more.
struct MoreDivesSection: View {
    @Binding var draft: DivePlan
    let schedule: DiveSchedule
    let suggestions: DiveSuggestions
    let sites: PastDiveSites
    let units: UnitPreferences

    var body: some View {
        Section {
            ForEach($draft.moreDives) { $dive in
                NavigationLink {
                    PlannedDiveForm(dive: $dive, stage: stage(dive.id), suggestions: suggestions, sites: sites, units: units)
                } label: {
                    row(dive)
                }
            }
            .onDelete { draft.moreDives.remove(atOffsets: $0) }
            Button("Add Another Dive", systemImage: "plus") { draft.addDive() }
        } header: {
            Text("More Dives")
        } footer: {
            Text("Each dive counts what the ones before it left over. Swipe to remove one.")
        }
    }

    private func stage(_ id: UUID) -> DiveSchedule.Stage? { schedule.stages.first { $0.id == id } }

    private func row(_ dive: PlannedDive) -> some View {
        let stage = stage(dive.id)
        let parts = [dive.maxDepthMeters.map { Formatting.depth($0, units) }, stage?.durationSeconds.map(Formatting.duration),
                     String(localized: "after \(Formatting.duration(dive.surfaceIntervalSeconds))")].compactMap { $0 }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text("Dive \(stage?.number ?? 2)")
                if stage?.problems.isEmpty == false {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(stage?.exceededGasLimitMeters == nil ? .orange : .red).accessibilityLabel(Text("Needs a look"))
                }
            }
            if let stage, stage.exceededGasLimitMeters != nil {
                Text(PlanText.exceedsSafeDepth(stage)).font(.subheadline.weight(.semibold)).foregroundStyle(.red)
            }
            Text(parts.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

/// One later dive: break before it, place, depths and tank.
private struct PlannedDiveForm: View {
    @Binding var dive: PlannedDive
    let stage: DiveSchedule.Stage?
    let suggestions: DiveSuggestions
    let sites: PastDiveSites
    let units: UnitPreferences

    var body: some View {
        Form {
            Section {
                MinutesField(title: "Surface interval", seconds: Binding(get: { dive.surfaceIntervalSeconds }, set: { dive.surfaceIntervalSeconds = max(0, $0 ?? 0) }))
                PlannedDepthFields(maxDepthMeters: $dive.maxDepthMeters, averageDepthMeters: $dive.averageDepthMeters, durationSeconds: $dive.durationSeconds, stage: stage, units: units)
            } footer: {
                Text("Leave the dive time empty to have it worked out.")
            }
            Section("Gas") {
                TankPicker(spec: $dive.tank.tank, units: units)
                AirNitroxFields(mix: $dive.tank.mix)
                SafeDepthRow(mix: dive.tank.mix, stage: stage, units: units)
                MeasureField(title: "Start pressure", value: $dive.tank.startPressureBar, kind: .pressure, units: units, suggestion: suggestions.startPressureBar)
            }
            Section("Where") {
                Toggle("At another dive site", isOn: Binding(get: { dive.location != nil }, set: { dive.location = $0 ? DiveLocation() : nil }))
                if dive.location != nil {
                    LocationFields(location: Binding(get: { dive.location ?? DiveLocation() }, set: { dive.location = $0 }), suggestions: suggestions, sites: sites)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Dive \(stage?.number ?? 2)")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Later dive") {
    @Previewable @State var plan = SampleForecast.plans()[0]
    NavigationStack {
        Form { MoreDivesSection(draft: $plan, schedule: DiveSchedule.make(for: plan), suggestions: DiveAutofill.suggestions(from: []), sites: PastDiveSites(dives: []), units: .metric) }
    }
    .environment(AppEnvironment.preview())
}
#Preview("Later dive, dark") {
    @Previewable @State var plan = SampleForecast.plans()[0]
    NavigationStack {
        Form { MoreDivesSection(draft: $plan, schedule: DiveSchedule.make(for: plan), suggestions: DiveAutofill.suggestions(from: []), sites: PastDiveSites(dives: []), units: .imperial) }
    }
    .environment(AppEnvironment.preview())
    .preferredColorScheme(.dark)
}
