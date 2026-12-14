import Foundation

public enum SurfaceInterval {
    /// Time on the surface between the previous dive's exit and this
    /// dive's entry, rounded to whole seconds. Nil when there is no earlier dive, its duration is
    /// unknown, or the dives overlap. A typed override always wins.
    /// With `automatic` off (Settings > Automatic Details), only a typed
    /// surface interval is given.
    public static func seconds(for dive: DiveLog, in all: [DiveLog], automatic: Bool = true) -> TimeInterval? {
        if let override = dive.details.surfaceIntervalOverrideSeconds { return override }
        guard automatic else { return nil }
        let previous = all
            .filter { $0.id != dive.id && $0.startTime < dive.startTime }
            .max { $0.startTime < $1.startTime }
        guard let end = previous?.endTime else { return nil }
        let gap = dive.startTime.timeIntervalSince(end).rounded()
        return gap >= 0 ? gap : nil
    }
}
