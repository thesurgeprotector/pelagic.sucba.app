import Foundation

/// Where the tide was at a moment: high, low, rising or falling, with the
/// turns before and after. Worked out from hourly sea levels (from the
/// conditions lookup), so it is only as good as that model: a guide to the
/// tide's direction, not a tide table, and roughest close to shore.
///
/// Rules (the spec other platforms follow):
/// - Highs and lows are the local peaks and troughs of the hourly series,
///   timed to the minute by fitting a parabola through the three hours
///   around each.
/// - Within `turnWindow` (1 hour) of a high or low, the stage is that
///   turn; otherwise rising after a low and falling after a high.
/// - A series that moves less than `minimumRange` (5 cm) has no tide.
public struct TideStage: Codable, Sendable, Equatable {
    public enum Stage: String, Codable, Sendable, CaseIterable {
        case high, low, rising, falling
    }

    public enum TurnKind: String, Codable, Sendable {
        case high, low
    }

    public struct Turn: Codable, Sendable, Equatable {
        public var kind: TurnKind
        public var time: Date
        public init(kind: TurnKind, time: Date) {
            self.kind = kind
            self.time = time
        }
    }

    public var stage: Stage
    /// The last high or low at or before the moment, if the series reaches back that far.
    public var previous: Turn?
    /// The next high or low after the moment, if the series reaches that far.
    public var next: Turn?

    public init(stage: Stage, previous: Turn? = nil, next: Turn? = nil) {
        self.stage = stage
        self.previous = previous
        self.next = next
    }

    public static let turnWindow: TimeInterval = 3_600
    public static let minimumRange = 0.05

    public struct Sample: Sendable, Equatable {
        public var time: Date
        public var meters: Double
        public init(time: Date, meters: Double) {
            self.time = time
            self.meters = meters
        }
    }

    /// The stage at `time`, or nil when the series is too short, too flat,
    /// or doesn't cover the moment.
    public static func at(_ time: Date, samples raw: [Sample]) -> TideStage? {
        let s = raw.sorted { $0.time < $1.time }
        guard s.count >= 3, let first = s.first, let last = s.last,
              first.time <= time, time <= last.time else { return nil }
        let levels = s.map(\.meters)
        guard let lo = levels.min(), let hi = levels.max(), hi - lo >= minimumRange else { return nil }

        let turns = turns(in: s)
        let previous = turns.last { $0.time <= time }
        let next = turns.first { $0.time > time }

        let stage: Stage
        if let previous, time.timeIntervalSince(previous.time) <= turnWindow {
            stage = previous.kind == .high ? .high : .low
        } else if let next, next.time.timeIntervalSince(time) <= turnWindow {
            stage = next.kind == .high ? .high : .low
        } else if let previous {
            stage = previous.kind == .low ? .rising : .falling
        } else if let next {
            stage = next.kind == .high ? .rising : .falling
        } else {
            // No turn in the series: follow the slope around the moment.
            let after = s.firstIndex { $0.time > time } ?? s.count - 1
            let before = max(0, after - 1)
            stage = s[after].meters >= s[before].meters ? .rising : .falling
        }
        return TideStage(stage: stage, previous: previous, next: next)
    }

    /// Highs and lows in a time-sorted series.
    static func turns(in s: [Sample]) -> [Turn] {
        guard s.count >= 3 else { return [] }
        var result: [Turn] = []
        for i in 1..<(s.count - 1) {
            let rise = s[i].meters - s[i - 1].meters
            let fall = s[i + 1].meters - s[i].meters
            let kind: TurnKind
            if rise > 0, fall <= 0 { kind = .high } else if rise < 0, fall >= 0 { kind = .low } else { continue }
            // A flat top over two samples gives one turn, not two.
            if let last = result.last, last.kind == kind, s[i].time.timeIntervalSince(last.time) <= 2 * 3_600 { continue }
            result.append(Turn(kind: kind, time: refined(s[i - 1], s[i], s[i + 1])))
        }
        return result
    }

    /// The vertex of the parabola through three evenly spaced samples.
    static func refined(_ a: Sample, _ b: Sample, _ c: Sample) -> Date {
        let step = c.time.timeIntervalSince(b.time)
        let denominator = a.meters - 2 * b.meters + c.meters
        guard denominator != 0, abs(b.time.timeIntervalSince(a.time) - step) < 1 else { return b.time }
        let offset = 0.5 * (a.meters - c.meters) / denominator
        let clamped = min(0.5, max(-0.5, offset))
        return Date(timeIntervalSince1970: (b.time.timeIntervalSince1970 + clamped * step).rounded())
    }
}
