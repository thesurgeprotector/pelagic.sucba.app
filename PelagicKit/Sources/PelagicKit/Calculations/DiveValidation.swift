import Foundation

/// Gentle checks on a dive before saving. Warnings never block a save:
/// the diver may know better (and imports can be odd).
public enum DiveValidation {
    public enum Warning: String, Sendable, CaseIterable, Equatable {
        case averageDeeperThanMax
        case bottomTimeLongerThanDuration
        case endPressureAboveStart
        case startInFuture
        case unusuallyDeep          // > 100 m
        case unusuallyLong          // > 6 h
        case safetyStopDeeperThanMax
    }

    public static func warnings(for dive: DiveLog, now: Date = .now) -> [Warning] {
        var result: [Warning] = []
        let d = dive.details
        if let avg = d.averageDepthMeters, let max = d.maxDepthMeters, avg > max { result.append(.averageDeeperThanMax) }
        if let bottom = d.bottomTimeSeconds, let total = d.durationSeconds, bottom > total { result.append(.bottomTimeLongerThanDuration) }
        if dive.gas.tanks.contains(where: { ($0.endPressureBar ?? -1) > ($0.startPressureBar ?? .infinity) }) { result.append(.endPressureAboveStart) }
        if dive.startTime > now.addingTimeInterval(3600) { result.append(.startInFuture) }
        if let max = d.maxDepthMeters, max > 100 { result.append(.unusuallyDeep) }
        if let total = d.durationSeconds, total > 6 * 3600 { result.append(.unusuallyLong) }
        if let stop = d.safetyStop, let max = d.maxDepthMeters, stop.depthMeters > max { result.append(.safetyStopDeeperThanMax) }
        return result
    }
}
