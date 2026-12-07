import Foundation

/// Bottom time worked out from a dive computer profile, for imported dives
/// that don't carry one.
///
/// Rule (Serge's, December 2026): bottom time starts at the deepest point
/// in the first 5 minutes of the dive, and ends at the last moment the
/// diver is within 10 ft (3.048 m) of that depth, or deeper.
public enum BottomTime {
    /// How far into the dive to look for the start, seconds.
    public static let startWindowSeconds: TimeInterval = 5 * 60
    /// How close to the starting depth still counts as the bottom, meters (10 ft).
    public static let toleranceMeters = 3.048

    /// Seconds, or nil with fewer than two samples or a start shallower
    /// than the tolerance (a surface swim, not a bottom).
    public static func fromSamples(_ samples: [DiveSample]) -> TimeInterval? {
        let sorted = samples.sorted { $0.timeSeconds < $1.timeSeconds }
        guard sorted.count >= 2, let first = sorted.first?.timeSeconds else { return nil }
        let early = sorted.filter { $0.timeSeconds - first <= startWindowSeconds }
        guard let start = early.max(by: { $0.depthMeters < $1.depthMeters }),
              start.depthMeters > toleranceMeters else { return nil }
        let floor = start.depthMeters - toleranceMeters
        guard let end = sorted.last(where: { $0.depthMeters >= floor }) else { return nil }
        return max(0, end.timeSeconds - start.timeSeconds)
    }
}
