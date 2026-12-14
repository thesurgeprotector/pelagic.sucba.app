import SwiftUI
import PelagicKit

/// Sun, moon and tide rows for the Conditions card. All worked out by the
/// app (sun and moon on the device, tide from the conditions lookup), so
/// each carries the "Auto" tag.
struct DiveSkyRows: View {
    let sky: DiveSky
    let timeZone: TimeZone
    @Environment(\.dateTimePreferences) private var dateTime

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            Text("Sun, moon and tide")
                .font(.subheadline.weight(.semibold))
            if let sun = sky.sun {
                SkyRow("Sunrise", icon: "sunrise.fill", value: sun.sunrise.map { dateTime.time($0, timeZone: timeZone) } ?? polar(sun))
                SkyRow("Sunset", icon: "sunset.fill", value: sun.sunset.map { dateTime.time($0, timeZone: timeZone) })
            }
            if let period = sky.period {
                SkyRow("Dive started", icon: Self.periodIcon(period), value: Self.periodLabel(period))
            }
            if let moon = sky.moon {
                SkyRow("Moon", icon: Self.moonIcon(moon.name), value: "\(Self.moonLabel(moon.name)), \(Int((moon.illumination * 100).rounded())) % lit")
            }
            if let tide = sky.tide {
                SkyRow("Tide", icon: tide.stage == .falling || tide.stage == .high ? "water.waves.and.arrow.down" : "water.waves.and.arrow.up", value: tideText(tide))
                Text("Tide from the sea-level model: a guide to its direction, not a tide table.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let missing = sky.missingTide {
                Label(Self.missingTideText(missing), systemImage: "water.waves")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func polar(_ sun: SunTimes.Day) -> String? {
        if sun.alwaysUp { return String(localized: "Sun up all day") }
        if sun.alwaysDown { return String(localized: "Sun down all day") }
        return nil
    }

    /// "Rising, 2 h 10 min after low" or "High tide".
    private func tideText(_ tide: TideStage) -> String {
        switch tide.stage {
        case .high: return String(localized: "High tide")
        case .low: return String(localized: "Low tide")
        case .rising, .falling:
            let stage = tide.stage == .rising ? String(localized: "Rising") : String(localized: "Falling")
            guard let previous = tide.previous, let mid = sky.tideTime else { return stage }
            let since = Formatting.duration(mid.timeIntervalSince(previous.time))
            let turn = previous.kind == .high ? String(localized: "high") : String(localized: "low")
            return String(localized: "\(stage), \(since) after \(turn)")
        }
    }

    static func periodLabel(_ period: DaylightPeriod) -> String {
        switch period {
        case .day: String(localized: "In daylight")
        case .dawn: String(localized: "Before sunrise (early morning dive)")
        case .night: String(localized: "After dark (night dive)")
        }
    }

    static func missingTideText(_ missing: DiveSky.MissingTide) -> String {
        switch missing {
        case .notLookedUp: String(localized: "No tide yet: it comes with the weather and sea lookup. Add a pin or site, or use Fill Conditions for Past Dives in Settings.")
        case .tooOld: String(localized: "No tide: sea-level data starts in 2022.")
        case .noData: String(localized: "No tide data for this spot.")
        }
    }

    static func periodIcon(_ period: DaylightPeriod) -> String {
        switch period {
        case .day: "sun.max.fill"
        case .dawn: "sun.horizon.fill"
        case .night: "moon.stars.fill"
        }
    }

    static func moonIcon(_ name: MoonPhase.Name) -> String {
        switch name {
        case .new: "moonphase.new.moon"
        case .waxingCrescent: "moonphase.waxing.crescent"
        case .firstQuarter: "moonphase.first.quarter"
        case .waxingGibbous: "moonphase.waxing.gibbous"
        case .full: "moonphase.full.moon"
        case .waningGibbous: "moonphase.waning.gibbous"
        case .lastQuarter: "moonphase.last.quarter"
        case .waningCrescent: "moonphase.waning.crescent"
        }
    }

    static func moonLabel(_ name: MoonPhase.Name) -> String {
        switch name {
        case .new: String(localized: "New moon")
        case .waxingCrescent: String(localized: "Waxing crescent")
        case .firstQuarter: String(localized: "First quarter")
        case .waxingGibbous: String(localized: "Waxing gibbous")
        case .full: String(localized: "Full moon")
        case .waningGibbous: String(localized: "Waning gibbous")
        case .lastQuarter: String(localized: "Last quarter")
        case .waningCrescent: String(localized: "Waning crescent")
        }
    }
}

/// A row with a small symbol before its label and the "Auto" tag.
private struct SkyRow: View {
    let label: LocalizedStringKey
    let icon: String
    let value: String?

    init(_ label: LocalizedStringKey, icon: String, value: String?) {
        self.label = label
        self.icon = icon
        self.value = value
    }

    var body: some View {
        if let value {
            HStack(alignment: .firstTextBaseline) {
                Label {
                    Text(label)
                } icon: {
                    Image(systemName: icon).symbolRenderingMode(.multicolor)
                }
                .foregroundStyle(.secondary)
                Spacer(minLength: 16)
                AutoTag()
                Text(value).multilineTextAlignment(.trailing)
            }
            .font(.subheadline)
        }
    }
}

#Preview("Sky rows") {
    let dive = SampleDives.nightShore
    return ScrollView {
        Card(title: "Conditions", systemImage: "cloud.sun") {
            if let sky = DiveSky.make(for: dive, settings: LogAutomationSettings()) {
                DiveSkyRows(sky: sky, timeZone: dive.timeZone)
            } else {
                Text("Add a pin to see sunrise and sunset.").foregroundStyle(.secondary)
            }
        }
        .padding()
    }
    .background(Color(.systemGroupedBackground))
}

#Preview("Sky rows, dark") {
    let dive = SampleDives.morningReef
    return ScrollView {
        Card(title: "Conditions", systemImage: "cloud.sun") {
            if let sky = DiveSky.make(for: dive, settings: LogAutomationSettings()) {
                DiveSkyRows(sky: sky, timeZone: dive.timeZone)
            }
        }
        .padding()
    }
    .background(Color(.systemGroupedBackground))
    .preferredColorScheme(.dark)
}
