import SwiftUI
import Charts
import PelagicKit

/// The dive profile card: depth over time, with temperature and tank
/// pressure strips below. Pro gets drag-to-scrub with a live readout,
/// ascent-rate highlights and event markers; everyone else (and estimated
/// profiles) gets a static depth curve.
struct DiveProfileCard: View {
    let profile: DiveProfile
    let tanks: [TankUse]
    let units: UnitPreferences
    let ascentLimit: Double
    let access: FeatureAccess

    @State private var selectedTime: Double?

    /// Interactive only with Pro and real samples.
    private var interactive: Bool { access.canEdit && !profile.isEstimated }
    private var points: [DiveProfile.Point] { profile.downsampled(maxPoints: 400) }
    private var fastAscents: [DiveProfile.FastAscent] {
        interactive ? profile.fastAscents(limitMetersPerMinute: ascentLimit) : []
    }
    private var selectedPoint: DiveProfile.Point? { selectedTime.flatMap(profile.point(at:)) }

    var body: some View {
        Card(title: "Profile", systemImage: "chart.xyaxis.line") {
            ProfileReadout(profile: profile, point: selectedPoint, tanks: tanks, units: units, ascentLimit: ascentLimit, showsAscent: interactive)
            DepthChart(points: points, profile: profile, fastAscents: fastAscents, units: units, selectedPoint: selectedPoint, showsMarkers: interactive, selection: interactive ? $selectedTime : .constant(nil))
                .frame(height: 210)
            if interactive {
                if points.contains(where: { $0.temperatureCelsius != nil }) {
                    StripChart(kind: .temperature, points: points, units: units, duration: profile.durationSeconds, selectedTime: $selectedTime)
                        .frame(height: 74)
                }
                if !profile.tanksWithPressure.isEmpty {
                    StripChart(kind: .pressure(profile.tanksWithPressure), points: points, units: units, duration: profile.durationSeconds, selectedTime: $selectedTime)
                        .frame(height: 74)
                }
                if !fastAscents.isEmpty {
                    Label("Orange: ascent faster than \(Formatting.rate(ascentLimit, units))", systemImage: "arrow.up.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            footer
        }
        .sensoryFeedback(.selection, trigger: selectedTime.map { Int($0 / 60) })
    }

    @ViewBuilder
    private var footer: some View {
        if profile.isEstimated {
            Label("Estimated from the depth, time and safety stop you logged. Import from your dive computer for the real profile.", systemImage: "wand.and.stars")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if !access.canEdit {
            ProBadge(text: String(localized: "Scrub the profile and see temperature, tank pressure and ascent rate with \(Brand.proName)."))
        } else if selectedTime == nil {
            Text("Drag across the chart to scrub through the dive.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Readout

/// Above the chart: the summary, or the values at the scrubbed moment.
private struct ProfileReadout: View {
    let profile: DiveProfile
    let point: DiveProfile.Point?
    let tanks: [TankUse]
    let units: UnitPreferences
    let ascentLimit: Double
    let showsAscent: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if let point {
                item(Formatting.elapsed(point.timeSeconds), "Time")
                item(Formatting.measure(point.depthMeters, .length, units), "Depth")
                if let temperature = point.temperatureCelsius {
                    item(Formatting.measure(temperature, .temperature, units), "Temp")
                }
                if let reading = point.tankPressuresBar.max(by: { $0.key < $1.key }) {
                    item(Formatting.measure(reading.value, .pressure, units), tanks.count > 1 ? LocalizedStringKey("Tank \(reading.key + 1)") : LocalizedStringKey("Pressure"))
                }
                if point.ascentRateMetersPerMinute > 0.5 {
                    item(Formatting.rate(point.ascentRateMetersPerMinute, units), "Ascent", highlight: point.ascentRateMetersPerMinute > ascentLimit)
                }
            } else {
                item(Formatting.measure(profile.maxDepthMeters, .length, units), "Max depth")
                item(Formatting.duration(profile.durationSeconds), "Time")
                if let range = profile.temperatureRange {
                    item(Formatting.measure(range.lowerBound, .temperature, units), "Coldest")
                }
                if showsAscent {
                    let fastest = profile.maxAscentRate()
                    item(Formatting.rate(fastest, units), "Fastest ascent", highlight: fastest > ascentLimit)
                }
            }
        }
        .animation(.snappy(duration: 0.15), value: point == nil)
    }

    private func item(_ value: String, _ label: LocalizedStringKey, highlight: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(highlight ? AnyShapeStyle(.orange) : AnyShapeStyle(.primary))
                .contentTransition(.numericText())
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

// MARK: - Depth chart

private struct DepthChart: View {
    let points: [DiveProfile.Point]
    let profile: DiveProfile
    let fastAscents: [DiveProfile.FastAscent]
    let units: UnitPreferences
    let selectedPoint: DiveProfile.Point?
    let showsMarkers: Bool
    @Binding var selection: Double?

    private var maxDepth: Double { units.displayLength(max(profile.maxDepthMeters, 1)) }
    private var estimated: Bool { profile.isEstimated }

    var body: some View {
        Chart {
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                AreaMark(
                    x: .value("Time", point.timeSeconds),
                    yStart: .value("Surface", 0),
                    yEnd: .value("Depth", units.displayLength(point.depthMeters))
                )
                .foregroundStyle(areaGradient)
                .interpolationMethod(.monotone)

                LineMark(x: .value("Time", point.timeSeconds), y: .value("Depth", units.displayLength(point.depthMeters)), series: .value("Line", "depth"))
                    .foregroundStyle(Color.accentColor)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round, dash: estimated ? [6, 5] : []))
                    .interpolationMethod(.monotone)
            }

            ForEach(Array(fastAscents.enumerated()), id: \.offset) { index, stretch in
                ForEach(Array(fastPoints(stretch).enumerated()), id: \.offset) { _, point in
                    LineMark(x: .value("Time", point.timeSeconds), y: .value("Depth", units.displayLength(point.depthMeters)), series: .value("Line", "fast\(index)"))
                        .foregroundStyle(.orange)
                        .lineStyle(StrokeStyle(lineWidth: 4, lineCap: .round))
                }
            }

            if showsMarkers {
                ForEach(Array(profile.markers.enumerated()), id: \.offset) { _, marker in
                    if let symbol = Self.symbol(for: marker.event) {
                        PointMark(x: .value("Time", marker.timeSeconds), y: .value("Depth", units.displayLength(marker.depthMeters)))
                            .symbolSize(0)
                            .annotation(position: .overlay) {
                                Image(systemName: symbol.name)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(4)
                                    .background(symbol.color, in: Circle())
                                    .accessibilityLabel(Text(symbol.label))
                            }
                    }
                }
            }

            if let point = selectedPoint {
                RuleMark(x: .value("Selected", point.timeSeconds))
                    .foregroundStyle(.secondary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Selected", point.timeSeconds), y: .value("Depth", units.displayLength(point.depthMeters)))
                    .symbolSize(90)
                    .foregroundStyle(Color.accentColor)
            }
        }
        .chartYScale(domain: .automatic(includesZero: true, reversed: true))
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine().foregroundStyle(.quaternary)
                AxisValueLabel {
                    if let depth = value.as(Double.self) {
                        Text(verbatim: "\(Int(depth.rounded())) \(units.lengthSymbol)")
                    }
                }
            }
        }
        .chartXScale(domain: 0...max(profile.durationSeconds, 60))
        .chartXAxis { TimeAxis(duration: profile.durationSeconds) }
        .chartXSelection(value: $selection)
        .accessibilityLabel(Text("Dive profile"))
        .accessibilityValue(Text("Maximum depth \(Formatting.measure(profile.maxDepthMeters, .length, units)) over \(Formatting.duration(profile.durationSeconds))"))
    }

    private var areaGradient: LinearGradient {
        LinearGradient(
            colors: [Color.accentColor.opacity(estimated ? 0.08 : 0.05), Color.accentColor.opacity(estimated ? 0.18 : 0.45)],
            startPoint: .top, endPoint: .bottom
        )
    }

    private func fastPoints(_ stretch: DiveProfile.FastAscent) -> [DiveProfile.Point] {
        var inside = profile.points.filter { $0.timeSeconds >= stretch.startSeconds && $0.timeSeconds <= stretch.endSeconds }
        if inside.count < 2, let a = profile.point(at: stretch.startSeconds), let b = profile.point(at: stretch.endSeconds) {
            inside = [a, b]
        }
        return inside
    }

    private struct MarkerSymbol { let name: String; let color: Color; let label: LocalizedStringKey }

    private static func symbol(for event: SampleEvent) -> MarkerSymbol? {
        switch event {
        case .gasSwitch: MarkerSymbol(name: "arrow.triangle.swap", color: .green, label: "Gas switch")
        case .bookmark: MarkerSymbol(name: "bookmark.fill", color: .blue, label: "Bookmark")
        case .ascentRateWarning: MarkerSymbol(name: "arrow.up", color: .orange, label: "Ascent rate warning")
        case .decoStopViolation: MarkerSymbol(name: "exclamationmark", color: .red, label: "Deco stop missed")
        case .safetyStopStart, .other: nil
        }
    }
}

/// Minutes along the bottom, at round steps for the dive's length.
private struct TimeAxis: AxisContent {
    let duration: TimeInterval

    var body: some AxisContent {
        let step: Double = switch duration {
        case ..<(20 * 60): 5 * 60
        case ..<(75 * 60): 10 * 60
        case ..<(150 * 60): 20 * 60
        default: 30 * 60
        }
        AxisMarks(values: .stride(by: step)) { value in
            AxisGridLine().foregroundStyle(.quaternary)
            AxisValueLabel {
                if let seconds = value.as(Double.self) {
                    Text(verbatim: "\(Int(seconds / 60))′")
                }
            }
        }
    }
}

// MARK: - Temperature and pressure strips

private struct StripChart: View {
    enum Kind {
        case temperature
        case pressure([Int])
    }

    let kind: Kind
    let points: [DiveProfile.Point]
    let units: UnitPreferences
    let duration: TimeInterval
    @Binding var selectedTime: Double?

    private static let tankColors: [Color] = [.purple, .green, .pink, .yellow]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Chart {
                switch kind {
                case .temperature:
                    ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                        if let celsius = point.temperatureCelsius {
                            LineMark(x: .value("Time", point.timeSeconds), y: .value("Temperature", units.displayTemperature(celsius)))
                                .foregroundStyle(.red.gradient)
                                .interpolationMethod(.monotone)
                        }
                    }
                case .pressure(let tanks):
                    ForEach(tanks, id: \.self) { tank in
                        ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                            if let bar = point.tankPressuresBar[tank] {
                                LineMark(x: .value("Time", point.timeSeconds), y: .value("Pressure", units.displayPressure(bar)), series: .value("Tank", tank))
                                    .foregroundStyle(Self.tankColors[tank % Self.tankColors.count])
                            }
                        }
                    }
                }
                if let selectedTime {
                    RuleMark(x: .value("Selected", selectedTime))
                        .foregroundStyle(.secondary.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXScale(domain: 0...max(duration, 60))
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine().foregroundStyle(.quaternary)
                    AxisValueLabel()
                }
            }
            .chartXSelection(value: $selectedTime)
        }
    }

    private var title: String {
        switch kind {
        case .temperature: String(localized: "Temperature (\(units.temperatureSymbol))")
        case .pressure(let tanks) where tanks.count > 1: String(localized: "Tank pressure (\(units.pressureSymbol)), one line per tank")
        case .pressure: String(localized: "Tank pressure (\(units.pressureSymbol))")
        }
    }
}

// MARK: - Previews

#Preview("Computer dive, Pro") {
    ScrollView {
        DiveProfileCard(profile: DiveProfile.make(for: SampleDives.computerLogged)!, tanks: SampleDives.computerLogged.gas.tanks, units: .metric, ascentLimit: 10, access: .full)
            .padding()
    }
    .background(Color(.systemGroupedBackground))
}

#Preview("Free, imperial, dark") {
    ScrollView {
        DiveProfileCard(profile: DiveProfile.make(for: SampleDives.morningReef)!, tanks: SampleDives.morningReef.gas.tanks, units: .imperial, ascentLimit: 10, access: .readOnly)
            .padding()
    }
    .background(Color(.systemGroupedBackground))
    .preferredColorScheme(.dark)
}

#Preview("Estimated") {
    ScrollView {
        DiveProfileCard(profile: DiveProfile.make(for: SampleDives.nightShore)!, tanks: [], units: .metric, ascentLimit: 10, access: .full)
            .padding()
    }
    .background(Color(.systemGroupedBackground))
}
