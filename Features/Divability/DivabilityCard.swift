import SwiftUI
import PelagicKit

/// How good a place looks for diving: today for everyone, the week ahead
/// with Pro (`conditions`).
struct DivabilityCard: View {
    let coordinate: Coordinate
    let water: WaterType
    let countryCode: String?
    @Environment(AppEnvironment.self) private var env
    @State private var phase = Phase.loading
    @State private var attempt = 0

    enum Phase {
        case loading
        case loaded(ForecastService.Report)
        case failed
    }

    var body: some View {
        Card(title: "Divability", systemImage: "gauge.with.dots.needle.67percent") {
            switch phase {
            case .loading:
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Checking the forecast…").font(.subheadline).foregroundStyle(.secondary)
                }
            case .failed:
                Label("The forecast couldn't be loaded. It needs a connection.", systemImage: "wifi.slash")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Try Again") { attempt += 1 }
                    .font(.subheadline.weight(.medium))
            case .loaded(let report):
                DivabilityReport(report: report, access: env.entitlements.access(to: .conditions), units: env.preferences.units)
            }
        }
        .task(id: attempt) { await load() }
    }

    private func load() async {
        if case .failed = phase { phase = .loading }
        do {
            phase = .loaded(try await env.forecasts.report(at: coordinate, includeSea: water != .fresh, countryCode: countryCode))
        } catch {
            if !Task.isCancelled { phase = .failed }
        }
    }
}

/// A loaded forecast: the chosen day's score, why, its best hours and
/// tides, and a strip of the days ahead.
private struct DivabilityReport: View {
    let report: ForecastService.Report
    let access: FeatureAccess
    let units: UnitPreferences
    @Environment(\.dateTimePreferences) private var dateTime
    @State private var chosen: Date?

    var body: some View {
        let days = DivabilityDay.days(in: report.forecast, alerts: report.alerts)
        let zone = report.forecast.timeZone
        VStack(alignment: .leading, spacing: 14) {
            if let today = days.first {
                let shown = access.canEdit ? (days.first { $0.date == chosen } ?? today) : today
                day(shown, isToday: shown.date == today.date, zone: zone)
                if days.count > 1 {
                    Divider()
                    if access.canEdit {
                        DayStrip(days: days, zone: zone, chosen: shown.date) { chosen = $0 }
                    } else {
                        ProBadge(text: String(localized: "The days ahead are part of \(Brand.proName)."))
                    }
                }
            } else {
                Text("There's no forecast for this spot right now.").font(.subheadline).foregroundStyle(.secondary)
            }
            Divider()
            MarineAlertRows(alerts: report.alerts, warnings: report.warnings, timeZone: zone)
            ForecastFootnote(report: report, timeZone: zone)
        }
    }

    @ViewBuilder
    private func day(_ day: DivabilityDay, isToday: Bool, zone: TimeZone) -> some View {
        HStack(spacing: 14) {
            ScoreRing(score: day.best?.divability.score)
            VStack(alignment: .leading, spacing: 3) {
                Text(isToday ? String(localized: "Today") : dateTime.date(day.date, timeZone: zone))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                if let best = day.best {
                    Text(DivabilityStyle.title(best.divability.band)).font(.title3.weight(.bold))
                    Text("Best \(dateTime.time(best.start, timeZone: zone)) to \(dateTime.time(best.end, timeZone: zone))")
                        .font(.subheadline)
                } else {
                    Text(isToday ? "No daylight hours left to score today." : "Not enough forecast to score this day.")
                        .font(.subheadline)
                }
            }
        }
        if let best = day.best {
            DivabilityReasons(divability: best.divability, conditions: best.conditions, units: units)
            CardRow("Sea temp", best.conditions.seaSurfaceTemperatureCelsius.map { Formatting.measure($0, .temperature, units) })
        }
        TideTurnsRow(turns: day.tides, timeZone: zone)
    }
}

/// Small scores for each day; tap one to see it.
private struct DayStrip: View {
    let days: [DivabilityDay]
    let zone: TimeZone
    let chosen: Date
    let choose: (Date) -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(days) { day in
                    Button { choose(day.date) } label: {
                        VStack(spacing: 6) {
                            Text(label(day.date)).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            ScoreRing(score: day.best?.divability.score, size: 38)
                        }
                        .padding(.vertical, 8)
                        // Five and a half days fit (two and a half at the
                        // largest text sizes), so it's clear there are more.
                        .containerRelativeFrame(.horizontal, count: textSize.isAccessibilitySize ? 5 : 11, span: 2, spacing: 6)
                        .background(day.date == chosen ? Color(.tertiarySystemFill) : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(day.date == chosen ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func label(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).day()
        style.timeZone = zone
        return date.formatted(style)
    }
}

private struct CardPreview: View {
    var water = WaterType.salt
    var body: some View {
        ScrollView {
            DivabilityCard(coordinate: Coordinate(latitude: 9.5, longitude: 123.25), water: water, countryCode: "PH").padding()
        }
        .background(Color(.systemGroupedBackground))
    }
}

#Preview("Week ahead") { CardPreview().environment(AppEnvironment.preview()) }
#Preview("Free, dark") { CardPreview().environment(AppEnvironment.preview(tier: .free)).preferredColorScheme(.dark) }
#Preview("Advisory, imperial") { CardPreview().environment(AppEnvironment.preview(units: .imperial, forecasts: .warning)) }
#Preview("Loading") { CardPreview().environment(AppEnvironment.preview(forecasts: .loading)) }
#Preview("No forecast") { CardPreview().environment(AppEnvironment.preview(forecasts: .empty)) }
#Preview("Offline, dark") { CardPreview().environment(AppEnvironment.preview(forecasts: .offline)).preferredColorScheme(.dark) }
