import SwiftUI
import PelagicKit

/// The forecast for the planned hour, with tide, sun, moon and water.
struct PlanOutlookCard: View {
    let plan: DivePlan
    let outlook: PlanOutlook
    let report: ForecastService.Report?
    let isLoading: Bool
    let units: UnitPreferences
    let retry: () -> Void
    @Environment(\.dateTimePreferences) private var dateTime

    var body: some View {
        Card(title: "Outlook", systemImage: "cloud.sun") {
            forecast
            Divider()
            if let water { CardRow("Water", water) }
            CardRow("Slack", slack)
            CardRow("Sunrise", outlook.sun?.sunrise.map { dateTime.time($0, timeZone: plan.timeZone) })
            CardRow("Sunset", outlook.sun?.sunset.map { dateTime.time($0, timeZone: plan.timeZone) })
            CardRow("Entry", outlook.period.map(DiveSkyRows.periodLabel))
            CardRow("Moon", "\(DiveSkyRows.moonLabel(outlook.moon.name)), \(Int((outlook.moon.illumination * 100).rounded()))% lit")
            if !outlook.slacks.isEmpty {
                Text("Slack is shown half an hour either side of high and low tide. At some sites the current turns much earlier or later: ask locally.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let report {
                Divider()
                MarineAlertRows(alerts: outlook.alerts, warnings: report.warnings, timeZone: plan.timeZone, forPlan: true)
                ForecastFootnote(report: report, timeZone: plan.timeZone)
            }
        }
    }

    @ViewBuilder
    private var forecast: some View {
        switch outlook.forecast {
        case .ready(let conditions, let score):
            HStack(spacing: 14) {
                ScoreRing(score: score.score)
                VStack(alignment: .leading, spacing: 3) {
                    Text(DivabilityStyle.title(score.band)).font(.title3.weight(.bold))
                    if let best = outlook.day?.best {
                        Text("Best that day: \(dateTime.time(best.start, timeZone: plan.timeZone)) to \(dateTime.time(best.end, timeZone: plan.timeZone))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            DivabilityReasons(divability: score, conditions: conditions, units: units)
        case .noPlace:
            message("Add a dive site or a map pin to see the forecast, tide and daylight.", "mappin.slash")
        case .notYet(let date):
            message("The forecast reaches this dive on \(dateTime.date(date, timeZone: plan.timeZone)).", "calendar")
        case .past:
            message("This dive's time has passed.", "clock")
        case .unavailable where isLoading:
            HStack(spacing: 10) {
                ProgressView()
                Text("Checking the forecast…").font(.subheadline).foregroundStyle(.secondary)
            }
        case .unavailable:
            message("The forecast couldn't be loaded. It needs a connection.", "wifi.slash")
            Button("Try Again", action: retry).font(.subheadline.weight(.medium))
        }
    }

    private func message(_ text: LocalizedStringKey, _ symbol: String) -> some View {
        Label(text, systemImage: symbol).font(.subheadline).foregroundStyle(.secondary)
    }

    private var water: String? {
        switch outlook.waterTemperature {
        case .forecast(let celsius): Formatting.measure(celsius, .temperature, units)
        case .usual(let low, let high): units.temperatureRangeText(min: low, max: high).map { String(localized: "\($0) (usual range)") }
        case nil: nil
        }
    }

    private var slack: String? {
        let lines = outlook.slacks.map { slack in
            let time = String(localized: "\(dateTime.time(slack.start, timeZone: plan.timeZone)) to \(dateTime.time(slack.end, timeZone: plan.timeZone))")
            return slack.turn.kind == .high ? String(localized: "\(time) (high)") : String(localized: "\(time) (low)")
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}

/// Will the tank last? Gas only, never no-stop or decompression times.
struct GasPlanCard: View {
    let plan: DivePlan
    let usualRMV: Double?
    let units: UnitPreferences
    /// Nil when the plan can't be edited.
    let edit: (() -> Void)?

    var body: some View {
        Card(title: "Gas Plan", systemImage: "aqi.medium", actionTitle: edit == nil ? nil : "Edit", action: edit) {
            CardRow("Tank", plan.tank.hasData ? "\(Formatting.tank(plan.tank.tank, units)), \(Formatting.gas(plan.tank.mix))" : nil)
            CardRow("Depth and time", depthAndTime)
            if plan.isTooDeepForGas, let limit = GasPlan.maxOperatingDepthMeters(for: plan.tank.mix) {
                Label("Too deep for \(Formatting.gas(plan.tank.mix)): its limit is \(Formatting.depth(limit, units)) at a ppO2 of 1.4.", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.red)
            }
            if let gas = plan.gasPlan(usualRMV: usualRMV) {
                Divider()
                Label(gas.isEnough ? "Enough gas, with the reserve left." : "Not enough gas for this plan.",
                      systemImage: gas.isEnough ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(gas.isEnough ? .green : .red)
                CardRow("Expected use", pressure(gas.usedBar))
                CardRow("Expected end", gas.endPressureBar > 0 ? pressure(gas.endPressureBar) : String(localized: "Tank empty before the end"))
                CardRow("Keep in reserve", pressure(gas.reserveBar))
                CardRow("Turn at", gas.turnPressureBar.map(pressure))
                CardRow("Gas lasts", gas.longestDurationSeconds >= 60 ? Formatting.duration((gas.longestDurationSeconds / 60).rounded(.down) * 60) : String(localized: "Tank starts below the reserve"))
                CardRow("Breathing rate", rate)
                Text("The reserve brings two divers up from the deepest point on one tank, breathing hard, and is never under \(pressure(GasPlan.minimumReserveBar)). Turning point is for out-and-back dives.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("To work out the gas, add: \(ListFormatter.localizedString(byJoining: plan.missingForGasPlan(usualRMV: usualRMV).map(Self.name))).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text("Gas only. No-stop and decompression limits come from your dive computer. Check this plan against your training.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var depthAndTime: String? {
        let parts = [plan.maxDepthMeters.map { Formatting.depth($0, units) }, plan.durationSeconds.map(Formatting.duration)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var rate: String? {
        guard let rmv = plan.rmvLitersPerMinute ?? usualRMV else { return nil }
        let number = units.displayVolume(rmv).formatted(.number.precision(.fractionLength(0...(units.volume == .liters ? 1 : 2))))
        let text = "\(number) \(units.volumeSymbol)/min"
        return plan.rmvLitersPerMinute == nil ? String(localized: "\(text) (your usual)") : text
    }

    private func pressure(_ bar: Double) -> String { Formatting.measure(bar, .pressure, units) }

    private static func name(_ need: DivePlan.GasPlanNeed) -> String {
        switch need {
        case .depth: String(localized: "max depth")
        case .time: String(localized: "dive time")
        case .tankSize: String(localized: "tank size")
        case .startPressure: String(localized: "start pressure")
        case .breathingRate: String(localized: "breathing rate")
        }
    }
}

/// The gear as a checklist, plus anything else to bring.
struct PackingCard: View {
    let plan: DivePlan
    let locker: [GearLockerItem]
    let units: UnitPreferences
    let canEdit: Bool
    let save: (DivePlan) -> Void
    @State private var newItem = ""

    var body: some View {
        let items = PackingItem.list(for: plan, locker: locker)
        let done = items.filter { plan.packed.contains($0.id) }.count
        Card(title: "Packing List", systemImage: "checklist", accessory: items.isEmpty ? nil : AnyView(Text("\(done) of \(items.count)").font(.subheadline).foregroundStyle(.secondary))) {
            if items.isEmpty {
                Text("Add gear to the plan and it becomes a checklist here.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(items) { item in row(item) }
            if canEdit {
                HStack {
                    TextField("Add something to bring", text: $newItem).onSubmit(add)
                    Button("Add", action: add).disabled(newItem.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .font(.subheadline)
            }
        }
    }

    private func row(_ item: PackingItem) -> some View {
        let packed = plan.packed.contains(item.id)
        return HStack {
            Button {
                var changed = plan
                if packed { changed.packed.remove(item.id) } else { changed.packed.insert(item.id) }
                save(changed)
            } label: {
                Label {
                    Text(text(item.content)).strikethrough(packed).foregroundStyle(packed ? .secondary : .primary)
                } icon: {
                    Image(systemName: packed ? "checkmark.circle.fill" : "circle").foregroundStyle(packed ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canEdit)
            .accessibilityValue(packed ? Text("Packed") : Text("Not packed"))
            if canEdit, case .extra(let name) = item.content {
                Button("Remove \(name)", systemImage: "xmark") {
                    var changed = plan
                    changed.extraItems.removeAll { $0.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(name) == .orderedSame }
                    changed.packed.remove(item.id)
                    save(changed)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.tertiary)
            }
        }
        .font(.subheadline)
    }

    private func text(_ content: PackingItem.Content) -> String {
        switch content {
        case .suit(let suit): Labels.suit(suit, units: units)
        case .tank(let tank): "\(Formatting.tank(tank.tank, units)), \(Formatting.gas(tank.mix))"
        case .weight(let kilograms): String(localized: "\(Formatting.measure(kilograms, .weight, units)) of weight")
        case .gear(_, let name), .extra(let name): name
        }
    }

    private func add() {
        let name = newItem.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var changed = plan
        changed.extraItems.append(name)
        save(changed)
        newItem = ""
    }
}

/// Species likely at the place in the plan's month. Free, like all species.
struct PlanSpeciesCard: View {
    let plan: DivePlan
    let history: [DiveLog]
    @State private var entries: [SpeciesSiteList.Entry] = []

    var body: some View {
        Group {
            if entries.isEmpty {
                // Keeps the task below attached while there's nothing to show.
                Color.clear.frame(height: 0)
            } else {
                Card(title: "Likely Here That Month", systemImage: "fish") {
                    FlowLayout { ForEach(entries) { Chip(text: $0.profile.commonName) } }
                }
            }
        }
        .task(id: "\(plan.location.siteName)|\(plan.location.coordinate?.latitude ?? 0)|\(plan.location.coordinate?.longitude ?? 0)|\(plan.startTime.timeIntervalSince1970)|\(history.count)") {
            let dive = plan.draftLog(), history = history
            entries = await Task.detached(priority: .userInitiated) { LikelySpecies.list(for: dive, otherDives: history) }.value
        }
    }
}
