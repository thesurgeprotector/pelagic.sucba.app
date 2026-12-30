import SwiftUI
import PelagicKit

// The dive page's free cards: stats, details, gas, tech, conditions, site,
// gear, buddies and notes. Each hides when it has nothing to show, and
// offers an "Add" prompt for what is still missing.

/// Two-column grid of big numbers under the hero, in the order the diver
/// chose in Settings. Stats with no value are skipped.
struct DiveStatsGrid: View {
    let dive: DiveLog
    let stats: [DivePageLayout.Stat]
    let units: UnitPreferences
    let surfaceInterval: TimeInterval?
    /// Settings > Automatic Details > Gas and SAC.
    var showsConsumption = true

    private struct Item { let label: LocalizedStringKey; let value: String; let symbol: String; let detail: String? }

    private func item(_ stat: DivePageLayout.Stat) -> Item? {
        let d = dive.details
        switch stat {
        case .maxDepth:
            return d.maxDepthMeters.map { Item(label: "Max depth", value: Formatting.measure($0, .length, units), symbol: "arrow.down.to.line", detail: d.averageDepthMeters.map { String(localized: "Avg \(Formatting.measure($0, .length, units))") }) }
        case .diveTime:
            return d.durationSeconds.map { Item(label: "Dive time", value: Formatting.duration($0), symbol: "clock", detail: d.bottomTimeSeconds.map { String(localized: "Bottom \(Formatting.duration($0))") }) }
        case .waterTemperature:
            return (dive.environment.bottomTemperatureCelsius ?? dive.samples.compactMap(\.temperatureCelsius).min()).map {
                Item(label: "Water", value: Formatting.measure($0, .temperature, units), symbol: "thermometer.medium", detail: dive.environment.surfaceTemperatureCelsius.map { String(localized: "Surface \(Formatting.measure($0, .temperature, units))") })
            }
        case .consumption:
            guard showsConsumption else { return nil }
            return GasConsumption.forDive(dive).map { consumption in
                let rmv = consumption.rmvLitersPerMinute.map { liters in
                    units.volume == .liters
                        ? liters.formatted(.number.precision(.fractionLength(1))) + " L/min"
                        : UnitConversion.cubicFeet(fromLiters: liters).formatted(.number.precision(.fractionLength(2))) + " cu ft/min"
                }
                return Item(label: "SAC", value: Formatting.measure(consumption.sacBarPerMinute, .pressure, units) + "/min", symbol: "lungs", detail: rmv.map { String(localized: "RMV \($0)") })
            }
        case .visibility:
            return dive.environment.visibilityMeters.map { Item(label: "Visibility", value: Formatting.measure($0, .length, units), symbol: "eye", detail: nil) }
        case .surfaceInterval:
            return surfaceInterval.map { seconds in
                if case .days = SurfaceInterval.display(seconds) {
                    return Item(label: "Surface interval", value: Formatting.surfaceInterval(seconds), symbol: "calendar", detail: String(localized: "Since last dive"))
                }
                return Item(label: "Surface interval", value: Formatting.duration(seconds), symbol: "sun.max", detail: nil)
            }
        }
    }

    var body: some View {
        let items = stats.compactMap(item)
        if !items.isEmpty {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    StatCard(label: item.label, value: item.value, systemImage: item.symbol, detail: item.detail)
                }
            }
        }
    }
}

/// A tappable card-sized prompt for something not logged yet.
struct AddCard: View {
    let title: LocalizedStringKey
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: systemImage).font(.headline)
                Spacer()
                Image(systemName: "plus.circle.fill").font(.title3)
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.tint)
    }
}

struct DetailsCard: View {
    let dive: DiveLog
    let units: UnitPreferences
    let edit: () -> Void

    var body: some View {
        let d = dive.details
        let hasRows = !d.diveTypes.isEmpty || d.course != nil || d.safetyStop != nil
        if hasRows {
            Card(title: "Dive Type", systemImage: "water.waves", actionTitle: "Edit", action: edit) {
                if !d.diveTypes.isEmpty {
                    FlowLayout {
                        ForEach(d.diveTypes.map(Labels.diveType).sorted(), id: \.self) { Chip(text: $0) }
                    }
                }
                CardRow("Course", d.course?.displayName)
                CardRow("Safety stop", d.safetyStop.map { "\(Formatting.duration($0.durationSeconds)) @ \(Formatting.measure($0.depthMeters, .length, units))" })
            }
        }
    }
}

struct GasCard: View {
    let dive: DiveLog
    let units: UnitPreferences
    /// Settings > Automatic Details > Gas and SAC.
    var showsGasUsed = true
    let edit: () -> Void

    var body: some View {
        let shown = dive.gas.tanksWithData
        if !shown.isEmpty {
            Card(title: shown.count > 1 ? "Tanks & Gas" : "Tank & Gas", systemImage: "gauge.with.dots.needle.67percent", actionTitle: "Edit", action: edit) {
                ForEach(Array(shown.enumerated()), id: \.offset) { position, entry in
                    TankRow(tank: entry.tank, index: entry.index, label: shown.count > 1 ? (position == 0 ? String(localized: "Back gas") : String(localized: "Stage \(position)")) : nil, units: units)
                }
                if showsGasUsed, let consumption = GasConsumption.forDive(dive) {
                    GasUsedRows(result: consumption, units: units)
                }
                TechRows(dive: dive, units: units)
            }
        }
    }
}

/// One tank: name, gas, and a bar showing how much was breathed.
private struct TankRow: View {
    let tank: TankUse
    /// Position in the dive's tanks; picks the bar color (matches the chart).
    let index: Int
    let label: String?
    let units: UnitPreferences

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    if let label { Text(label).font(.caption).foregroundStyle(.secondary) }
                    Text(Formatting.tank(tank.tank, units)).font(.subheadline.weight(.medium))
                }
                Spacer()
                Text(Formatting.gas(tank.mix))
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(gasColor.opacity(0.18), in: Capsule())
                    .foregroundStyle(gasColor)
            }
            if let start = tank.startPressureBar {
                let end = tank.endPressureBar
                VStack(alignment: .leading, spacing: 4) {
                    GeometryReader { geo in
                        let full = max(start, tank.tank.workingPressureBar ?? start)
                        let remaining = (end ?? start) / full
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color(.tertiarySystemFill))
                            Capsule().fill(TankColors.color(index).gradient).frame(width: geo.size.width * max(0.02, min(1, start / full)))
                                .opacity(0.35)
                            Capsule().fill(TankColors.color(index).gradient).frame(width: geo.size.width * max(0.02, min(1, remaining)))
                        }
                    }
                    .frame(height: 8)
                    HStack {
                        Text(Formatting.measure(start, .pressure, units))
                        Image(systemName: "arrow.right").imageScale(.small)
                        Text(end.map { Formatting.measure($0, .pressure, units) } ?? "–")
                        Spacer()
                        if let end, start > end {
                            Text("Used \(Formatting.measure(start - end, .pressure, units))")
                        }
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var gasColor: Color {
        switch tank.mix.kind {
        case .air: .blue
        case .nitrox: .green
        case .trimix, .heliox: .purple
        case .oxygen: .teal
        }
    }
}

/// Tech rows inside the gas card. Always shown when present, even without
/// Pro (lapsed Pro data stays readable).
private struct TechRows: View {
    let dive: DiveLog
    let units: UnitPreferences

    var body: some View {
        ForEach(Array(dive.details.decoStops.enumerated()), id: \.offset) { index, stop in
            CardRow("Deco stop \(index + 1)", "\(Formatting.duration(stop.durationSeconds)) @ \(Formatting.measure(stop.depthMeters, .length, units))")
        }
        if let low = dive.tech.gradientFactorLow, let high = dive.tech.gradientFactorHigh {
            CardRow("Gradient factors", "\(low)/\(high)")
        }
        CardRow("Tech equipment", dive.tech.equipment.isEmpty ? nil : dive.tech.equipment.joined(separator: ", "))
    }
}

struct ConditionsCard: View {
    let environment: DiveEnvironment
    let units: UnitPreferences
    var timeZone: TimeZone = .current
    /// Sun, moon and tide, when the diver has them switched on (Pro).
    var sky: DiveSky? = nil
    let edit: () -> Void

    var body: some View {
        if environment != DiveEnvironment() || sky != nil {
            Card(title: "Conditions", systemImage: "cloud.sun", actionTitle: "Edit", action: edit) {
                CardRow("Water", environment.water.map(Labels.water))
                ConditionsRow("Air temp", environment.airTemperatureCelsius.map { Formatting.measure($0, .temperature, units) }, auto: environment.autoFilled.contains(.airTemperature))
                ConditionsRow("Current", environment.current.map(Labels.strength), auto: environment.autoFilled.contains(.current))
                CardRow("Surge", environment.surge.map(Labels.strength))
                ConditionsRow("Waves", environment.waves.map(Labels.strength), auto: environment.autoFilled.contains(.waves))
                ConditionsRow("Weather", environment.weather.map(Labels.weather), auto: environment.autoFilled.contains(.weather))
                if let measured = environment.measured, !measured.isEmpty {
                    MeasuredConditionsSection(measured: measured, units: units, timeZone: timeZone)
                }
                if let sky {
                    DiveSkyRows(sky: sky, timeZone: timeZone)
                }
            }
        }
    }
}

struct SiteCard: View {
    @Environment(AppEnvironment.self) private var env
    let location: DiveLocation
    let edit: () -> Void

    var body: some View {
        Card(title: "Site", systemImage: "mappin.and.ellipse", actionTitle: "Edit", action: edit) {
            CardRow("Site", location.siteName)
            if let site = env.sites.registry.site(for: location) {
                NavigationLink {
                    DiveSiteDetailView(site: site, registry: env.sites.registry)
                } label: {
                    HStack {
                        Label("Site page", systemImage: "water.waves")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
            }
            CardRow("Area", location.region)
            CardRow("City / town", location.city)
            CardRow("State / region", location.stateOrRegion)
            CardRow("Country", location.resolvedCountry().map { "\($0.flag) \($0.name)" } ?? location.country)
            CardRow("Dive shop or boat", location.operatorName)
            if let coordinate = location.coordinate {
                CardRow("Pin", "\(coordinate.latitude.formatted(.number.precision(.fractionLength(4)))), \(coordinate.longitude.formatted(.number.precision(.fractionLength(4))))")
            }
        }
    }
}

struct GearCard: View {
    let gear: DiveGear
    let units: UnitPreferences
    let edit: () -> Void

    private var items: [(String, Image)] {
        var result: [(String, Image)] = []
        if let suit = gear.suit, suit.kind != .none { result.append((Labels.suit(suit, units: units), Image("GearWetsuit"))) }
        if let weight = gear.weightKilograms { result.append((Formatting.measure(weight, .weight, units), Image(systemName: "scalemass"))) }
        if !gear.bcd.isEmpty { result.append((gear.bcd, Image("GearBCD"))) }
        if !gear.regulator.isEmpty { result.append((gear.regulator, Image("GearRegulator"))) }
        for computer in gear.computers { result.append((computer, Image(systemName: "applewatch"))) }
        for camera in gear.cameras { result.append((camera, Image(systemName: "camera.fill"))) }
        for other in gear.other { result.append((other, Image(systemName: Self.symbol(forOther: other)))) }
        return result
    }

    /// A fitting icon for typed "other" gear, by keyword (English for now).
    static func symbol(forOther name: String) -> String {
        let text = name.lowercased()
        let table: [([String], String)] = [
            (["torch", "light", "lamp", "strobe"], "flashlight.on.fill"),
            (["camera", "gopro", "housing"], "camera"),
            (["fin"], "figure.pool.swim"),
            (["mask"], "eyeglasses"),
            (["knife", "cutter", "shears"], "scissors"),
            (["reel", "spool", "smb", "dsmb", "buoy"], "flag.fill"),
            (["hood", "glove", "boot", "sock"], "hand.raised"),
            (["compass"], "location.north.circle"),
        ]
        return table.first { keys, _ in keys.contains { text.contains($0) } }?.1 ?? "wrench.and.screwdriver"
    }

    var body: some View {
        Card(title: "Gear", systemImage: "backpack", actionTitle: "Edit", action: edit) {
            FlowLayout {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    Chip(text: item.0, icon: item.1)
                }
            }
        }
    }
}

struct BuddiesCard: View {
    let people: DivePeople
    /// The diver's cards, to name the one an instructor taught.
    var certifications: [Certification] = []
    let edit: () -> Void

    var body: some View {
        Card(title: "Buddies", systemImage: "person.2", actionTitle: "Edit", action: edit) {
            if !people.buddies.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(people.buddies, id: \.self) { name in
                            VStack(spacing: 6) {
                                InitialsAvatar(name: name, size: 52)
                                Text(name).font(.caption).lineLimit(1).frame(maxWidth: 72)
                            }
                        }
                    }
                }
            }
            if !people.guide.isEmpty {
                HStack(spacing: 12) {
                    InitialsAvatar(name: people.guide, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(people.guide).font(.subheadline.weight(.medium))
                        Text(guideLine).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var guideLine: String {
        let number = people.guideNumber.map { number in
            [people.guideAgency.map { $0 == .other ? "" : $0.shortName } ?? "", number].filter { !$0.isEmpty }.joined(separator: " ")
        }
        let role = people.guideRole == .instructor ? String(localized: "Instructor") : String(localized: "Guide")
        let taught = people.certification(in: certifications)?.course.displayName
        return [role, taught, people.guideCenter, number].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct NotesCard: View {
    let notes: DiveNotes
    let edit: () -> Void

    var body: some View {
        Card(title: "Notes", systemImage: "note.text", actionTitle: "Edit", action: edit) {
            if let rating = notes.rating {
                HStack(spacing: 2) {
                    ForEach(1...5, id: \.self) { star in
                        Image(systemName: star <= rating ? "star.fill" : "star")
                            .foregroundStyle(star <= rating ? AnyShapeStyle(.yellow) : AnyShapeStyle(.tertiary))
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(rating) of 5 stars"))
            }
            if !notes.text.isEmpty {
                Text(notes.text).font(.body)
            }
            if !notes.tags.isEmpty {
                FlowLayout {
                    ForEach(notes.tags, id: \.self) { TagPill(text: $0) }
                }
            }
        }
    }
}

#Preview("Info cards") {
    ScrollView {
        VStack(spacing: 12) {
            DiveStatsGrid(dive: SampleDives.morningReef, stats: DivePageLayout.defaultStats, units: .metric, surfaceInterval: 3600 * 2)
            DetailsCard(dive: SampleDives.morningReef, units: .metric, edit: {})
            GasCard(dive: SampleDives.computerLogged, units: .metric, edit: {})
            ConditionsCard(environment: SampleDives.morningReef.environment, units: .metric, edit: {})
            GearCard(gear: SampleDives.nightShore.gear, units: .metric, edit: {})
            BuddiesCard(people: SampleDives.morningReef.people, edit: {})
            NotesCard(notes: SampleDives.morningReef.notes, edit: {})
            AddCard(title: "Add notes and rating", systemImage: "note.text", action: {})
        }
        .padding()
    }
    .background(Color(.systemGroupedBackground))
}

#Preview("Info cards, imperial, dark") {
    ScrollView {
        VStack(spacing: 12) {
            DiveStatsGrid(dive: SampleDives.morningReef, stats: DivePageLayout.Stat.allCases, units: .imperial, surfaceInterval: nil)
            GasCard(dive: SampleDives.morningReef, units: .imperial, edit: {})
            GearCard(gear: SampleDives.morningReef.gear, units: .imperial, edit: {})
        }
        .padding()
    }
    .background(Color(.systemGroupedBackground))
    .preferredColorScheme(.dark)
}
