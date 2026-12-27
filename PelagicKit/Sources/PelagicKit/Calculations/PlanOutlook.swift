import Foundation

/// What to expect on a planned dive: the forecast at its hour, tide, sun,
/// moon and water temperature.
public struct PlanOutlook: Sendable, Equatable {
    public enum Forecast: Sendable, Equatable {
        /// The plan has no pin or site with one.
        case noPlace
        /// Too far ahead. The forecast reaches the dive from this date.
        case notYet(from: Date)
        /// The planned time has passed.
        case past
        /// The forecast couldn't be loaded, or has a gap at that hour.
        case unavailable
        case ready(MeasuredConditions, Divability)
    }

    public enum WaterTemperature: Sendable, Equatable {
        /// Sea surface, from the forecast.
        case forecast(celsius: Double)
        /// The site's usual range over the year.
        case usual(min: Double?, max: Double?)
    }

    public var forecast: Forecast
    /// The day around the dive, with its best window. Nil without a forecast.
    public var day: DivabilityDay?
    public var tide: TideStage?
    public var slacks: [Tides.Slack]
    public var sun: SunTimes.Day?
    public var period: DaylightPeriod?
    public var moon: MoonPhase
    public var waterTemperature: WaterTemperature?
    /// Official alerts in force during the dive.
    public var alerts: [MarineAlert]

    /// Days ahead a forecast covers, today included.
    public static let forecastDays = 8

    /// The middle of the dive, or its start when no time is planned.
    public static func middle(of plan: DivePlan) -> Date {
        plan.startTime.addingTimeInterval((plan.durationSeconds ?? 0) / 2)
    }

    /// Whether looking up a forecast for the plan could give an answer.
    public static func isInForecastRange(_ plan: DivePlan, now: Date = .now) -> Bool {
        let middle = middle(of: plan)
        return middle.addingTimeInterval(1_800) >= now && forecastStart(for: plan) <= now
    }

    /// Midnight at the place, a week before the dive.
    static func forecastStart(for plan: DivePlan) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = plan.timeZone
        let day = calendar.startOfDay(for: middle(of: plan))
        return calendar.date(byAdding: .day, value: 1 - forecastDays, to: day) ?? day
    }

    public static func make(for plan: DivePlan, forecast: SiteForecast?, alerts: [MarineAlert] = [], registry: DiveSiteRegistry = .bundled, now: Date = .now) -> PlanOutlook {
        let middle = middle(of: plan)
        let coordinate = plan.coordinate(registry: registry)
        let end = plan.startTime.addingTimeInterval(max(plan.durationSeconds ?? 0, 3_600))
        let active = alerts.filter { $0.isActive(from: plan.startTime, to: end) }

        let hour = forecast.flatMap { f in f.hour(nearest: middle).flatMap { DivabilityDay.scored($0, in: f, alerts: active) } }
        let state: Forecast
        if coordinate == nil {
            state = .noPlace
        } else if middle.addingTimeInterval(1_800) < now {
            state = .past
        } else if let hour {
            state = .ready(hour.conditions, hour.divability)
        } else if !isInForecastRange(plan, now: now) {
            state = .notYet(from: forecastStart(for: plan))
        } else {
            state = .unavailable
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = plan.timeZone
        let dayStart = calendar.startOfDay(for: plan.startTime)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)

        var temperature: WaterTemperature?
        if let celsius = hour?.conditions.seaSurfaceTemperatureCelsius {
            temperature = .forecast(celsius: celsius)
        } else if let details = registry.site(for: plan.location)?.details, details.waterTempMinC != nil || details.waterTempMaxC != nil {
            temperature = .usual(min: details.waterTempMinC, max: details.waterTempMaxC)
        }

        return PlanOutlook(
            forecast: state,
            day: forecast.flatMap { f in DivabilityDay.days(in: f, alerts: alerts, now: now).first { $0.date <= middle && middle < $0.date.addingTimeInterval(86_400) } },
            tide: forecast.flatMap { TideStage.at(middle, samples: $0.seaLevels) },
            slacks: forecast.map { Tides.slacks(in: $0, from: dayStart, to: dayEnd) } ?? [],
            sun: coordinate.map { SunTimes.day(containing: plan.startTime, at: $0) },
            period: coordinate.map { DaylightPeriod.at(plan.startTime, coordinate: $0) },
            moon: MoonPhase.at(plan.startTime),
            waterTemperature: temperature,
            alerts: active
        )
    }
}
