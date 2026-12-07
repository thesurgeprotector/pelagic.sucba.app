import SwiftUI
import Charts
import PelagicKit

/// The dive profile card: depth over time, with the overlays the diver
/// picked (heart rate, deco, NDL, ppO2, tank pressure, RMV, temperature)
/// either drawn on the depth chart or as small charts below it. Pro gets
/// drag-to-scrub with a readout that stays where it was left,
/// ascent-rate highlights and event markers; everyone else (and estimated
/// profiles) gets a static depth curve.
struct DiveProfileCard: View {
    let profile: DiveProfile
    let tanks: [TankUse]
    let units: UnitPreferences
    let ascentLimit: Double
    let access: FeatureAccess
    @Binding var settings: ProfileChartSettings

    /// The scrubbed moment. Stays put after the finger lifts; nil until the
    /// first drag, when the readout shows the start of the dive.
    @State private var selectedTime: Double?

    /// Interactive only with Pro and real samples.
    private var interactive: Bool { access.canEdit && !profile.isEstimated }
    private var points: [DiveProfile.Point] { profile.downsampled(maxPoints: 400) }
    private var fastAscents: [DiveProfile.FastAscent] {
        interactive ? profile.fastAscents(limitMetersPerMinute: ascentLimit) : []
    }
    /// Chosen overlays this dive has data for.
    private var overlays: [ProfileOverlay] {
        interactive ? settings.overlays.filter(profile.has) : []
    }
    /// Overlays drawn as lines (deco is drawn as a ceiling on the depth chart).
    private var lineOverlays: [ProfileOverlay] { overlays.filter { $0 != .deco } }
    private var readoutTime: Double { selectedTime ?? 0 }
    private var readoutPoint: DiveProfile.Point? { profile.point(at: readoutTime) }

    /// Charts write the scrubbed time here; lifting the finger (nil) keeps
    /// the last time.
    private var scrub: Binding<Double?> {
        Binding(
            get: { selectedTime },
            set: { time in
                guard let time else { return }
                selectedTime = min(max(0, time), profile.durationSeconds)
            }
        )
    }

    var body: some View {
        Card(title: "Profile", systemImage: "chart.xyaxis.line", accessory: interactive ? AnyView(OverlayMenu(settings: $settings, profile: profile, tanks: tanks)) : nil) {
            if interactive {
                ProfileReadout(profile: profile, time: readoutTime, units: units)
            } else {
                SummaryReadout(profile: profile, units: units)
            }
            DepthChart(
                points: points,
                profile: profile,
                fastAscents: fastAscents,
                overlays: settings.style == .combined ? combinedSeries : [],
                decoCeiling: overlays.contains(.deco) ? decoRuns : [],
                units: units,
                selectedPoint: selectedTime == nil ? nil : readoutPoint,
                showsMarkers: interactive,
                selection: interactive ? scrub : .constant(nil)
            )
            .frame(height: settings.style == .combined && !lineOverlays.isEmpty ? 240 : 210)
            if interactive {
                if settings.style == .combined {
                    if !overlays.isEmpty {
                        OverlayLegend(overlays: overlays, profile: profile, point: readoutPoint, units: units)
                    }
                } else {
                    ForEach(Array(lineOverlays.enumerated()), id: \.element) { index, overlay in
                        OverlayStrip(overlay: overlay, series: OverlayStyle.series(overlay, points: points, profile: profile, units: units), units: units, duration: profile.durationSeconds, selectedTime: selectedTime, selection: scrub)
                            .frame(height: 92)
                            .padding(10)
                            .background(
                                index.isMultiple(of: 2) ? Color(.tertiarySystemFill) : Color(.quaternarySystemFill),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                    }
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

    /// Each line overlay scaled to fill the depth chart's height.
    private var combinedSeries: [OverlaySeries] {
        let height = units.displayLength(max(profile.maxDepthMeters, 1))
        return lineOverlays.flatMap { overlay -> [OverlaySeries] in
            let series = OverlayStyle.series(overlay, points: points, profile: profile, units: units)
            let values = series.flatMap { $0.values.map(\.value) }
            guard let low = values.min(), let high = values.max() else { return [] }
            return series.map { line in
                OverlaySeries(id: line.id, color: line.color, values: line.values.map {
                    (time: $0.time, value: ProfileChartSettings.chartPosition(of: $0.value, in: low...high, height: height))
                })
            }
        }
    }

    /// Stretches spent in deco, as (time, stop depth in display units).
    private var decoRuns: [[(time: Double, depth: Double)]] {
        var runs: [[(time: Double, depth: Double)]] = []
        var current: [(time: Double, depth: Double)] = []
        for point in points {
            if let stop = point.decoStopDepthMeters, stop > 0 {
                current.append((time: point.timeSeconds, depth: units.displayLength(stop)))
            } else if !current.isEmpty {
                runs.append(current)
                current = []
            }
        }
        if !current.isEmpty { runs.append(current) }
        return runs
    }

    @ViewBuilder
    private var footer: some View {
        if profile.isEstimated {
            Label("Estimated from your logged depth and time, with an easy descent and ascent and a 3 minute safety stop. Import from your dive computer for the real profile.", systemImage: "wand.and.stars")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if !access.canEdit {
            ProBadge(text: String(localized: "Scrub the profile and see heart rate, deco, NDL, ppO₂, tank pressure, RMV and temperature with \(Brand.proName)."))
        } else if selectedTime == nil {
            Text("Drag across the chart to scrub through the dive.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Readouts

/// Above the chart while scrubbing: always time, depth, pressure and
/// temperature, at the scrubbed moment (the start until the first drag).
private struct ProfileReadout: View {
    let profile: DiveProfile
    let time: Double
    let units: UnitPreferences

    var body: some View {
        let point = profile.point(at: time)
        let tank = profile.breathingTank(at: time)
        HStack(alignment: .top, spacing: 0) {
            ReadoutItem(value: Formatting.elapsed(time), label: "Time")
            ReadoutItem(value: point.map { Formatting.measure($0.depthMeters, .length, units) } ?? "–", label: "Depth")
            ReadoutItem(value: tank.flatMap { point?.tankPressuresBar[$0] }.map { Formatting.measure($0, .pressure, units) } ?? "–", label: "Pressure")
            ReadoutItem(value: point?.temperatureCelsius.map { Formatting.measure($0, .temperature, units) } ?? "–", label: "Temp")
        }
    }
}

/// Above a static chart (free, or estimated): the dive's summary.
private struct SummaryReadout: View {
    let profile: DiveProfile
    let units: UnitPreferences

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ReadoutItem(value: Formatting.measure(profile.maxDepthMeters, .length, units), label: "Max depth")
            ReadoutItem(value: Formatting.duration(profile.durationSeconds), label: "Time")
            if let range = profile.temperatureRange {
                ReadoutItem(value: Formatting.measure(range.lowerBound, .temperature, units), label: "Coldest")
            }
        }
    }
}

private struct ReadoutItem: View {
    let value: String
    let label: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .contentTransition(.numericText())
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

// MARK: - Overlays

/// One line to draw: a tank's pressure, or any other overlay.
struct OverlaySeries: Identifiable {
    let id: String
    let color: Color
    /// Time in seconds, value in display units.
    let values: [(time: Double, value: Double)]
}

/// Names, colors, units and formatting for each overlay. Presentation only;
/// the values come from PelagicKit.
enum OverlayStyle {
    static func title(_ overlay: ProfileOverlay) -> LocalizedStringKey {
        switch overlay {
        case .heartRate: "Heart rate"
        case .deco: "Deco"
        case .ndl: "NDL"
        case .ppo2: "PPO₂"
        case .pressure: "Pressure"
        case .rmv: "RMV"
        case .temperature: "Temp"
        }
    }

    static func systemImage(_ overlay: ProfileOverlay) -> String {
        switch overlay {
        case .heartRate: "heart.fill"
        case .deco: "arrow.down.to.line"
        case .ndl: "timer"
        case .ppo2: "aqi.medium"
        case .pressure: "gauge.with.dots.needle.50percent"
        case .rmv: "lungs.fill"
        case .temperature: "thermometer.medium"
        }
    }

    static func color(_ overlay: ProfileOverlay) -> Color {
        switch overlay {
        case .heartRate: .pink
        case .deco: .red
        case .ndl: .green
        case .ppo2: .indigo
        case .pressure: TankColors.color(0)
        case .rmv: .teal
        case .temperature: .red
        }
    }

    static func unit(_ overlay: ProfileOverlay, _ units: UnitPreferences) -> String {
        switch overlay {
        case .heartRate: String(localized: "bpm")
        case .deco: units.lengthSymbol
        case .ndl: String(localized: "min")
        case .ppo2: "bar"
        case .pressure: units.pressureSymbol
        case .rmv: units.volumeSymbol + "/min"
        case .temperature: units.temperatureSymbol
        }
    }

    /// A stored metric value in display units.
    static func display(_ value: Double, _ overlay: ProfileOverlay, _ units: UnitPreferences) -> Double {
        switch overlay {
        case .heartRate, .ppo2: value
        case .deco: units.displayLength(value)
        case .ndl: value / 60
        case .pressure: units.displayPressure(value)
        case .rmv: units.displayVolume(value)
        case .temperature: units.displayTemperature(value)
        }
    }

    static func format(_ value: Double, _ overlay: ProfileOverlay, _ units: UnitPreferences) -> String {
        let shown = display(value, overlay, units)
        let digits = switch overlay {
        case .ppo2: 2
        case .rmv: units.volume == .liters ? 1 : 2
        case .temperature: 1
        default: 0
        }
        return shown.formatted(.number.precision(.fractionLength(0...digits))) + " " + unit(overlay, units)
    }

    /// Lines for an overlay, in display units: one per tank for pressure.
    static func series(_ overlay: ProfileOverlay, points: [DiveProfile.Point], profile: DiveProfile, units: UnitPreferences) -> [OverlaySeries] {
        if overlay == .pressure {
            return profile.tanksWithPressure.map { tank in
                OverlaySeries(id: "pressure\(tank)", color: TankColors.color(tank), values: points.compactMap { point in
                    point.tankPressuresBar[tank].map { (time: point.timeSeconds, value: display($0, .pressure, units)) }
                })
            }
        }
        let values = points.compactMap { point in
            point.value(of: overlay).map { (time: point.timeSeconds, value: display($0, overlay, units)) }
        }
        return values.isEmpty ? [] : [OverlaySeries(id: overlay.rawValue, color: color(overlay), values: values)]
    }
}

/// The header menu: which overlays to show, and on one chart or separately.
private struct OverlayMenu: View {
    @Binding var settings: ProfileChartSettings
    let profile: DiveProfile
    let tanks: [TankUse]

    var body: some View {
        Menu {
            Section("Show on the profile") {
                ForEach(ProfileOverlay.allCases) { overlay in
                    let available = profile.has(overlay)
                    Toggle(isOn: Binding(
                        get: { settings.shows(overlay) && available },
                        set: { settings.set(overlay, shown: $0) }
                    )) {
                        Label(OverlayStyle.title(overlay), systemImage: OverlayStyle.systemImage(overlay))
                        if !available { Text(reason(overlay)) }
                    }
                    .disabled(!available)
                }
            }
            Section {
                Picker("Layout", selection: $settings.style) {
                    Label("All on one chart", systemImage: "square.stack.3d.down.forward").tag(ProfileChartSettings.Style.combined)
                    Label("One chart each", systemImage: "rectangle.split.1x2").tag(ProfileChartSettings.Style.separate)
                }
            }
        } label: {
            Label("Overlays", systemImage: "slider.horizontal.3")
                .font(.subheadline.weight(.medium))
        }
        .menuActionDismissBehavior(.disabled)
    }

    private func reason(_ overlay: ProfileOverlay) -> LocalizedStringKey {
        switch overlay {
        case .rmv where profile.has(.pressure): "Add the tank size to see RMV"
        case .rmv: "Needs tank pressure and tank size"
        case .deco: "No deco stops on this dive"
        default: "Not recorded on this dive"
        }
    }
}

/// Under the combined chart: each overlay's color and its value at the
/// scrubbed moment.
private struct OverlayLegend: View {
    let overlays: [ProfileOverlay]
    let profile: DiveProfile
    let point: DiveProfile.Point?
    let units: UnitPreferences

    /// Two fixed columns; each value is right-aligned in its column (the
    /// first ends at the middle, the second at the right edge), so nothing
    /// moves while scrubbing.
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 8) {
            ForEach(entries, id: \.id) { entry in
                HStack(spacing: 6) {
                    Circle().fill(entry.color).frame(width: 8, height: 8)
                    entry.title.foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(entry.value)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(.tertiarySystemFill), in: Capsule())
            }
        }
    }

    private struct Entry { let id: String; let color: Color; let title: Text; let value: String }

    private var entries: [Entry] {
        overlays.flatMap { overlay -> [Entry] in
            if overlay == .pressure {
                let tanks = profile.tanksWithPressure
                return tanks.map { tank in
                    Entry(
                        id: "pressure\(tank)",
                        color: TankColors.color(tank),
                        title: tanks.count > 1 ? Text("Tank \(tank + 1)") : Text(OverlayStyle.title(.pressure)),
                        value: point?.tankPressuresBar[tank].map { OverlayStyle.format($0, .pressure, units) } ?? "–"
                    )
                }
            }
            let value: String = switch overlay {
            case .deco:
                (point?.decoStopDepthMeters).flatMap { $0 > 0 ? OverlayStyle.format($0, .deco, units) : nil } ?? String(localized: "None")
            default:
                point?.value(of: overlay).map { OverlayStyle.format($0, overlay, units) } ?? "–"
            }
            return [Entry(id: overlay.rawValue, color: OverlayStyle.color(overlay), title: Text(OverlayStyle.title(overlay)), value: value)]
        }
    }
}

// MARK: - Depth chart

private struct DepthChart: View {
    let points: [DiveProfile.Point]
    let profile: DiveProfile
    let fastAscents: [DiveProfile.FastAscent]
    /// Overlay lines already scaled to the depth axis.
    let overlays: [OverlaySeries]
    /// Deco ceiling stretches, in display depth units.
    let decoCeiling: [[(time: Double, depth: Double)]]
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

            ForEach(overlays) { line in
                ForEach(Array(line.values.enumerated()), id: \.offset) { _, entry in
                    LineMark(x: .value("Time", entry.time), y: .value("Depth", entry.value), series: .value("Line", line.id))
                        .foregroundStyle(line.color)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                }
            }

            ForEach(Array(decoCeiling.enumerated()), id: \.offset) { index, run in
                ForEach(Array(run.enumerated()), id: \.offset) { _, entry in
                    LineMark(x: .value("Time", entry.time), y: .value("Depth", entry.depth), series: .value("Line", "deco\(index)"))
                        .foregroundStyle(.red)
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
                }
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
        .chartXAxis { timeAxis(duration: profile.durationSeconds) }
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
private func timeAxis(duration: TimeInterval) -> some AxisContent {
    let step: Double = switch duration {
    case ..<(20 * 60): 5 * 60
    case ..<(75 * 60): 10 * 60
    case ..<(150 * 60): 20 * 60
    default: 30 * 60
    }
    return AxisMarks(values: .stride(by: step)) { value in
        AxisGridLine().foregroundStyle(.quaternary)
        AxisValueLabel {
            if let seconds = value.as(Double.self) {
                Text(verbatim: "\(Int(seconds / 60))′")
            }
        }
    }
}

// MARK: - One chart per overlay

private struct OverlayStrip: View {
    let overlay: ProfileOverlay
    let series: [OverlaySeries]
    let units: UnitPreferences
    let duration: TimeInterval
    let selectedTime: Double?
    @Binding var selection: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 14, weight: .bold)).foregroundStyle(.secondary)
            Chart {
                ForEach(series) { line in
                    ForEach(Array(line.values.enumerated()), id: \.offset) { _, entry in
                        LineMark(x: .value("Time", entry.time), y: .value("Value", entry.value), series: .value("Line", line.id))
                            .foregroundStyle(line.color)
                            .interpolationMethod(overlay == .ndl ? .stepEnd : .monotone)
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
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine().foregroundStyle(.quaternary)
                    AxisValueLabel()
                }
            }
            .chartXSelection(value: $selection)
        }
    }

    private var title: String {
        let name = switch overlay {
        case .heartRate: String(localized: "Heart rate")
        case .deco: String(localized: "Deco stop")
        case .ndl: String(localized: "No-deco time")
        case .ppo2: String(localized: "PPO₂")
        case .pressure: series.count > 1 ? String(localized: "Tank pressure, one line per tank") : String(localized: "Tank pressure")
        case .rmv: String(localized: "RMV")
        case .temperature: String(localized: "Temperature")
        }
        return "\(name) (\(OverlayStyle.unit(overlay, units)))"
    }
}

// MARK: - Previews

#Preview("Computer dive, Pro") {
    ScrollView {
        DiveProfileCard(profile: DiveProfile.make(for: SampleDives.computerLogged)!, tanks: SampleDives.computerLogged.gas.tanks, units: .metric, ascentLimit: 10, access: .full, settings: .constant(ProfileChartSettings()))
            .padding()
    }
    .background(Color(.systemGroupedBackground))
}

#Preview("All overlays on one chart, dark") {
    ScrollView {
        DiveProfileCard(profile: DiveProfile.make(for: SampleDives.computerLogged)!, tanks: SampleDives.computerLogged.gas.tanks, units: .imperial, ascentLimit: 10, access: .full, settings: .constant(ProfileChartSettings(overlays: ProfileOverlay.allCases, style: .combined)))
            .padding()
    }
    .background(Color(.systemGroupedBackground))
    .preferredColorScheme(.dark)
}

#Preview("Free, imperial, dark") {
    ScrollView {
        DiveProfileCard(profile: DiveProfile.make(for: SampleDives.morningReef)!, tanks: SampleDives.morningReef.gas.tanks, units: .imperial, ascentLimit: 10, access: .readOnly, settings: .constant(ProfileChartSettings()))
            .padding()
    }
    .background(Color(.systemGroupedBackground))
    .preferredColorScheme(.dark)
}

#Preview("Estimated") {
    ScrollView {
        DiveProfileCard(profile: DiveProfile.make(for: SampleDives.nightShore)!, tanks: [], units: .metric, ascentLimit: 10, access: .full, settings: .constant(ProfileChartSettings()))
            .padding()
    }
    .background(Color(.systemGroupedBackground))
}
