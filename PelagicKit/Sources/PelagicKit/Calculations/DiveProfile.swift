import Foundation

/// A dive's profile, ready to chart: depth, temperature and tank pressure
/// over time, ascent rates, and markers.
///
/// Built from the dive computer samples when there are any. A hand-logged
/// dive with a max depth and a duration gets an *estimated* shape instead
/// (descent, bottom, ascent, safety stop), which the app must label as an
/// estimate. All values are metric (meters, °C, bar, seconds).
public struct DiveProfile: Sendable, Equatable {
    public struct Point: Sendable, Equatable {
        /// Seconds since the dive started.
        public var timeSeconds: TimeInterval
        public var depthMeters: Double
        public var temperatureCelsius: Double?
        /// Pressure by index into `DiveGas.tanks`.
        public var tankPressuresBar: [Int: Double]
        /// Vertical speed arriving at this point, meters per minute.
        /// Positive while ascending, negative while descending, 0 at the start.
        public var ascentRateMetersPerMinute: Double

        public init(timeSeconds: TimeInterval, depthMeters: Double, temperatureCelsius: Double? = nil, tankPressuresBar: [Int: Double] = [:], ascentRateMetersPerMinute: Double = 0) {
            self.timeSeconds = timeSeconds
            self.depthMeters = depthMeters
            self.temperatureCelsius = temperatureCelsius
            self.tankPressuresBar = tankPressuresBar
            self.ascentRateMetersPerMinute = ascentRateMetersPerMinute
        }
    }

    /// Something that happened at a moment of the dive.
    public struct Marker: Sendable, Equatable {
        public var timeSeconds: TimeInterval
        public var depthMeters: Double
        public var event: SampleEvent

        public init(timeSeconds: TimeInterval, depthMeters: Double, event: SampleEvent) {
            self.timeSeconds = timeSeconds
            self.depthMeters = depthMeters
            self.event = event
        }
    }

    /// A stretch of the dive spent ascending faster than a limit.
    public struct FastAscent: Sendable, Equatable {
        public var startSeconds: TimeInterval
        public var endSeconds: TimeInterval
        /// The fastest rate within the stretch, m/min.
        public var peakRateMetersPerMinute: Double
    }

    /// Sorted by time, starting at 0.
    public var points: [Point]
    public var markers: [Marker]
    /// True when the shape was drawn from the logged summary, not measured.
    public var isEstimated: Bool

    public init(points: [Point], markers: [Marker] = [], isEstimated: Bool = false) {
        self.points = points
        self.markers = markers
        self.isEstimated = isEstimated
    }

    // MARK: Building

    /// The profile for a dive: measured when it has at least two samples,
    /// estimated when it has a max depth and duration, else nil.
    public static func make(for dive: DiveLog) -> DiveProfile? {
        if dive.samples.count >= 2 { return measured(dive.samples) }
        return estimated(for: dive)
    }

    /// From dive computer samples. Times are shifted so the first sample is 0.
    public static func measured(_ samples: [DiveSample]) -> DiveProfile? {
        let sorted = samples.sorted { $0.timeSeconds < $1.timeSeconds }
        guard sorted.count >= 2, let start = sorted.first?.timeSeconds else { return nil }
        var points: [Point] = []
        var markers: [Marker] = []
        points.reserveCapacity(sorted.count)
        for sample in sorted {
            let time = sample.timeSeconds - start
            // Two samples at the same second: keep the later one.
            if let last = points.last, last.timeSeconds == time { points.removeLast() }
            points.append(Point(
                timeSeconds: time,
                depthMeters: max(0, sample.depthMeters),
                temperatureCelsius: sample.temperatureCelsius,
                tankPressuresBar: sample.tankPressuresBar
            ))
            for event in sample.events {
                markers.append(Marker(timeSeconds: time, depthMeters: max(0, sample.depthMeters), event: event))
            }
        }
        guard points.count >= 2 else { return nil }
        return DiveProfile(points: withAscentRates(points), markers: markers)
    }

    /// Average descent speed for estimates, m/min. Gentler than a fast
    /// descent so the shape reads as a relaxed dive.
    static let estimatedDescentMetersPerMinute = 12.0
    /// Average ascent speed for estimates, m/min. The curve peaks at about
    /// 1.25× this mid-ascent, which stays under the usual 9–10 m/min.
    static let estimatedAscentMetersPerMinute = 7.0
    /// Estimates of dives deeper than this, m, get a 3 min stop at 5 m when
    /// none was logged.
    static let assumedStopMinimumDepth = 8.0
    /// Points drawn along each curved leg.
    static let curveSteps = 8

    /// A plausible shape from the logged summary: a curved descent, a flat
    /// bottom at max depth until the bottom time (if logged), a curved ascent
    /// to the safety stop (logged, or assumed below 8 m), the stop, and a
    /// curved finish at the surface. Nil
    /// without a positive max depth and duration.
    public static func estimated(for dive: DiveLog) -> DiveProfile? {
        guard let maxDepth = dive.details.maxDepthMeters, maxDepth > 0,
              let duration = dive.details.durationSeconds, duration > 0 else { return nil }

        // No stop logged: assume the usual 3 minutes at 5 m on dives deep
        // enough to have one, since most divers make it without logging it.
        let logged = dive.details.safetyStop ?? (maxDepth > assumedStopMinimumDepth ? SafetyStop(depthMeters: 5, durationSeconds: 180) : nil)
        let stop = logged.flatMap { $0.depthMeters < maxDepth ? $0 : nil }
        let stopDepth = stop?.depthMeters ?? 0
        let descent = min(duration * 0.25, maxDepth / estimatedDescentMetersPerMinute * 60)
        var toStop = (maxDepth - stopDepth) / estimatedAscentMetersPerMinute * 60
        var finish = stopDepth / estimatedAscentMetersPerMinute * 60
        var stopTime = stop?.durationSeconds ?? 0

        // Time after the bottom: from the logged bottom time when it fits,
        // else just what the ascent and stop need.
        let room = duration - descent
        var tail = toStop + finish + stopTime
        if let bottom = dive.details.bottomTimeSeconds, bottom > descent, bottom < duration {
            let loggedTail = duration - bottom
            if loggedTail > tail {
                // More time than needed: the extra goes into a slower ascent.
                let extra = loggedTail - tail
                let ascent = toStop + finish
                if ascent > 0 {
                    toStop += extra * toStop / ascent
                    finish += extra * finish / ascent
                }
            }
            tail = max(min(loggedTail, room * 0.8), min(tail, room * 0.8))
        }
        // Squeeze the ascent and stop into a short dive rather than overrun it.
        let needed = toStop + finish + stopTime
        let available = min(tail, room * 0.8)
        if needed > available, needed > 0 {
            let scale = available / needed
            toStop *= scale
            finish *= scale
            stopTime *= scale
        }
        let bottomEnd = duration - (toStop + finish + stopTime)

        var points: [Point] = [Point(timeSeconds: 0, depthMeters: 0)]
        func curve(to time: TimeInterval, depth: Double) {
            guard let start = points.last, time > start.timeSeconds else { return }
            for step in 1...curveSteps {
                let f = Double(step) / Double(curveSteps)
                points.append(Point(
                    timeSeconds: start.timeSeconds + (time - start.timeSeconds) * f,
                    depthMeters: start.depthMeters + (depth - start.depthMeters) * ease(f)
                ))
            }
        }
        curve(to: descent, depth: maxDepth)
        points.append(Point(timeSeconds: bottomEnd, depthMeters: maxDepth))
        if stop != nil {
            curve(to: bottomEnd + toStop, depth: stopDepth)
            if stopTime > 0 { points.append(Point(timeSeconds: bottomEnd + toStop + stopTime, depthMeters: stopDepth)) }
        }
        curve(to: duration, depth: 0)

        let temperature = dive.environment.bottomTemperatureCelsius
        for i in points.indices { points[i].temperatureCelsius = temperature }
        // Snap the last point to exactly the logged duration.
        points[points.count - 1].timeSeconds = duration
        return DiveProfile(points: withAscentRates(points), isEstimated: true)
    }

    /// Half straight line, half smoothstep: rounded corners at both ends,
    /// with the steepest part only 1.25× the average speed.
    static func ease(_ f: Double) -> Double {
        let smooth = f * f * (3 - 2 * f)
        return 0.5 * f + 0.5 * smooth
    }

    /// Fills each point's ascent rate from the previous point.
    static func withAscentRates(_ points: [Point]) -> [Point] {
        var result = points
        for i in result.indices.dropFirst() {
            let dt = result[i].timeSeconds - result[i - 1].timeSeconds
            guard dt > 0 else { continue }
            result[i].ascentRateMetersPerMinute = (result[i - 1].depthMeters - result[i].depthMeters) / dt * 60
        }
        return result
    }

    // MARK: Reading

    public var durationSeconds: TimeInterval { points.last?.timeSeconds ?? 0 }

    public var maxDepthMeters: Double { points.map(\.depthMeters).max() ?? 0 }

    /// The deepest point (the first one, if the dive touched it twice).
    public var deepestPoint: Point? {
        points.max { $0.depthMeters < $1.depthMeters }
    }

    /// Coldest and warmest recorded temperature.
    public var temperatureRange: ClosedRange<Double>? {
        let temperatures = points.compactMap(\.temperatureCelsius)
        guard let low = temperatures.min(), let high = temperatures.max() else { return nil }
        return low...high
    }

    /// Indexes of every tank that has at least one pressure reading.
    public var tanksWithPressure: [Int] {
        Array(Set(points.flatMap(\.tankPressuresBar.keys))).sorted()
    }

    /// Fastest ascent, m/min, over windows of at least `windowSeconds` so
    /// that one noisy sample does not count as a rocket ascent.
    public func maxAscentRate(windowSeconds: TimeInterval = 30) -> Double {
        smoothedAscentRates(windowSeconds: windowSeconds).map(\.rate).max().map { max(0, $0) } ?? 0
    }

    /// Stretches where the ascent rate, averaged over `windowSeconds`, is
    /// above `limit` m/min. Adjacent stretches are merged.
    public func fastAscents(limitMetersPerMinute limit: Double, windowSeconds: TimeInterval = 30) -> [FastAscent] {
        var result: [FastAscent] = []
        for entry in smoothedAscentRates(windowSeconds: windowSeconds) where entry.rate > limit {
            if var last = result.last, entry.start <= last.endSeconds {
                last.endSeconds = max(last.endSeconds, entry.end)
                last.peakRateMetersPerMinute = max(last.peakRateMetersPerMinute, entry.rate)
                result[result.count - 1] = last
            } else {
                result.append(FastAscent(startSeconds: entry.start, endSeconds: entry.end, peakRateMetersPerMinute: entry.rate))
            }
        }
        return result
    }

    /// For each point, the average rate from the latest earlier point at
    /// least `windowSeconds` back (or the first point).
    private func smoothedAscentRates(windowSeconds: TimeInterval) -> [(start: TimeInterval, end: TimeInterval, rate: Double)] {
        guard points.count >= 2 else { return [] }
        var result: [(TimeInterval, TimeInterval, Double)] = []
        var j = 0
        for i in points.indices.dropFirst() {
            while j + 1 < i, points[i].timeSeconds - points[j + 1].timeSeconds >= windowSeconds { j += 1 }
            let dt = points[i].timeSeconds - points[j].timeSeconds
            guard dt > 0 else { continue }
            let rate = (points[j].depthMeters - points[i].depthMeters) / dt * 60
            result.append((points[j].timeSeconds, points[i].timeSeconds, rate))
        }
        return result
    }

    /// The profile at any moment, interpolated between samples. Used for the
    /// chart's scrub readout. Clamps to the first and last point.
    public func point(at time: TimeInterval) -> Point? {
        guard let first = points.first, let last = points.last else { return nil }
        if time <= first.timeSeconds { return first }
        if time >= last.timeSeconds { return last }
        // Binary search for the segment holding `time`.
        var low = 0, high = points.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if points[mid].timeSeconds <= time { low = mid } else { high = mid }
        }
        let a = points[low], b = points[high]
        let f = (time - a.timeSeconds) / (b.timeSeconds - a.timeSeconds)
        func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * f }
        var pressures: [Int: Double] = [:]
        for (tank, pa) in a.tankPressuresBar {
            pressures[tank] = b.tankPressuresBar[tank].map { mix(pa, $0) } ?? pa
        }
        let temperature: Double? = switch (a.temperatureCelsius, b.temperatureCelsius) {
        case let (x?, y?): mix(x, y)
        case let (x?, nil): x
        case let (nil, y?): y
        default: nil
        }
        return Point(
            timeSeconds: time,
            depthMeters: mix(a.depthMeters, b.depthMeters),
            temperatureCelsius: temperature,
            tankPressuresBar: pressures,
            ascentRateMetersPerMinute: b.ascentRateMetersPerMinute
        )
    }

    /// At most `maxPoints` points for drawing. Splits the dive into equal
    /// time buckets and keeps the shallowest and deepest point of each, so
    /// the max depth and the safety stop survive. First and last points are
    /// always kept.
    public func downsampled(maxPoints: Int) -> [Point] {
        guard maxPoints >= 4, points.count > maxPoints else { return points }
        let buckets = (maxPoints - 2) / 2
        let inner = points.dropFirst().dropLast()
        let span = durationSeconds
        guard span > 0 else { return points }
        var grouped = Array(repeating: [Point](), count: buckets)
        for point in inner {
            let index = min(buckets - 1, Int(point.timeSeconds / span * Double(buckets)))
            grouped[index].append(point)
        }
        var result: [Point] = [points[0]]
        for group in grouped where !group.isEmpty {
            guard let deep = group.max(by: { $0.depthMeters < $1.depthMeters }),
                  let shallow = group.min(by: { $0.depthMeters < $1.depthMeters }) else { continue }
            if deep == shallow {
                result.append(deep)
            } else {
                result.append(contentsOf: [deep, shallow].sorted { $0.timeSeconds < $1.timeSeconds })
            }
        }
        result.append(points[points.count - 1])
        return result
    }
}

/// Ascent speed guidance for the profile chart. This is a display setting,
/// not decompression advice: the chart highlights ascents faster than the
/// user's chosen limit.
public enum AscentRate {
    /// Default highlight limit, m/min. A common training-agency guideline
    /// is "no faster than about 9 to 10 m (30 ft) per minute"; the user can
    /// change it.
    public static let defaultLimitMetersPerMinute = 10.0
}
