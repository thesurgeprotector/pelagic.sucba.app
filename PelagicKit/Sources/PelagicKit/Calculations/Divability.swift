import Foundation

/// How good an hour looks for diving, 0 (stay home) to 100 (as good as it
/// gets), from the weather and sea forecast.
///
/// This is the app's own guide, not an official scale and not safety
/// advice: it knows nothing about the site's shelter, the entry, the boat
/// or the diver. The app says so wherever it shows a score.
///
/// Rules (the spec other platforms follow):
/// - Each factor takes points off, from the straight-line bands below.
/// - The worst factor counts in full and the others by a quarter, so one
///   bad thing sinks the score and nice weather can't average it away.
/// - An official warning in force caps the score at 15, an advisory at 50.
/// - No score without wind, and none without waves unless the water is fresh.
public struct Divability: Sendable, Equatable {
    public enum Factor: String, Sendable, CaseIterable {
        case waves
        /// Water moving back and forth at depth, from the swell.
        case surge
        case wind
        case current
        /// Rain, fog, snow or thunder in the hour itself.
        case weather
        /// Runoff from the last day's rain, a hint that the water is murky.
        case runoff
    }

    /// Points a factor took off, 0 to 100.
    public struct Part: Sendable, Equatable {
        public var factor: Factor
        public var penalty: Double
        public init(factor: Factor, penalty: Double) {
            self.factor = factor
            self.penalty = penalty
        }
    }

    public enum Band: String, Sendable, CaseIterable {
        case great, good, fair, poor, bad

        public init(score: Int) {
            switch score {
            case 80...: self = .great
            case 60..<80: self = .good
            case 40..<60: self = .fair
            case 20..<40: self = .poor
            default: self = .bad
            }
        }
    }

    public var score: Int
    /// What took points off, most first. Factors that cost nothing are left out.
    public var parts: [Part]
    /// The official alert that capped the score, if one did.
    public var cappedBy: MarineAlert?
    public var band: Band { Band(score: score) }

    public init(score: Int, parts: [Part] = [], cappedBy: MarineAlert? = nil) {
        self.score = score
        self.parts = parts
        self.cappedBy = cappedBy
    }

    /// Share of the smaller factors that still counts.
    public static let otherFactorsShare = 0.25
    public static let warningCap = 15
    public static let advisoryCap = 50

    // MARK: Scoring

    /// The score for an hour. `rainLastDay` is the last 24 hours' rain in
    /// millimeters; `alerts` are the ones in force during the hour.
    public static func score(_ hour: MeasuredConditions, includesSea: Bool, rainLastDay: Double? = nil, alerts: [MarineAlert] = []) -> Divability? {
        guard let wind = hour.windSpeedMetersPerSecond else { return nil }
        var parts = [Part(factor: .wind, penalty: windPenalty(speed: wind, gust: hour.windGustMetersPerSecond))]
        if includesSea {
            guard let waves = hour.waveHeightMeters else { return nil }
            parts.append(Part(factor: .waves, penalty: wavePenalty(height: waves)))
            let surge = surgeSpeed(height: hour.swellHeightMeters, period: hour.swellPeriodSeconds)
                ?? surgeSpeed(height: waves, period: hour.wavePeriodSeconds)
            if let surge { parts.append(Part(factor: .surge, penalty: surgePenalty(speed: surge))) }
            if let current = hour.currentSpeedMetersPerSecond { parts.append(Part(factor: .current, penalty: currentPenalty(speed: current))) }
        }
        if let code = hour.weatherCode { parts.append(Part(factor: .weather, penalty: weatherPenalty(code: code))) }
        if let rainLastDay { parts.append(Part(factor: .runoff, penalty: runoffPenalty(millimeters: rainLastDay))) }

        // Ties keep the order of `Factor.allCases`, so the list is stable.
        let order = Dictionary(uniqueKeysWithValues: Factor.allCases.enumerated().map { ($1, $0) })
        parts = parts.filter { $0.penalty > 0 }.sorted {
            $0.penalty != $1.penalty ? $0.penalty > $1.penalty : order[$0.factor]! < order[$1.factor]!
        }
        let worst = parts.first?.penalty ?? 0
        let others = parts.dropFirst().map(\.penalty).reduce(0, +)
        let raw = Int(min(100, max(0, 100 - worst - others * otherFactorsShare)).rounded())

        let caps = alerts.compactMap { alert in cap(for: alert).map { (alert, $0) } }
        if let lowest = caps.min(by: { $0.1 < $1.1 }), lowest.1 < raw {
            return Divability(score: lowest.1, parts: parts, cappedBy: lowest.0)
        }
        return Divability(score: raw, parts: parts)
    }

    static func cap(for alert: MarineAlert) -> Int? {
        switch alert.level {
        case .warning: warningCap
        case .advisory: advisoryCap
        case .watch: nil
        }
    }

    // MARK: Bands (the app's own)

    /// Wave height in meters.
    static func wavePenalty(height: Double) -> Double {
        interpolate(height, [(0.5, 0), (1, 20), (1.5, 40), (2, 60), (3, 95)])
    }

    /// Wind in m/s. Gusts count once they pass 1.4 times the steady wind.
    static func windPenalty(speed: Double, gust: Double?) -> Double {
        interpolate(max(speed, (gust ?? 0) / 1.4), [(5, 0), (8, 15), (10.8, 40), (13.9, 70), (17.2, 95)])
    }

    /// Current in m/s: half a knot costs nothing, 1 knot 20, 2 knots 60.
    static func currentPenalty(speed: Double) -> Double {
        interpolate(speed, [(0.25, 0), (0.5, 20), (1, 60), (1.5, 90)])
    }

    /// Back-and-forth water speed at 10 m, in m/s.
    static func surgePenalty(speed: Double) -> Double {
        interpolate(speed, [(0.1, 0), (0.2, 15), (0.4, 45), (0.6, 70), (0.8, 90)])
    }

    static func runoffPenalty(millimeters: Double) -> Double {
        interpolate(millimeters, [(5, 0), (20, 10), (50, 25)])
    }

    /// WMO weather codes: thunder is the only one that rules a dive out.
    static func weatherPenalty(code: Int) -> Double {
        switch code {
        case 95...99: 90
        case 45, 48: 30                 // fog
        case 65, 67, 75, 82, 86: 25     // heavy rain or snow
        case 63, 66, 73, 81, 85: 10
        case 51...61, 71, 77, 80: 5
        default: 0
        }
    }

    /// The depth `surgeSpeed` describes: a typical reef dive.
    public static let surgeDepthMeters = 10.0

    /// The peak back-and-forth speed of the water at 10 m under a swell,
    /// from deep-water wave theory: u = πH/T × e^(−kd), k = 4π²/(gT²). Long
    /// swells reach much deeper than short, steep waves of the same height.
    public static func surgeSpeed(height: Double?, period: Double?, depth: Double = surgeDepthMeters) -> Double? {
        guard let height, let period, period > 0, height >= 0 else { return nil }
        let k = 4 * Double.pi * .pi / (GasConsumption.gravity * period * period)
        return .pi * height / period * exp(-k * depth)
    }

    /// Straight lines between points; flat before the first and after the last.
    static func interpolate(_ x: Double, _ points: [(x: Double, y: Double)]) -> Double {
        guard let first = points.first, let last = points.last else { return 0 }
        if x <= first.x { return first.y }
        if x >= last.x { return last.y }
        for (a, b) in zip(points, points.dropFirst()) where x <= b.x {
            return a.y + (x - a.x) / (b.x - a.x) * (b.y - a.y)
        }
        return last.y
    }
}

/// One day of a forecast, scored.
///
/// Rules:
/// - Days are calendar days in the place's own time zone, from today on.
/// - Only daylight hours count (sunrise to sunset), and today only the
///   hours that aren't over yet.
/// - The day's score is its best window: the three hours in a row with the
///   highest average (the earliest on a tie). With fewer hours left, all of them.
public struct DivabilityDay: Sendable, Equatable, Identifiable {
    public struct Hour: Sendable, Equatable {
        public var conditions: MeasuredConditions
        public var divability: Divability
        public init(conditions: MeasuredConditions, divability: Divability) {
            self.conditions = conditions
            self.divability = divability
        }
    }

    public struct Window: Sendable, Equatable {
        public var start: Date
        /// The end of the window's last hour.
        public var end: Date
        /// The window's average score, with the reasons from its worst hour.
        public var divability: Divability
        /// The forecast in the middle of the window.
        public var conditions: MeasuredConditions
    }

    /// Midnight at the place.
    public var date: Date
    /// The daylight hours that could be scored.
    public var hours: [Hour]
    /// Nil when no daylight hour is left or the forecast has gaps.
    public var best: Window?
    /// The day's highs and lows, a rough guide (see `TideStage`).
    public var tides: [TideStage.Turn]
    public var id: Date { date }

    public static let windowHours = 3

    public static func days(in forecast: SiteForecast, alerts: [MarineAlert] = [], now: Date = .now) -> [DivabilityDay] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = forecast.timeZone
        let today = calendar.startOfDay(for: now)
        let turns = Tides.turns(in: forecast)
        let byDay = Dictionary(grouping: forecast.hours) { calendar.startOfDay(for: $0.time) }
        return byDay.keys.filter { $0 >= today }.sorted().map { day in
            let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
            let noon = day.addingTimeInterval(next.timeIntervalSince(day) / 2)
            let sun = SunTimes.day(containing: noon, at: forecast.coordinate)
            let hours: [Hour] = (byDay[day] ?? []).compactMap { hour in
                guard hour.time.addingTimeInterval(3_600) > now, isDaylight(hour.time, sun) else { return nil }
                return scored(hour, in: forecast, alerts: alerts)
            }
            return DivabilityDay(date: day, hours: hours, best: bestWindow(hours), tides: turns.filter { $0.time >= day && $0.time < next })
        }
    }

    static func scored(_ hour: MeasuredConditions, in forecast: SiteForecast, alerts: [MarineAlert]) -> Hour? {
        let active = alerts.filter { $0.isActive(from: hour.time, to: hour.time.addingTimeInterval(3_600)) }
        return Divability.score(hour, includesSea: forecast.includesSea, rainLastDay: forecast.rainMillimeters(in24HoursBefore: hour.time), alerts: active)
            .map { Hour(conditions: hour, divability: $0) }
    }

    static func isDaylight(_ time: Date, _ sun: SunTimes.Day) -> Bool {
        guard let sunrise = sun.sunrise, let sunset = sun.sunset else { return sun.alwaysUp }
        return time >= sunrise && time <= sunset
    }

    static func bestWindow(_ hours: [Hour]) -> Window? {
        guard !hours.isEmpty else { return nil }
        let size = min(windowHours, hours.count)
        var best: (average: Double, slice: ArraySlice<Hour>)?
        for start in 0...(hours.count - size) {
            let slice = hours[start..<(start + size)]
            // A gap in the forecast is not a window.
            guard slice.last!.conditions.time.timeIntervalSince(slice.first!.conditions.time) == Double(size - 1) * 3_600 else { continue }
            let average = Double(slice.map(\.divability.score).reduce(0, +)) / Double(size)
            if best == nil || average > best!.average { best = (average, slice) }
        }
        guard let best, let first = best.slice.first, let last = best.slice.last,
              let worst = best.slice.min(by: { $0.divability.score < $1.divability.score }) else { return nil }
        let middle = best.slice[best.slice.startIndex + size / 2]
        return Window(
            start: first.conditions.time,
            end: last.conditions.time.addingTimeInterval(3_600),
            divability: Divability(score: Int(best.average.rounded()), parts: worst.divability.parts, cappedBy: worst.divability.cappedBy),
            conditions: middle.conditions
        )
    }
}

/// Highs, lows and the slack around them, from the forecast's sea levels.
public enum Tides {
    /// Half the length of the slack shown around a high or low.
    public static let slackHalfWidth: TimeInterval = 1_800

    public struct Slack: Sendable, Equatable {
        public var turn: TideStage.Turn
        public var start: Date { turn.time.addingTimeInterval(-Tides.slackHalfWidth) }
        public var end: Date { turn.time.addingTimeInterval(Tides.slackHalfWidth) }
    }

    /// Empty where there is no tide to speak of (`TideStage.minimumRange`).
    public static func turns(in forecast: SiteForecast) -> [TideStage.Turn] {
        let samples = forecast.seaLevels
        let levels = samples.map(\.meters)
        guard let lo = levels.min(), let hi = levels.max(), hi - lo >= TideStage.minimumRange else { return [] }
        return TideStage.turns(in: samples)
    }

    /// Slack windows between two moments: half an hour either side of each
    /// turn. The current can turn well before or after the tide does,
    /// depending on the site, so this is a starting point to check locally.
    public static func slacks(in forecast: SiteForecast, from start: Date, to end: Date) -> [Slack] {
        turns(in: forecast).filter { $0.time >= start && $0.time < end }.map(Slack.init(turn:))
    }
}
