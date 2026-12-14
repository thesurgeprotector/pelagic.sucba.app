import SwiftUI
import PelagicKit

/// A conditions row that can carry a small "Auto" tag when a weather
/// lookup filled it rather than the diver.
struct ConditionsRow: View {
    let label: LocalizedStringKey
    let value: String?
    let auto: Bool

    init(_ label: LocalizedStringKey, _ value: String?, auto: Bool) {
        self.label = label
        self.value = value
        self.auto = auto
    }

    var body: some View {
        if let value {
            HStack(alignment: .firstTextBaseline) {
                Text(label).foregroundStyle(.secondary)
                Spacer(minLength: 16)
                if auto { AutoTag() }
                Text(value).multilineTextAlignment(.trailing)
            }
            .font(.subheadline)
        }
    }
}

struct AutoTag: View {
    var body: some View {
        Text("Auto")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.quaternary, in: Capsule())
            .accessibilityLabel("Filled in automatically")
    }
}

/// The looked-up readings in numbers: sea temperature, waves, swell, wind,
/// current, cloud and rain, with the model caveat and the data credit.
struct MeasuredConditionsSection: View {
    let measured: MeasuredConditions
    let units: UnitPreferences
    let timeZone: TimeZone
    @Environment(\.dateTimePreferences) private var dateTime

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            Text("Weather and sea at \(dateTime.time(measured.time, timeZone: timeZone))")
                .font(.subheadline.weight(.semibold))
            CardRow("Sea temp", measured.seaSurfaceTemperatureCelsius.map { Formatting.measure($0, .temperature, units) })
            CardRow("Air temp", measured.airTemperatureCelsius.map { Formatting.measure($0, .temperature, units) })
            CardRow("Waves", sea(measured.waveHeightMeters, measured.wavePeriodSeconds, measured.waveDirectionDegrees))
            CardRow("Swell", sea(measured.swellHeightMeters, measured.swellPeriodSeconds, measured.swellDirectionDegrees))
            CardRow("Wind", wind)
            CardRow("Current", current)
            CardRow("Cloud", measured.cloudCoverPercent.map { "\(Int($0.rounded())) %" })
            CardRow("Rain", rain)
            Text("Model estimates for the area, not readings at the site. Currents near shore are the roughest guess.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Link(OpenMeteo.attribution, destination: OpenMeteo.homepage)
                .font(.caption)
        }
    }

    /// "1.2 m · 7 s from NE"
    private func sea(_ height: Double?, _ period: Double?, _ direction: Double?) -> String? {
        guard let height else { return nil }
        var parts = [Formatting.measure(height, .length, units)]
        if let period { parts.append("\(Int(period.rounded())) s") }
        var text = parts.joined(separator: " · ")
        if let direction { text += " " + String(localized: "from \(Compass.point(direction))") }
        return text
    }

    /// "12 kn from NE, gusts 18 kn"
    private var wind: String? {
        guard let speed = measured.windSpeedMetersPerSecond else { return nil }
        var text = Self.knots(speed)
        if let direction = measured.windDirectionDegrees { text += " " + String(localized: "from \(Compass.point(direction))") }
        if let gust = measured.windGustMetersPerSecond { text += ", " + String(localized: "gusts \(Self.knots(gust))") }
        return text
    }

    /// "0.8 kn toward W"
    private var current: String? {
        guard let speed = measured.currentSpeedMetersPerSecond else { return nil }
        var text = Self.knots(speed, digits: 1)
        if let direction = measured.currentDirectionDegrees { text += " " + String(localized: "toward \(Compass.point(direction))") }
        return text
    }

    private var rain: String? {
        guard let mm = measured.precipitationMillimeters else { return nil }
        if mm < 0.1 { return String(localized: "None") }
        let shown = units.depth == .metric ? mm : mm / 25.4
        let symbol = units.depth == .metric ? "mm" : "in"
        return shown.formatted(.number.precision(.fractionLength(0...(units.depth == .metric ? 1 : 2)))) + " \(symbol)"
    }

    private static func knots(_ metersPerSecond: Double, digits: Int = 0) -> String {
        UnitConversion.knots(fromMetersPerSecond: metersPerSecond).formatted(.number.precision(.fractionLength(0...digits))) + " kn"
    }
}

#Preview("Readings") {
    ScrollView {
        ConditionsCard(environment: SampleDives.morningReef.environment, units: .metric, edit: {})
            .padding()
    }
    .background(Color(.systemGroupedBackground))
}

#Preview("Readings, imperial, dark") {
    ScrollView {
        ConditionsCard(environment: SampleDives.morningReef.environment, units: .imperial, edit: {})
            .padding()
    }
    .background(Color(.systemGroupedBackground))
    .preferredColorScheme(.dark)
}
