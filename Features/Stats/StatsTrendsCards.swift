import SwiftUI
import Charts
import PelagicKit

/// Stamps on the Stats page (Serge, 2026-12-15): one button opens the
/// stamps, where the passport is one tap away.
struct StatsStampsCard: View {
    let stamps: [Stamp]

    var body: some View {
        let summary = StampSummary(stamps)
        let recent = stamps.filter(\.isEarned)
            .sorted { ($0.earnedOn ?? .distantPast) > ($1.earnedOn ?? .distantPast) }
            .prefix(4)
        NavigationLink { StampsView() } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Stamps & Passport", systemImage: "seal")
                        .font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                if recent.isEmpty {
                    Text("Log a dive to earn your first stamp.")
                        .font(.subheadline).foregroundStyle(.secondary)
                } else {
                    HStack(alignment: .center, spacing: 10) {
                        ForEach(Array(recent)) { stamp in
                            StampArtwork(stamp: stamp, width: 64)
                                .frame(width: 70, height: 70)
                                .rotationEffect(.degrees((stamp.seeded(3) - 0.5) * 12))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    BigNumber(value: "\(summary.earned)", caption: "stamped")
                    BigNumber(value: "\(max(0, summary.total - summary.earned))", caption: "to go")
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Trends: is the diver getting better? Earliest dives against the latest
/// ones (`DiveTrends`). The verdicts are free; the charts are Pro.
struct TrendsCard: View {
    let dives: [DiveLog]
    let units: UnitPreferences
    let access: FeatureAccess
    @State private var selected: DiveTrends.Metric?

    var body: some View {
        let trends = DiveTrends.trends(for: dives)
        StatsCard(title: "Trends", systemImage: "chart.line.uptrend.xyaxis") {
            if trends.isEmpty {
                Text("Trends show once you have \(DiveTrends.minimumDives) dives with the same detail logged, such as tank pressures or a dive computer profile.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Text("Your first dives against your latest ones.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                VStack(spacing: 8) {
                    ForEach(trends) { trend in
                        Button {
                            withAnimation(.snappy) { selected = trend.metric }
                        } label: {
                            TrendRow(trend: trend, units: units, isSelected: current(trends)?.metric == trend.metric)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if let trend = current(trends) {
                    ProLocked(access: access, what: String(localized: "Trend charts")) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(TrendText.title(trend.metric)).font(.subheadline.weight(.semibold))
                            Text(trend.metric == .safetyStops ? String(localized: "Share of your dives with a stop, so far. Tap a row to chart it.")
                                                              : String(localized: "Each dot is a dive; the line is the average of the last 5. Tap a row to chart it."))
                                .font(.caption).foregroundStyle(.secondary)
                            TrendChart(trend: trend, units: units)
                        }
                    }
                }
            }
        }
    }

    private func current(_ trends: [DiveTrends.Trend]) -> DiveTrends.Trend? {
        trends.first { $0.metric == selected } ?? trends.first
    }
}

private struct TrendRow: View {
    let trend: DiveTrends.Trend
    let units: UnitPreferences
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: TrendText.symbol(trend.metric))
                .font(.body.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(TrendText.title(trend.metric)).font(.subheadline.weight(.semibold))
                Text(TrendText.verdict(trend))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(TrendText.value(trend.recent, trend.metric, units))
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                    .monospacedDigit()
                Text(TrendText.change(trend))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
            }
        }
        .padding(10)
        .background(isSelected ? Color.accentColor.opacity(0.1) : Color(.tertiarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var tint: Color {
        if trend.isImprovement { return .green }
        if abs(trend.change) <= DiveTrends.steadyBand { return .secondary }
        return .orange
    }
}

private struct TrendChart: View {
    let trend: DiveTrends.Trend
    let units: UnitPreferences

    var body: some View {
        let smooth = DiveTrends.rolling(trend.points)
        Chart {
            ForEach(trend.points) { point in
                PointMark(x: .value("Date", point.date), y: .value("Value", TrendText.display(point.value, trend.metric, units)))
                    .symbolSize(18)
                    .foregroundStyle(.secondary)
            }
            ForEach(smooth) { point in
                LineMark(x: .value("Date", point.date), y: .value("Average", TrendText.display(point.value, trend.metric, units)))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    .foregroundStyle(Color.accentColor)
            }
        }
        .chartYAxisLabel(TrendText.unit(trend.metric, units))
        .frame(height: 150)
        .accessibilityLabel(Text("\(TrendText.title(trend.metric)) over time"))
    }
}

enum TrendText {
    static func title(_ metric: DiveTrends.Metric) -> String {
        switch metric {
        case .sac: String(localized: "Air consumption (SAC)")
        case .rmv: String(localized: "Breathing rate (RMV)")
        case .buoyancy: String(localized: "Buoyancy")
        case .ascentRate: String(localized: "Ascent speed")
        case .safetyStops: String(localized: "Safety stops")
        case .weight: String(localized: "Weight carried")
        }
    }

    static func symbol(_ metric: DiveTrends.Metric) -> String {
        switch metric {
        case .sac: "lungs"
        case .rmv: "wind"
        case .buoyancy: "water.waves"
        case .ascentRate: "arrow.up.to.line"
        case .safetyStops: "timer"
        case .weight: "scalemass"
        }
    }

    static func verdict(_ trend: DiveTrends.Trend) -> String {
        let steady = abs(trend.change) <= DiveTrends.steadyBand
        switch trend.metric {
        case .sac, .rmv:
            if steady { return String(localized: "About the same as when you started") }
            return trend.isImprovement ? String(localized: "You're using less air") : String(localized: "You're using more air lately")
        case .buoyancy:
            if steady { return String(localized: "Depth control is holding steady") }
            return trend.isImprovement ? String(localized: "Steadier depth, less up and down") : String(localized: "More up and down lately")
        case .ascentRate:
            if steady { return String(localized: "Ascents about as fast as before") }
            return trend.isImprovement ? String(localized: "Slower, safer ascents") : String(localized: "Ascents are getting faster")
        case .safetyStops:
            if steady { return String(localized: "Stops made as often as before") }
            return trend.isImprovement ? String(localized: "Making more safety stops") : String(localized: "Fewer safety stops lately")
        case .weight:
            if steady { return String(localized: "Same weight as before") }
            return trend.isImprovement ? String(localized: "Carrying less lead") : String(localized: "Carrying more lead lately")
        }
    }

    /// "−12%" against the first dives, or "Steady".
    static func change(_ trend: DiveTrends.Trend) -> String {
        if abs(trend.change) <= DiveTrends.steadyBand { return String(localized: "Steady") }
        if trend.metric == .safetyStops {
            let points = Int(((trend.recent - trend.early) * 100).rounded())
            return (points > 0 ? "+" : "") + String(localized: "\(points) pts")
        }
        let percent = (trend.change).formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always()))
        return percent
    }

    static func display(_ value: Double, _ metric: DiveTrends.Metric, _ units: UnitPreferences) -> Double {
        switch metric {
        case .sac: units.displayPressure(value)
        case .rmv: units.displayVolume(value)
        case .buoyancy, .ascentRate: units.displayLength(value)
        case .safetyStops: value * 100
        case .weight: units.display(value, as: .weight)
        }
    }

    static func unit(_ metric: DiveTrends.Metric, _ units: UnitPreferences) -> String {
        switch metric {
        case .sac: "\(units.pressureSymbol)/min"
        case .rmv: "\(units.volumeSymbol)/min"
        case .buoyancy: "± \(units.lengthSymbol)"
        case .ascentRate: "\(units.lengthSymbol)/min"
        case .safetyStops: "%"
        case .weight: units.weightSymbol
        }
    }

    static func value(_ value: Double, _ metric: DiveTrends.Metric, _ units: UnitPreferences) -> String {
        let shown = display(value, metric, units)
        switch metric {
        case .safetyStops:
            return value.formatted(.percent.precision(.fractionLength(0)))
        case .sac, .ascentRate:
            return shown.formatted(.number.precision(.fractionLength(0...(units.pressureSymbol == "bar" && metric == .sac ? 1 : 0)))) + " " + unit(metric, units)
        case .rmv:
            return shown.formatted(.number.precision(.fractionLength(units.volume == .liters ? 0 : 2))) + " " + unit(metric, units)
        case .buoyancy:
            return "± " + shown.formatted(.number.precision(.fractionLength(1))) + " " + units.lengthSymbol
        case .weight:
            return shown.formatted(.number.precision(.fractionLength(0...1))) + " " + unit(metric, units)
        }
    }
}

#Preview("Trends") {
    ScrollView { TrendsCard(dives: SampleDives.all, units: UnitPreferences(), access: .full).padding() }
        .background(Color(.systemGroupedBackground))
}

#Preview("Trends, dark") {
    ScrollView { TrendsCard(dives: SampleDives.all, units: UnitPreferences(), access: .full).padding() }
        .background(Color(.systemGroupedBackground))
        .preferredColorScheme(.dark)
}

#Preview("Trends, empty") {
    ScrollView { TrendsCard(dives: [], units: UnitPreferences(), access: .readOnly).padding() }
        .background(Color(.systemGroupedBackground))
}
