import Foundation

/// How the diver is getting better (Serge, 2026-12-15): air consumption,
/// buoyancy (a steadier depth, less up and down), ascent speed and safety
/// stops, dive by dive. Weight is left out (Serge, 2026-12-18: it follows
/// the suit and gear, not skill). Pure and tested; all values metric.
///
/// A trend compares the start and the end of the smoothed line through the
/// dives that have the measure. It needs at least `minimumDives`.
public enum DiveTrends {
    public enum Metric: String, Sendable, CaseIterable, Identifiable {
        /// Surface air consumption, bar/min. Lower is better.
        case sac
        /// Breathing volume, liters/min (needs the tank size). Lower is better.
        case rmv
        /// Depth wobble, meters: how far the depth strays from its own
        /// two-minute average, deeper than 3 m. Lower is steadier buoyancy.
        case buoyancy
        /// Fastest ascent, m/min over 30 s. Lower is better.
        case ascentRate
        /// Share of dives with a safety stop, 0...1, counting only dives
        /// deep enough to call for one. Higher is better.
        case safetyStops

        public var id: String { rawValue }
        public var lowerIsBetter: Bool { self != .safetyStops }
    }

    public struct Trend: Sendable, Equatable, Identifiable {
        public var metric: Metric
        /// One value per dive that has the measure, oldest first.
        public var points: [StatPoint]
        /// Where the smoothed trend line starts and ends (`smoothed`), so the
        /// numbers match the chart.
        public var early: Double
        public var recent: Double
        /// Recent against early, as a fraction: -0.12 is 12 % lower.
        public var change: Double
        public var isImprovement: Bool
        public var id: Metric { metric }
    }

    public static let minimumDives = 4
    /// Dives shallower than this (30 ft) don't call for a safety stop.
    public static let safetyStopDepthMeters = 9.1
    /// Changes smaller than this (as a fraction) count as no change.
    public static let steadyBand = 0.03

    /// Every trend with enough dives, in `Metric` order.
    public static func trends(for dives: [DiveLog]) -> [Trend] {
        let sorted = dives.sorted { $0.startTime < $1.startTime }
        return Metric.allCases.compactMap { trend($0, dives: sorted) }
    }

    public static func trend(_ metric: Metric, dives: [DiveLog]) -> Trend? {
        var sorted = dives.sorted { $0.startTime < $1.startTime }
        if metric == .safetyStops { sorted = sorted.filter(needsSafetyStop) }
        let points: [StatPoint]
        if metric == .safetyStops {
            // 1 for a stop, 0 for none: the smoothed line is the share at the time.
            points = sorted.map { StatPoint(date: $0.startTime, value: hasSafetyStop($0) ? 1 : 0, diveID: $0.id) }
        } else {
            points = sorted.compactMap { dive in value(metric, for: dive).map { StatPoint(date: dive.startTime, value: $0, diveID: dive.id) } }
        }
        guard points.count >= minimumDives else { return nil }
        let line = trendLine(points)
        let early = line.first?.value ?? 0
        let recent = line.last?.value ?? 0
        let change: Double = early == 0 ? (recent == 0 ? 0 : 1) : (recent - early) / abs(early)
        let better = metric.lowerIsBetter ? change < -steadyBand : change > steadyBand
        return Trend(metric: metric, points: points, early: early, recent: recent, change: change, isImprovement: better)
    }

    /// A smooth trend line through the points (Serge, 2026-12-18: a trend,
    /// not a line through every dive): a Gaussian-weighted average over
    /// time, `bandwidth` as a share of the whole span, sampled at `count`
    /// even steps from the first dive to the last.
    public static func smoothed(_ points: [StatPoint], count: Int = 40, bandwidth: Double = 0.22) -> [StatPoint] {
        guard let first = points.first?.date, let last = points.last?.date, points.count > 1 else { return points }
        let start = first.timeIntervalSinceReferenceDate
        let span = last.timeIntervalSinceReferenceDate - start
        guard span > 0 else { return [StatPoint(date: first, value: average(points.map(\.value)), diveID: nil)] }
        let sigma = span * bandwidth
        return (0..<max(2, count)).map { step in
            let t = start + span * Double(step) / Double(max(2, count) - 1)
            var weighted = 0.0, total = 0.0
            for point in points {
                let d = (point.date.timeIntervalSinceReferenceDate - t) / sigma
                let w = exp(-0.5 * d * d)
                weighted += w * point.value
                total += w
            }
            return StatPoint(date: Date(timeIntervalSinceReferenceDate: t), value: total > 0 ? weighted / total : 0, diveID: nil)
        }
    }

    /// The chart's trend line (Serge, 2026-12-23: find the middle): each
    /// dive day's average, then lightly smoothed over time, between the
    /// broad 12-18 curve (bandwidth 0.22 of the span over single dives) and
    /// a line straight through the daily points.
    public static func trendLine(_ points: [StatPoint], calendar: Calendar = .current) -> [StatPoint] {
        smoothed(dailyAverages(points, calendar: calendar), count: 60, bandwidth: middleBandwidth)
    }

    /// The share of the whole span the trend line's smoothing reaches.
    public static let middleBandwidth = 0.09

    /// One point per dive day: the average of that day's dives, placed at
    /// their average time (Serge, 2026-12-23: the chart line, between a
    /// line through every dive and the very smooth trend).
    public static func dailyAverages(_ points: [StatPoint], calendar: Calendar = .current) -> [StatPoint] {
        let days = Dictionary(grouping: points) { calendar.startOfDay(for: $0.date) }
        return days.values.map { day in
            let time = average(day.map(\.date.timeIntervalSinceReferenceDate))
            return StatPoint(date: Date(timeIntervalSinceReferenceDate: time), value: average(day.map(\.value)),
                             diveID: day.count == 1 ? day[0].diveID : nil)
        }
        .sorted { $0.date < $1.date }
    }

    /// A rolling average for the chart's trend line.
    public static func rolling(_ points: [StatPoint], window: Int = 5) -> [StatPoint] {
        guard window > 1 else { return points }
        return points.indices.map { i in
            let slice = points[max(0, i - window + 1)...i]
            return StatPoint(date: points[i].date, value: average(slice.map(\.value)), diveID: points[i].diveID)
        }
    }

    // MARK: - Per-dive measures

    public static func value(_ metric: Metric, for dive: DiveLog) -> Double? {
        switch metric {
        case .sac: GasConsumption.forDive(dive)?.sacBarPerMinute
        case .rmv: GasConsumption.forDive(dive)?.rmvLitersPerMinute
        case .buoyancy: depthWobble(dive.samples)
        case .ascentRate: DiveProfile.measured(dive.samples).map { $0.maxAscentRate() }.flatMap { $0 > 0 ? $0 : nil }
        case .safetyStops: needsSafetyStop(dive) ? (hasSafetyStop(dive) ? 1 : 0) : nil
        }
    }

    /// Root-mean-square distance, meters, between the depth and its own
    /// centred two-minute average, for samples deeper than 3 m. Intended
    /// level changes are slow and mostly vanish in the average; yo-yoing up
    /// and down shows. Needs at least five minutes of samples at depth.
    public static func depthWobble(_ samples: [DiveSample], windowSeconds: TimeInterval = 120, floorMeters: Double = 3) -> Double? {
        let deep = samples.filter { $0.depthMeters > floorMeters }.sorted { $0.timeSeconds < $1.timeSeconds }
        guard deep.count >= 10, let first = deep.first, let last = deep.last, last.timeSeconds - first.timeSeconds >= 300 else { return nil }
        let half = windowSeconds / 2
        var sumSquares = 0.0
        var low = 0, high = 0
        var windowSum = 0.0
        for sample in deep {
            while high < deep.count, deep[high].timeSeconds <= sample.timeSeconds + half {
                windowSum += deep[high].depthMeters
                high += 1
            }
            while low < high, deep[low].timeSeconds < sample.timeSeconds - half {
                windowSum -= deep[low].depthMeters
                low += 1
            }
            let mean = windowSum / Double(high - low)
            sumSquares += pow(sample.depthMeters - mean, 2)
        }
        return (sumSquares / Double(deep.count)).squareRoot()
    }

    /// True when the dive went deep enough (30 ft / 9.1 m) to call for a
    /// safety stop. Max depth as logged, else from the samples.
    public static func needsSafetyStop(_ dive: DiveLog) -> Bool {
        let deepest = dive.details.maxDepthMeters ?? dive.samples.map(\.depthMeters).max() ?? 0
        return deepest >= safetyStopDepthMeters
    }

    /// Logged by hand, or seen in the profile: three minutes or more between
    /// 3 and 6 m in the last part of the dive.
    public static func hasSafetyStop(_ dive: DiveLog) -> Bool {
        if dive.details.safetyStop != nil || !dive.details.decoStops.isEmpty { return true }
        let samples = dive.samples.sorted { $0.timeSeconds < $1.timeSeconds }
        guard let deepest = samples.max(by: { $0.depthMeters < $1.depthMeters }), deepest.depthMeters > 8 else { return false }
        let after = samples.filter { $0.timeSeconds > deepest.timeSeconds }
        var time = 0.0
        for (a, b) in zip(after, after.dropFirst()) where (3...6).contains(a.depthMeters) && (3...6).contains(b.depthMeters) {
            time += b.timeSeconds - a.timeSeconds
        }
        return time >= 180
    }

    static func average(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }
}
