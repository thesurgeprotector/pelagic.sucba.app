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
                ConditionsRow("Sunrise", sun.sunrise.map { dateTime.time($0, timeZone: timeZone) } ?? polar(sun), auto: true)
                ConditionsRow("Sunset", sun.sunset.map { dateTime.time($0, timeZone: timeZone) }, auto: true)
            }
            if let period = sky.period {
                ConditionsRow("Dive started", Self.periodLabel(period), auto: true)
            }
            if let moon = sky.moon {
                ConditionsRow("Moon", "\(Self.moonLabel(moon.name)), \(Int((moon.illumination * 100).rounded())) % lit", auto: true)
            }
            if let tide = sky.tide {
                ConditionsRow("Tide", tideText(tide), auto: true)
                Text("Tide from the sea-level model: a guide to its direction, not a tide table.")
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
        case .dawn: String(localized: "Around sunrise (dawn dive)")
        case .dusk: String(localized: "Before sunset (dusk dive)")
        case .night: String(localized: "After dark (night dive)")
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
