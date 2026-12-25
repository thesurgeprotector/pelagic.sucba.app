import SwiftUI
import PelagicKit

/// The dives of a plan one after the other: time, depth, no-stop limit and
/// oxygen of each, with the breaks between them.
struct PlannedDivesCard: View {
    let plan: DivePlan
    let schedule: DiveSchedule
    let units: UnitPreferences
    /// Nil when the plan can't be edited.
    let edit: (() -> Void)?
    let addDive: (() -> Void)?
    let log: (DiveSchedule.Stage) -> Void

    var body: some View {
        Card(title: schedule.stages.count > 1 ? "Dives" : "Dive", systemImage: "arrow.down.to.line", actionTitle: edit == nil ? nil : "Edit", action: edit) {
            ForEach(schedule.stages) { stage in
                if stage.number > 1 { SurfaceBreak(seconds: stage.surfaceIntervalSeconds) }
                StageRows(stage: stage, plan: plan, isOnly: schedule.stages.count == 1, units: units, log: { log(stage) })
            }
            if let addDive {
                Button("Add Another Dive", systemImage: "plus.circle", action: addDive).font(.subheadline.weight(.medium))
            }
            if schedule.uncountedDives > 0 {
                Label("\(schedule.uncountedDives) dives in the two days before have no depth or time, or used helium. They aren't counted, so the real limits are shorter.", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.orange)
            }
            Text("A planning aid for no-stop dives at sea level, not for altitude: Bühlmann ZH-L16C, \(PlanText.caution(plan.caution)). Dives logged in the two days before count too. Your dive computer and training come first.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct SurfaceBreak: View {
    let seconds: TimeInterval?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "sun.max").foregroundStyle(.orange)
            Text("\(Formatting.duration(seconds ?? 0)) surface interval").foregroundStyle(.secondary)
        }
        .font(.subheadline)
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

private struct StageRows: View {
    let stage: DiveSchedule.Stage
    let plan: DivePlan
    let isOnly: Bool
    let units: UnitPreferences
    let log: () -> Void
    @Environment(\.dateTimePreferences) private var dateTime

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !isOnly { title }
            GasDepthWarning(stage: stage, units: units)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) { figures }.fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 8) { figures }
            }
            if stage.isLogged {
                if let id = stage.dive.loggedDiveID {
                    NavigationLink { DiveDetailView(diveID: id) } label: { Label("Logged. Open the dive", systemImage: "checkmark.circle.fill") }
                        .font(.subheadline.weight(.medium))
                }
            } else {
                details
                ForEach(Array(stage.problemsAfterGasDepth.enumerated()), id: \.offset) { _, problem in
                    Label(PlanText.problem(problem, stage: stage, units: units), systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(problem == .pastRecreationalDepth || problem == .earlierDiveUnknown || problem == .helium ? .orange : .red)
                }
                if !isOnly, stage.start <= .now { Button("Log This Dive", systemImage: "square.and.pencil", action: log).font(.subheadline.weight(.medium)) }
            }
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Dive \(stage.number)").font(.headline)
                Spacer()
                Text(dateTime.time(stage.start, timeZone: plan.timeZone)).font(.subheadline).foregroundStyle(.secondary)
            }
            if let site = stage.dive.location?.siteName, !site.isEmpty {
                Text(verbatim: site).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var figures: some View {
        Figure(label: "Dive time", value: stage.durationSeconds.map(Formatting.duration))
        Figure(label: "Max depth", value: stage.dive.maxDepthMeters.map { Formatting.depth($0, units) }, isPastLimit: stage.exceededGasLimitMeters != nil)
        if !stage.isLogged {
            Figure(label: "No-stop limit", value: PlanText.noStopLimit(stage))
        }
    }

    @ViewBuilder
    private var details: some View {
        if let text = PlanText.timeReason(stage) { Text(text).font(.subheadline).foregroundStyle(.secondary) }
        if let shape = PlanText.shape(stage, units: units) { CardRow("Counted as", shape) }
        CardRow("Average depth", stage.dive.averageDepthMeters.map { Formatting.depth($0, units) })
        CardRow("No-stop at max depth", stage.exceededGasLimitMeters == nil ? stage.noStopMinutesAtMaxDepth.map { Formatting.duration(Double($0) * 60) } : nil)
        CardRow("Gas", stage.dive.maxDepthMeters == nil ? nil : Formatting.gas(stage.dive.tank.mix))
        CardRow("ppO2 at max depth", stage.ppO2.map { $0.formatted(.number.precision(.fractionLength(2))) + " bar" })
        CardRow("Gas limit (ppO2 1.4)", stage.ppO2 == nil ? nil : stage.maxOperatingDepthMeters.map { Formatting.depthLimit($0, units) })
        CardRow("Equivalent air depth", stage.equivalentAirDepthMeters.map { Formatting.depth($0, units) })
    }
}

private struct Figure: View {
    let label: LocalizedStringKey
    let value: String?
    var isPastLimit = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value ?? "–").font(.title2.weight(.bold)).lineLimit(1).foregroundStyle(isPastLimit ? .red : .primary)
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .minimumScaleFactor(0.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The dive is planned deeper than its gas allows. Sits above the figures
/// and by the max depth field, so it can't be missed. Nothing otherwise.
struct GasDepthWarning: View {
    let stage: DiveSchedule.Stage
    let units: UnitPreferences

    var body: some View {
        if let limit = stage.exceededGasLimitMeters {
            VStack(alignment: .leading, spacing: 4) {
                Label(PlanText.exceedsSafeDepth(stage), systemImage: "exclamationmark.octagon.fill").font(.headline).foregroundStyle(.red)
                Text(PlanText.safeDepthDetail(stage, limit: limit, units: units)).font(.subheadline)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.red.opacity(0.6)) }
            .accessibilityElement(children: .combine)
        }
    }
}

extension DiveSchedule.Stage {
    /// Everything else to warn about, after `GasDepthWarning`.
    var problemsAfterGasDepth: [DiveSchedule.Problem] {
        problems.filter { if case .tooDeepForGas = $0 { false } else { true } }
    }
}

/// Words shared by the plan page and the editor.
enum PlanText {
    static var noLimit: String { String(localized: "Over 5 hr") }

    /// Left out past the gas's depth, where a time would read as allowed.
    static func noStopLimit(_ stage: DiveSchedule.Stage) -> String? {
        guard stage.exceededGasLimitMeters == nil else { return nil }
        return stage.noStopMinutes.map { Formatting.duration(Double($0) * 60) } ?? (stage.hasNoLimit ? noLimit : nil)
    }

    static func exceedsSafeDepth(_ stage: DiveSchedule.Stage) -> String {
        String(localized: "Exceeds the safe depth for \(Formatting.gas(stage.dive.tank.mix))")
    }

    static func safeDepthDetail(_ stage: DiveSchedule.Stage, limit: Double, units: UnitPreferences) -> String {
        let depth = Formatting.depth(stage.dive.maxDepthMeters ?? 0, units)
        let oxygen = (stage.ppO2 ?? 0).formatted(.number.precision(.fractionLength(2)))
        return String(localized: "The limit is \(Formatting.depthLimit(limit, units)), at a ppO2 of 1.4. You planned \(depth), a ppO2 of \(oxygen). Plan a shallower dive or a mix with less oxygen.")
    }

    static func caution(_ caution: DiveCaution) -> String {
        let factor = Int((caution.gradientFactor * 100).rounded())
        return switch caution {
        case .low: String(localized: "less cautious (gradient factor \(factor))")
        case .medium: String(localized: "medium caution (gradient factor \(factor))")
        case .high: String(localized: "more cautious (gradient factor \(factor))")
        }
    }

    /// Why the dive is as long as it is, or what is missing to say.
    static func timeReason(_ stage: DiveSchedule.Stage) -> String? {
        guard stage.isAutomatic else { return nil }
        if stage.dive.maxDepthMeters == nil { return String(localized: "Add a max depth, and an average if you know it, to work out the dive time.") }
        if stage.exceededGasLimitMeters != nil { return String(localized: "No dive time is worked out past the safe depth.") }
        switch stage.limitedBy {
        case .noStop: return String(localized: "Time set by the no-stop limit, with a tenth kept in hand.")
        case .gas: return String(localized: "Time set by your gas, with the reserve kept.")
        case nil: return stage.hasNoLimit ? String(localized: "The no-stop limit won't end this dive. Add the tank, start pressure and breathing rate to get a time from your gas.") : nil
        }
    }

    /// "11 min at 30 m, then around 12 m".
    static func shape(_ stage: DiveSchedule.Stage, units: UnitPreferences) -> String? {
        guard let deep = stage.dive.maxDepthMeters, let seconds = stage.durationSeconds else { return nil }
        let levels = DiveShape(maxDepthMeters: deep, averageDepthMeters: stage.dive.averageDepthMeters).levels
        guard levels.count == 2 else { return String(localized: "The whole dive at \(Formatting.depth(deep, units))") }
        let minutes = Formatting.duration((seconds * levels[0].share / 60).rounded() * 60)
        return String(localized: "\(minutes) at \(Formatting.depth(deep, units)), then around \(Formatting.depth(levels[1].depthMeters, units))")
    }

    static func problem(_ problem: DiveSchedule.Problem, stage: DiveSchedule.Stage, units: UnitPreferences) -> String {
        let gas = Formatting.gas(stage.dive.tank.mix)
        switch problem {
        case .tooDeepForGas(let limit): return "\(exceedsSafeDepth(stage)). \(safeDepthDetail(stage, limit: limit, units: units))"
        case .pastRecreationalDepth: return String(localized: "Deeper than \(Formatting.depth(units.depth == .metric ? 40 : UnitConversion.meters(fromFeet: 130), units)), the usual limit for recreational diving.")
        case .helium: return String(localized: "These limits cover air and nitrox only, not \(gas).")
        case .pastNoStopLimit:
            guard let needed = stage.neededSurfaceIntervalSeconds else { return String(localized: "Longer than the no-stop limit. Plan a shorter or shallower dive.") }
            return String(localized: "Longer than the no-stop limit. It would fit after a surface interval of \(Formatting.duration(needed)).")
        case .notEnoughGas: return String(localized: "Not enough gas to keep the reserve.")
        case .noTimeLeft: return String(localized: "No time left at this depth. Plan a longer surface interval or a shallower dive.")
        case .earlierDiveUnknown: return String(localized: "The dive before this one has no dive time yet, so this one's limits can't be worked out.")
        }
    }
}

/// The longest no-stop time at every meter or every 5 ft, like a dive table,
/// for one dive's gas and what the dives before it left over.
struct MaxTimesCard: View {
    let plan: DivePlan
    let schedule: DiveSchedule
    let units: UnitPreferences
    @Binding var selected: UUID?
    @State private var showsAll = false

    private var stage: DiveSchedule.Stage? { schedule.stages.first { $0.id == selected && !$0.isLogged } ?? schedule.stages.first { !$0.isLogged } }

    var body: some View {
        if let stage {
            Card(title: "Max Time by Depth", systemImage: "tablecells") {
                DivePickerRow(stages: schedule.stages.filter { !$0.isLogged }, selected: $selected)
                if let tissues = stage.tissues, let chart = NoStopChart.make(for: stage.dive.tank.mix, after: tissues, water: plan.water, caution: plan.caution, in: units.depth), !chart.rows.isEmpty {
                    content(chart, stage: stage)
                } else {
                    Text(stage.tissues == nil ? "The dive before this one has no dive time yet, so this one's times can't be worked out." : "There is no chart for this gas.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if stage.exceededGasLimitMeters != nil, let depth = stage.dive.maxDepthMeters { PastLimitRow(depthMeters: depth, ppO2: stage.ppO2, units: units) }
                }
            }
        }
    }

    @ViewBuilder
    private func content(_ chart: NoStopChart, stage: DiveSchedule.Stage) -> some View {
        // The planned depth reads its times from the next deeper row, as on a dive table.
        let planned = stage.dive.maxDepthMeters.flatMap { depth in chart.rows.first { $0.depthMeters >= depth - 0.05 }?.id }
        let isRepeat = chart.rows.contains { $0.minutes != $0.restedMinutes }
        let isPastLimit = stage.exceededGasLimitMeters != nil
        // Past the gas's limit, the rows just above the limit matter most.
        let shortened = rows(chart, around: isPastLimit ? chart.rows.last?.id : planned)
        Text(isRepeat ? "\(Formatting.gas(stage.dive.tank.mix)), after the dives before it" : "\(Formatting.gas(stage.dive.tank.mix)), first dive")
            .font(.subheadline)
            .foregroundStyle(.secondary)
        VStack(spacing: 0) {
            MaxTimeColumns {
                Text("Depth")
            } bar: {
                Color.clear.frame(height: 1)
            } minutes: {
                Text("Minutes")
            } oxygen: {
                Text("ppO2")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.bottom, 4)
            ForEach(showsAll ? chart.rows : shortened) { row in
                MaxTimeRow(row: row, isPlanned: row.id == planned && !isPastLimit, units: units)
            }
            if isPastLimit, let depth = stage.dive.maxDepthMeters { PastLimitRow(depthMeters: depth, ppO2: stage.ppO2, units: units) }
        }
        if shortened.count < chart.rows.count {
            Button(showsAll ? "Show Less" : "Show All Depths") { withAnimation { showsAll.toggle() } }.font(.subheadline.weight(.medium))
        }
        if let limit = chart.gasLimitMeters {
            Text("Times stop at \(Formatting.depthLimit(limit, units)), the safe depth for \(Formatting.gas(stage.dive.tank.mix)) (ppO2 1.4).").font(.caption).foregroundStyle(.secondary)
        }
        Text("Minutes for a dive spent entirely at that depth, from leaving the surface to starting up.\(isRepeat ? String(localized: " The pale bar is a first dive's time.") : "")")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    /// Seven rows around the planned depth, or the first seven.
    private func rows(_ chart: NoStopChart, around planned: Double?) -> [NoStopChart.Row] {
        let count = 7
        guard chart.rows.count > count else { return chart.rows }
        let middle = planned.flatMap { id in chart.rows.firstIndex { $0.id == id } } ?? 0
        let first = min(max(0, middle - count / 2), chart.rows.count - count)
        return Array(chart.rows[first..<(first + count)])
    }
}

/// One line of the chart. Column widths grow with the text size.
private struct MaxTimeColumns<Depth: View, Bar: View, Minutes: View, Oxygen: View>: View {
    let depth: Depth
    let bar: Bar
    let minutes: Minutes
    let oxygen: Oxygen
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .subheadline) private var depthWidth = 56.0
    @ScaledMetric(relativeTo: .subheadline) private var minutesWidth = 52.0
    @ScaledMetric(relativeTo: .subheadline) private var oxygenWidth = 40.0

    init(@ViewBuilder depth: () -> Depth, @ViewBuilder bar: () -> Bar, @ViewBuilder minutes: () -> Minutes, @ViewBuilder oxygen: () -> Oxygen) {
        self.depth = depth()
        self.bar = bar()
        self.minutes = minutes()
        self.oxygen = oxygen()
    }

    var body: some View {
        HStack(spacing: 10) {
            if textSize.isAccessibilitySize {
                // No room for the bar: three equal columns of numbers.
                depth.frame(maxWidth: .infinity, alignment: .leading)
                minutes.frame(maxWidth: .infinity, alignment: .trailing)
                oxygen.frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                depth.frame(width: depthWidth, alignment: .leading)
                bar.frame(maxWidth: .infinity)
                minutes.frame(width: minutesWidth, alignment: .trailing)
                oxygen.frame(width: oxygenWidth, alignment: .trailing)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }
}

/// The planned depth when it is past the gas's limit, in place of a time.
private struct PastLimitRow: View {
    let depthMeters: Double
    let ppO2: Double?
    let units: UnitPreferences
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // The largest text sizes have no room for one line.
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Text(Formatting.depth(depthMeters, units)).monospacedDigit()
            Label("Exceeds safe depth", systemImage: "exclamationmark.octagon.fill").frame(maxWidth: .infinity, alignment: .leading)
            if let ppO2 {
                let oxygen = ppO2.formatted(.number.precision(.fractionLength(2)))
                Text(verbatim: textSize.isAccessibilitySize ? "ppO2 \(oxygen)" : oxygen).monospacedDigit()
            }
        }
        .font(.subheadline.weight(.bold))
        .foregroundStyle(.red)
        .padding(.vertical, 6)
        .background { RoundedRectangle(cornerRadius: 6).fill(.red.opacity(0.12)).padding(.horizontal, -6) }
        .accessibilityElement(children: .combine)
    }
}

private struct MaxTimeRow: View {
    let row: NoStopChart.Row
    let isPlanned: Bool
    let units: UnitPreferences

    /// The bars' full width. Longer times fill it.
    private static let scale = 120.0

    var body: some View {
        MaxTimeColumns {
            Text(Formatting.depth(row.depthMeters, units)).monospacedDigit()
        } bar: {
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.accentColor.opacity(0.2)).frame(width: width(row.restedMinutes, in: space.size.width))
                    Capsule().fill(.tint).frame(width: width(row.minutes, in: space.size.width))
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        } minutes: {
            Text(row.minutes.map { $0.formatted() } ?? "300+").monospacedDigit()
        } oxygen: {
            Text(row.ppO2.formatted(.number.precision(.fractionLength(2)))).monospacedDigit().foregroundStyle(.secondary)
        }
        .font(.subheadline.weight(isPlanned ? .bold : .regular))
        .padding(.vertical, 5)
        .background { if isPlanned { RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.12)).padding(.horizontal, -6) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(spoken))
        .accessibilityAddTraits(isPlanned ? .isSelected : [])
    }

    private var spoken: String {
        let time = row.minutes.map { String(localized: "\($0) minutes") } ?? String(localized: "300 minutes or more")
        return String(localized: "\(Formatting.depth(row.depthMeters, units)), \(time), ppO2 \(row.ppO2.formatted(.number.precision(.fractionLength(2))))")
    }

    private func width(_ minutes: Int?, in full: CGFloat) -> CGFloat {
        full * min(1, Double(minutes ?? Int(Self.scale)) / Self.scale)
    }
}

/// Which dive a card is about. Nothing for a single dive.
struct DivePickerRow: View {
    let stages: [DiveSchedule.Stage]
    @Binding var selected: UUID?

    var body: some View {
        if stages.count > 1 {
            Picker("Dive", selection: Binding(get: { stages.contains { $0.id == selected } ? selected : stages.first?.id }, set: { selected = $0 })) {
                ForEach(stages) { Text("Dive \($0.number)").tag(Optional($0.id)) }
            }
            .pickerStyle(.segmented)
        }
    }
}

private struct DiveCardsPreview: View {
    let plan: DivePlan
    var units = UnitPreferences.metric
    @State private var selected: UUID?
    var body: some View {
        let schedule = DiveSchedule.make(for: plan)
        NavigationStack {
            ScrollView {
                PlannedDivesCard(plan: plan, schedule: schedule, units: units, edit: {}, addDive: {}, log: { _ in })
                MaxTimesCard(plan: plan, schedule: schedule, units: units, selected: $selected)
            }
            .padding()
        }
    }
}

#Preview("Two dives") { DiveCardsPreview(plan: SampleForecast.plans()[0]) }
#Preview("Two dives, imperial, dark") { DiveCardsPreview(plan: SampleForecast.plans()[0], units: .imperial).preferredColorScheme(.dark) }
#Preview("Past the gas's depth") { DiveCardsPreview(plan: SampleForecast.tooDeepPlan()) }
#Preview("Past the gas's depth, imperial, dark") { DiveCardsPreview(plan: SampleForecast.tooDeepPlan(), units: .imperial).preferredColorScheme(.dark) }
#Preview("No depth yet") { DiveCardsPreview(plan: SampleForecast.plans()[1]) }
