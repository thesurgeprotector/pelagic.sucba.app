import SwiftUI
import PelagicKit

/// The score in a ring, colored by band.
struct ScoreRing: View {
    let score: Int?
    var size: CGFloat = 64

    var body: some View {
        ZStack {
            Circle().stroke(Color(.tertiarySystemFill), lineWidth: size * 0.11)
            if let score {
                Circle()
                    .trim(from: 0, to: max(0.02, Double(score) / 100))
                    .stroke(DivabilityStyle.color(Divability.Band(score: score)), style: StrokeStyle(lineWidth: size * 0.11, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            Text(score.map { $0.formatted() } ?? "–")
                .font(.system(size: size * 0.36, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .padding(size * 0.055) // half the line, so it stays inside its frame
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Divability"))
        .accessibilityValue(score.map { Text("\($0) out of 100, \(DivabilityStyle.title(Divability.Band(score: $0)))") } ?? Text("No score"))
    }
}

enum DivabilityStyle {
    static func color(_ band: Divability.Band) -> Color {
        switch band {
        case .great: .green
        case .good: .mint
        case .fair: .yellow
        case .poor: .orange
        case .bad: .red
        }
    }

    static func title(_ band: Divability.Band) -> String {
        switch band {
        case .great: String(localized: "Great")
        case .good: String(localized: "Good")
        case .fair: String(localized: "Fair")
        case .poor: String(localized: "Poor")
        case .bad: String(localized: "Bad")
        }
    }

    static func title(_ factor: Divability.Factor) -> LocalizedStringKey {
        switch factor {
        case .waves: "Waves"
        case .surge: "Surge"
        case .wind: "Wind"
        case .current: "Current"
        case .weather: "Weather"
        case .runoff: "Recent rain"
        }
    }

    static func symbol(_ factor: Divability.Factor) -> String {
        switch factor {
        case .waves: "water.waves"
        case .surge: "arrow.left.and.right"
        case .wind: "wind"
        case .current: "arrow.right.to.line"
        case .weather: "cloud.rain"
        case .runoff: "drop"
        }
    }

    /// What the forecast says about a factor, e.g. "1.2 m" or "14 kn, gusts 20 kn".
    static func detail(_ part: Divability.Part, _ hour: MeasuredConditions, _ units: UnitPreferences) -> String {
        let penalty = part.penalty
        switch part.factor {
        case .waves:
            return hour.waveHeightMeters.map { Formatting.measure($0, .length, units) } ?? ""
        case .surge:
            let depth = Formatting.depth(Divability.surgeDepthMeters, units)
            return switch penalty {
            case ..<15: String(localized: "Light at \(depth)")
            case ..<45: String(localized: "Moderate at \(depth)")
            default: String(localized: "Strong at \(depth)")
            }
        case .wind:
            guard let speed = hour.windSpeedMetersPerSecond else { return "" }
            guard let gust = hour.windGustMetersPerSecond, gust > speed else { return knots(speed) }
            return String(localized: "\(knots(speed)), gusts \(knots(gust))")
        case .current:
            return hour.currentSpeedMetersPerSecond.map { knots($0, digits: 1) } ?? ""
        case .weather:
            return hour.weatherCode.map(weather) ?? ""
        case .runoff:
            return String(localized: "May cloud the water")
        }
    }

    static func knots(_ metersPerSecond: Double, digits: Int = 0) -> String {
        UnitConversion.knots(fromMetersPerSecond: metersPerSecond).formatted(.number.precision(.fractionLength(0...digits))) + " kn"
    }

    /// WMO weather codes in plain words.
    static func weather(_ code: Int) -> String {
        switch code {
        case 0, 1: String(localized: "Clear")
        case 2: String(localized: "Partly cloudy")
        case 3: String(localized: "Overcast")
        case 45, 48: String(localized: "Fog")
        case 51...57: String(localized: "Drizzle")
        case 65, 67, 82: String(localized: "Heavy rain")
        case 61...64, 66, 80, 81: String(localized: "Rain")
        case 71...77, 85, 86: String(localized: "Snow")
        case 95...99: String(localized: "Thunderstorms")
        default: String(localized: "Unsettled")
        }
    }
}

/// What pulled a score down, most first, with the forecast's numbers.
struct DivabilityReasons: View {
    let divability: Divability
    let conditions: MeasuredConditions
    let units: UnitPreferences

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let alert = divability.cappedBy {
                Label("Held at \(divability.score) or less by a \(alert.event)", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            if divability.parts.isEmpty, divability.cappedBy == nil {
                Label("Nothing in the forecast takes points off.", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            }
            ForEach(divability.parts, id: \.factor) { part in
                HStack(alignment: .firstTextBaseline) {
                    Label(DivabilityStyle.title(part.factor), systemImage: DivabilityStyle.symbol(part.factor))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    Text(DivabilityStyle.detail(part, conditions, units)).multilineTextAlignment(.trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.subheadline)
    }
}

/// Official warnings, or an honest line about why none are shown.
struct MarineAlertRows: View {
    let alerts: [MarineAlert]
    let warnings: ForecastService.Report.Warnings
    let timeZone: TimeZone
    /// The alerts are the ones in force during a planned dive.
    var forPlan = false
    @Environment(\.dateTimePreferences) private var dateTime

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(alerts) { alert in
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: alert.event).font(.subheadline.weight(.semibold))
                        if let span = span(alert) { Text(span).font(.caption).foregroundStyle(.secondary) }
                    }
                } icon: {
                    Image(systemName: alert.level == .watch ? "info.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(alert.level == .warning ? .red : .orange)
                }
            }
            Group {
                switch warnings {
                case .checked:
                    if forPlan {
                        if alerts.isEmpty { Text("No wind, sea or storm warnings issued yet for the time of this dive. They come out only shortly ahead, so check again before you go.") }
                    } else if alerts.isEmpty {
                        Text("No wind, sea or storm warnings from the US National Weather Service here.")
                    }
                case .notChecked:
                    Text("Official warnings couldn't be checked. Look at the local marine forecast.")
                case .notCovered:
                    Text("Official warnings aren't covered in this country. Look at the local marine forecast.")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func span(_ alert: MarineAlert) -> String? {
        let start = alert.starts.flatMap { $0 > .now ? dateTime.dateAndTime($0, timeZone: timeZone) : nil }
        let end = alert.ends.map { dateTime.dateAndTime($0, timeZone: timeZone) }
        switch (start, end) {
        case (let start?, let end?): return String(localized: "\(start) to \(end)")
        case (let start?, nil): return String(localized: "From \(start)")
        case (nil, let end?): return String(localized: "Until \(end)")
        case (nil, nil): return nil
        }
    }
}

/// The caveat, age and credits under every score.
struct ForecastFootnote: View {
    let report: ForecastService.Report
    let timeZone: TimeZone
    @Environment(\.dateTimePreferences) private var dateTime

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if report.isSaved {
                Label("You're offline or the forecast couldn't be loaded. This one was saved \(dateTime.dateAndTime(report.forecast.fetchedAt, timeZone: .current)).", systemImage: "icloud.slash")
                    .foregroundStyle(.orange)
            }
            Text("\(Brand.appName)'s own guide from model forecasts, not safety advice. It doesn't know the site's shelter, the entry or your experience. Tide times are estimates: check a local tide table.")
            Link(OpenMeteo.attribution, destination: OpenMeteo.homepage)
            if report.warnings != .notCovered {
                Link(NationalWeatherService.attribution, destination: NationalWeatherService.homepage)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// Highs and lows with their times.
struct TideTurnsRow: View {
    let turns: [TideStage.Turn]
    let timeZone: TimeZone
    @Environment(\.dateTimePreferences) private var dateTime

    var body: some View {
        if !turns.isEmpty {
            CardRow("Tide", turns.map { turn in
                let time = dateTime.time(turn.time, timeZone: timeZone)
                return turn.kind == .high ? String(localized: "High \(time)") : String(localized: "Low \(time)")
            }.joined(separator: "\n"))
        }
    }
}

#Preview("Rings") {
    HStack { ForEach([92, 71, 48, 27, 8], id: \.self) { ScoreRing(score: $0) } }.padding()
}

#Preview("Rings, dark") {
    HStack { ForEach([92, 48, 8], id: \.self) { ScoreRing(score: $0) }; ScoreRing(score: nil) }.padding().preferredColorScheme(.dark)
}
