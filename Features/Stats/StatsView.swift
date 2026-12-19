import SwiftUI
import Charts
import PelagicKit

/// The Stats tab (Serge, 2026-12-15: it replaces the Map tab). Year tabs
/// across the top like Flighty's Passport and Slopes; the whole page follows
/// the chosen year. Groups: dive records and stats, locations and places,
/// trends, life and environment, gear. Stamps sit under the hero card. Totals, records and lists are free; the
/// deeper charts and Compare are Pro (`advancedStats`).
struct StatsView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var allDives: [DiveLog]?
    @State private var loadError: String?
    @State private var period: StatsPeriod = .allTime
    @State private var stamps: [Stamp] = []
    @State private var path: [UUID] = []

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationTitle("Stats")
                // The big title stays (Serge, 2026-12-19); the year tabs are
                // pinned under the bar while the cards scroll.
                .toolbarBackground(.visible, for: .navigationBar)
                .navigationDestination(for: UUID.self) { DiveDetailView(diveID: $0) }
                .toolbar { ToolbarItem(placement: .topBarTrailing) { ProfileButton() } }
        }
        .task(id: env.dives.revision) { reload() }
    }

    @ViewBuilder
    private var content: some View {
        if let loadError {
            ContentUnavailableView {
                Label("Couldn't load your stats", systemImage: "exclamationmark.triangle")
            } description: {
                Text(loadError)
            } actions: {
                Button("Try Again") { reload() }
            }
        } else if let allDives {
            if allDives.isEmpty {
                ContentUnavailableView {
                    Label("No stats yet", systemImage: "chart.bar")
                } description: {
                    Text("Log or import a dive and your totals, records and places show up here, year by year.")
                }
            } else {
                StatsPage(allDives: allDives, stamps: stamps, period: $period, diverName: env.diver.profile.name,
                          units: env.preferences.units, access: env.entitlements.access(to: .advancedStats))
            }
        } else {
            ProgressView("Loading stats…")
        }
    }

    private func reload() {
        do {
            let dives = try env.dives.allDives()
            allDives = dives
            stamps = StampBook.stamps(dives: dives, certifications: env.diver.profile.certifications)
            if !DiveStats.periods(for: dives).contains(period) { period = .allTime }
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }
}

/// The page for one period.
private struct StatsPage: View {
    let allDives: [DiveLog]
    let stamps: [Stamp]
    @Binding var period: StatsPeriod
    let diverName: String
    let units: UnitPreferences
    let access: FeatureAccess

    var body: some View {
        let stats = DiveStats(dives: allDives, period: period)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PassportHeroCard(stats: stats, diverName: diverName, units: units)
                StatsStampsCard(stamps: stamps)
                if stats.diveCount == 0 {
                    ContentUnavailableView("No dives in this year", systemImage: "calendar")
                } else {
                    GroupHeader(title: "Dive Records & Stats")
                    DivesCard(stats: stats, access: access)
                    TimeCard(stats: stats)
                    DepthCard(stats: stats, units: units, access: access)
                    RecordsCard(stats: stats, units: units)
                    StatsGasCard(stats: stats, units: units, access: access)
                    if let year = period.year {
                        CompareCard(allDives: allDives, year: year, access: access)
                    }
                    GroupHeader(title: "Trends")
                    TrendsCard(dives: DiveStats.filter(allDives, to: period), units: units, access: access)
                    GroupHeader(title: "Locations & Places")
                    PlacesCard(stats: stats)
                    if !stats.topSites.isEmpty {
                        StatsCard(title: "Top Sites", systemImage: "mappin.and.ellipse") { RankedBars(items: stats.topSites, showFlags: true) }
                    }
                    if !stats.operators.isEmpty {
                        StatsCard(title: "Dive Centres & Boats", systemImage: "ferry") { RankedBars(items: stats.operators, tint: .teal) }
                    }
                    if !stats.buddies.isEmpty {
                        StatsCard(title: "Dived With", systemImage: "person.2") { RankedBars(items: stats.buddies, tint: .pink) }
                    }
                    GroupHeader(title: "Life & Environment")
                    LifeCard(stats: stats)
                    WaterCard(stats: stats, units: units, access: access)
                    MoonCard(stats: stats)
                    if !stats.gear.isEmpty {
                        GroupHeader(title: "Gear")
                        StatsGearCard(stats: stats)
                    }
                }
            }
            .padding()
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            PeriodPicker(periods: DiveStats.periods(for: allDives), selection: $period)
                .contentMargins(.horizontal, 16, for: .scrollContent)
                .padding(.vertical, 8)
                // Only behind the tabs themselves, never over the big title.
                .background(.bar, ignoresSafeAreaEdges: [])
                .overlay(alignment: .bottom) { Divider() }
        }
        .background(Color(.systemGroupedBackground))
    }
}

/// All-Time, then each year with dives, newest first.
private struct PeriodPicker: View {
    let periods: [StatsPeriod]
    @Binding var selection: StatsPeriod

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(periods) { period in
                    let selected = period == selection
                    Button {
                        withAnimation(.snappy) { selection = period }
                    } label: {
                        Text(title(period))
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .foregroundStyle(selected ? Color.white : Color.primary)
                            .background(selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color(.secondarySystemGroupedBackground)), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func title(_ period: StatsPeriod) -> String {
        switch period {
        case .allTime: String(localized: "All-Time")
        case .year(let year): String(year)
        }
    }
}

private struct GroupHeader: View {
    let title: LocalizedStringKey
    var body: some View {
        Text(title).font(.title2.weight(.bold)).padding(.top, 8)
    }
}

// MARK: - Dive records and stats

private struct DivesCard: View {
    let stats: DiveStats
    let access: FeatureAccess
    @State private var byWeekday = false

    var body: some View {
        StatsCard(title: "Dives", systemImage: "number") {
            HStack {
                BigNumber(value: "\(stats.diveCount)", caption: "dives")
                BigNumber(value: "\(stats.boatDives)", caption: "boat", size: .title3.weight(.semibold))
                BigNumber(value: "\(stats.shoreDives)", caption: "shore", size: .title3.weight(.semibold))
                BigNumber(value: "\(stats.nightDives)", caption: "night", size: .title3.weight(.semibold))
            }
            ProLocked(access: access, what: String(localized: "Monthly and weekday charts")) {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Chart", selection: $byWeekday) {
                        Text("By Month").tag(false)
                        Text("By Weekday").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Chart {
                        if byWeekday {
                            ForEach(0..<7, id: \.self) { i in
                                BarMark(x: .value("Day", StatsFormat.weekday(i)), y: .value("Dives", stats.byWeekday[i]))
                            }
                        } else {
                            ForEach(0..<12, id: \.self) { i in
                                BarMark(x: .value("Month", "\(i)"), y: .value("Dives", stats.byMonth[i]))
                            }
                        }
                    }
                    .chartXAxis {
                        AxisMarks { value in
                            AxisValueLabel {
                                if !byWeekday, let raw = value.as(String.self), let i = Int(raw) {
                                    Text(StatsFormat.month(i)).font(.system(size: 9))
                                } else if let raw = value.as(String.self) {
                                    Text(raw)
                                }
                            }
                        }
                    }
                    .frame(height: 140)
                }
            }
            if stats.period == .allTime, stats.byYear.count > 1 {
                // Newest year on the left (Serge, 2026-12-18).
                let years = stats.byYear.sorted { $0.year > $1.year }
                Chart {
                    ForEach(years.indices, id: \.self) { i in
                        BarMark(x: .value("Year", String(years[i].year)), y: .value("Dives", years[i].dives))
                            .foregroundStyle(.teal)
                    }
                }
                .frame(height: 110)
            }
        }
    }
}

private struct TimeCard: View {
    let stats: DiveStats

    var body: some View {
        StatsCard(title: "Time Underwater", systemImage: "clock") {
            HStack {
                BigNumber(value: StatsFormat.daysHours(stats.totalSeconds), caption: "underwater")
                BigNumber(value: stats.averageSeconds.map(Formatting.duration) ?? "–", caption: "average dive", size: .title3.weight(.semibold))
            }
            HStack {
                BigNumber(value: stats.longest.map { Formatting.duration($0.value) } ?? "–", caption: "longest", size: .title3.weight(.semibold))
                BigNumber(value: stats.shortestSeconds.map(Formatting.duration) ?? "–", caption: "shortest", size: .title3.weight(.semibold))
            }
            Text(weeksLine).font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var weeksLine: String {
        let hours = stats.totalSeconds / 3600
        return String(localized: "That's \(hours.formatted(.number.precision(.fractionLength(0...1)))) hours, or \((hours / 24 / 7).formatted(.number.precision(.fractionLength(0...2)))) weeks.")
    }
}

private struct DepthCard: View {
    let stats: DiveStats
    let units: UnitPreferences
    let access: FeatureAccess
    /// Dives per band, or hours spent in each (Serge, 2026-12-18).
    @State private var byTime = false

    var body: some View {
        StatsCard(title: "Depth", systemImage: "arrow.down.to.line") {
            HStack {
                BigNumber(value: stats.deepestMeters.map { Formatting.measure($0, .length, units) } ?? "–", caption: "deepest")
                BigNumber(value: stats.averageMaxDepthMeters.map { Formatting.measure($0, .length, units) } ?? "–", caption: "average max", size: .title3.weight(.semibold))
            }
            ProLocked(access: access, what: String(localized: "Depth charts")) {
                Picker("Depth by", selection: $byTime) {
                    Text("By Dives").tag(false)
                    Text("By Time").tag(true)
                }
                .pickerStyle(.segmented)
                // Plain rows rather than a chart, so each label sits on its own bar.
                let most = max(1, stats.depthBands.map(value).max() ?? 1)
                VStack(spacing: 8) {
                    ForEach(stats.depthBands, id: \.lower) { band in
                        HStack(spacing: 8) {
                            Text(label(band))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 78, alignment: .leading)
                            GeometryReader { geo in
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(byTime ? AnyShapeStyle(Color.indigo.gradient) : AnyShapeStyle(Color.blue.gradient))
                                    .frame(width: max(value(band) > 0 ? 4 : 0, geo.size.width * CGFloat(value(band) / most)))
                            }
                            .frame(height: 18)
                            Text(byTime ? StatsFormat.daysHours(band.seconds) : "\(band.dives)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: byTime ? 52 : 28, alignment: .trailing)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func value(_ band: DepthBand) -> Double {
        byTime ? band.seconds : Double(band.dives)
    }

    private func label(_ band: DepthBand) -> String {
        let lower = units.displayLength(band.lower).formatted(.number.precision(.fractionLength(0)))
        guard let upper = band.upper else { return "\(lower)+ \(units.lengthSymbol)" }
        return "\(lower)–\(units.displayLength(upper).formatted(.number.precision(.fractionLength(0)))) \(units.lengthSymbol)"
    }
}

/// Slopes-style grid of bests; each taps through to the dive.
private struct RecordsCard: View {
    let stats: DiveStats
    let units: UnitPreferences

    var body: some View {
        StatsCard(title: "Records", systemImage: "trophy") {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(stats.records) { record in
                    if let id = record.diveID {
                        NavigationLink(value: id) { tile(record) }.buttonStyle(.plain)
                    } else {
                        tile(record)
                    }
                }
            }
        }
    }

    private func tile(_ record: StatRecord) -> some View {
        switch record.kind {
        case .deepest: RecordTile(title: "Deepest", systemImage: "arrow.down.to.line", value: Formatting.measure(record.value, .length, units), date: record.date)
        case .longestDive: RecordTile(title: "Longest Dive", systemImage: "timer", value: Formatting.duration(record.value), date: record.date)
        case .coldestWater: RecordTile(title: "Coldest Water", systemImage: "thermometer.snowflake", value: Formatting.measure(record.value, .temperature, units), date: record.date)
        case .warmestWater: RecordTile(title: "Warmest Water", systemImage: "thermometer.sun", value: Formatting.measure(record.value, .temperature, units), date: record.date)
        case .mostDivesInADay: RecordTile(title: "Most in a Day", systemImage: "calendar", value: String(localized: "\(Int(record.value)) dives"), date: record.date)
        case .longestDayUnderwater: RecordTile(title: "Longest Day", systemImage: "sun.max", value: Formatting.duration(record.value), date: record.date)
        case .bestSAC: RecordTile(title: "Best SAC", systemImage: "lungs", value: StatsFormat.sac(record.value, units), date: record.date)
        }
    }
}

private struct StatsGasCard: View {
    let stats: DiveStats
    let units: UnitPreferences
    let access: FeatureAccess

    var body: some View {
        StatsCard(title: "Gas", systemImage: "circle.hexagongrid") {
            HStack {
                BigNumber(value: "\(stats.airDives)", caption: "air")
                BigNumber(value: "\(stats.nitroxDives)", caption: "nitrox")
                BigNumber(value: "\(stats.trimixDives)", caption: "trimix")
            }
            if stats.sacTrend.count > 1 {
                ProLocked(access: access, what: String(localized: "SAC trends")) {
                    Chart {
                        ForEach(stats.sacTrend) { point in
                            PointMark(x: .value("Date", point.date), y: .value("SAC", units.displayPressure(point.value)))
                                .symbolSize(14)
                                .foregroundStyle(.secondary.opacity(0.35))
                        }
                        // The trend, smoothed (Serge, 2026-12-18).
                        ForEach(DiveTrends.smoothed(stats.sacTrend)) { point in
                            LineMark(x: .value("Date", point.date), y: .value("Trend", units.displayPressure(point.value)))
                                .interpolationMethod(.monotone)
                                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                        }
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartXScale(domain: (stats.sacTrend.map(\.date).min() ?? .now)...(stats.sacTrend.map(\.date).max() ?? .now))
                    .chartYAxisLabel("\(units.pressureSymbol)/min")
                    .frame(height: 130)
                }
            }
        }
    }
}

/// Slopes' Compare: this year against an earlier one, running totals.
private struct CompareCard: View {
    let allDives: [DiveLog]
    let year: Int
    let access: FeatureAccess
    @State private var metric: DiveStats.CompareMetric = .dives
    @State private var against: Int?

    private var earlierYears: [Int] { DiveStats.periods(for: allDives).compactMap(\.year).filter { $0 < year } }

    var body: some View {
        if !earlierYears.isEmpty {
            StatsCard(title: "Compare", systemImage: "chart.line.uptrend.xyaxis") {
                ProLocked(access: access, what: String(localized: "Year comparisons")) {
                    let other = against ?? earlierYears[0]
                    let current = DiveStats.cumulative(allDives, year: year, metric: metric)
                    let previous = DiveStats.cumulative(allDives, year: other, metric: metric)
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Measure", selection: $metric) {
                            Text("Dives").tag(DiveStats.CompareMetric.dives)
                            Text("Hours").tag(DiveStats.CompareMetric.hours)
                            Text("Sites").tag(DiveStats.CompareMetric.sites)
                            Text("Species").tag(DiveStats.CompareMetric.species)
                        }
                        .pickerStyle(.segmented)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(earlierYears, id: \.self) { y in
                                    Button("vs \(String(y))") { against = y }
                                        .buttonStyle(.bordered)
                                        .tint(y == other ? Color.accentColor : Color.secondary)
                                }
                            }
                        }
                        let now = current.last?.value ?? 0
                        let then = previous.last?.value ?? 0
                        let diff = now - then
                        let amount = diff.formatted(.number.precision(.fractionLength(0...1)))
                        Text(verbatim: (diff >= 0 ? "+" : "") + amount + " vs " + String(other))
                            .font(.headline)
                            .foregroundStyle(diff >= 0 ? .green : .red)
                        Chart {
                            ForEach(current) { point in
                                LineMark(x: .value("Day", DiveStats.dayOfYear(point)), y: .value("Total", point.value), series: .value("Year", String(year)))
                                    .foregroundStyle(by: .value("Year", String(year)))
                                    .interpolationMethod(.stepEnd)
                            }
                            ForEach(previous) { point in
                                LineMark(x: .value("Day", DiveStats.dayOfYear(point)), y: .value("Total", point.value), series: .value("Year", String(other)))
                                    .foregroundStyle(by: .value("Year", String(other)))
                                    .interpolationMethod(.stepEnd)
                            }
                        }
                        .chartXScale(domain: 1...366)
                        .chartXAxis {
                            AxisMarks(values: [1, 91, 182, 274]) { value in
                                AxisValueLabel { Text(StatsFormat.month(((value.as(Int.self) ?? 1) - 1) / 31)) }
                            }
                        }
                        .frame(height: 150)
                    }
                }
            }
        }
    }
}

// MARK: - Places

private struct PlacesCard: View {
    let stats: DiveStats

    var body: some View {
        StatsCard(title: "Countries & Continents", systemImage: "globe.americas") {
            HStack {
                BigNumber(value: "\(stats.countryCodes.count)", caption: "countries")
                BigNumber(value: "\(stats.continents.count)", caption: "continents")
                BigNumber(value: "\(stats.siteCount)", caption: "sites")
            }
            if !stats.continents.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(stats.continents) { continent in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(continent.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text("\(StatsFormat.percent(continent.dives, of: stats.diveCount)) · \(continent.dives) dives")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
            if !stats.countries.isEmpty {
                RankedBars(items: stats.countries, showFlags: true, tint: .orange)
            }
        }
    }
}

// MARK: - Life and environment

private struct LifeCard: View {
    let stats: DiveStats

    var body: some View {
        StatsCard(title: "Marine Life", systemImage: "fish") {
            HStack {
                BigNumber(value: "\(stats.speciesSeen)", caption: "species seen")
                BigNumber(value: "\(stats.newSpecies)", caption: "new to you")
                BigNumber(value: "\(stats.animalGroups.count)", caption: "animal groups")
            }
            if stats.topSpecies.isEmpty {
                Text("Add the species you see to a dive and they're counted here.").font(.footnote).foregroundStyle(.secondary)
            } else {
                RankedBars(items: stats.topSpecies, tint: .mint)
            }
            if !stats.animalGroups.isEmpty {
                FlowChips(items: stats.animalGroups.map { "\($0.name) · \($0.dives)" })
            }
        }
    }
}

private struct WaterCard: View {
    let stats: DiveStats
    let units: UnitPreferences
    let access: FeatureAccess

    var body: some View {
        StatsCard(title: "Water", systemImage: "water.waves") {
            HStack {
                BigNumber(value: stats.waterTemperatureRange.map { "\(Formatting.measure($0.lowerBound, .temperature, units))–\(Formatting.measure($0.upperBound, .temperature, units))" } ?? "–",
                          caption: "water temperature", size: .title3.weight(.bold))
            }
            HStack {
                BigNumber(value: stats.averageVisibilityMeters.map { Formatting.measure($0, .length, units) } ?? "–", caption: "average visibility", size: .title3.weight(.semibold))
                BigNumber(value: stats.bestVisibilityMeters.map { Formatting.measure($0, .length, units) } ?? "–", caption: "best visibility", size: .title3.weight(.semibold))
            }
            HStack {
                BigNumber(value: "\(stats.saltDives)", caption: "salt", size: .title3.weight(.semibold))
                BigNumber(value: "\(stats.freshDives)", caption: "fresh", size: .title3.weight(.semibold))
                BigNumber(value: "\(stats.dayDives)", caption: "day", size: .title3.weight(.semibold))
                BigNumber(value: "\(stats.nightDives)", caption: "night", size: .title3.weight(.semibold))
            }
        }
    }
}

private struct MoonCard: View {
    let stats: DiveStats

    var body: some View {
        StatsCard(title: "Moon at Dive Time", systemImage: "moon.stars") {
            ForEach(stats.moonPhases.indices, id: \.self) { i in
                HStack {
                    Text(StatsFormat.moon(stats.moonPhases[i].phase)).font(.subheadline)
                    Spacer()
                    Text("\(stats.moonPhases[i].dives)").font(.subheadline.weight(.semibold)).monospacedDigit()
                }
            }
        }
    }
}

// MARK: - Gear

private struct StatsGearCard: View {
    let stats: DiveStats

    var body: some View {
        StatsCard(title: "Most-Used Gear", systemImage: "backpack") {
            ForEach(GearUse.Role.allCases, id: \.self) { role in
                if let top = stats.gear.first(where: { $0.role == role }) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(StatsFormat.gearRole(role)).font(.caption).foregroundStyle(.secondary)
                            Text(top.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(top.dives) dives").font(.subheadline).monospacedDigit()
                            Text(StatsFormat.daysHours(top.seconds)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

/// Wrapping chips.
private struct FlowChips: View {
    let items: [String]
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack { ForEach(items, id: \.self) { Chip(text: $0) } }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack { ForEach(items, id: \.self) { Chip(text: $0) } }
            }
        }
    }
}

#Preview("Stats") {
    StatsView().environment(AppEnvironment.preview())
}

#Preview("Stats, dark") {
    StatsView().environment(AppEnvironment.preview()).preferredColorScheme(.dark)
}

#Preview("Stats, empty") {
    StatsView().environment(AppEnvironment.preview(dives: []))
}

#Preview("Stats, free tier, imperial") {
    StatsView().environment(AppEnvironment.preview(units: .imperial, tier: .free))
}
