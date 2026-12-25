import Foundation

/// A plan's dives worked out one after the other: how long each can be, what
/// limits it, its gas, and what the dives and breaks before it leave over.
///
/// Rules (the spec other platforms follow):
/// - Dive time the diver leaves empty is worked out: the shorter of 90% of
///   the no-stop limit for the dive's shape (`DiveShape`) and the time the
///   gas lasts before the reserve, in whole minutes.
/// - Nitrogen carries over from every dive in the 48 hours before: dives in
///   the log, other plans, and earlier dives of this plan. Those with a
///   depth or time missing, or helium, can't be counted and are reported.
/// - The no-stop limit says nothing about gas or oxygen, so each is checked
///   on its own: ppO2 up to 1.4, and gas down to the reserve.
public struct DiveSchedule: Sendable, Equatable {
    public enum Limit: Sendable, Equatable { case noStop, gas }

    public enum Problem: Sendable, Equatable {
        /// Deeper than the gas allows at a ppO2 of 1.4.
        case tooDeepForGas(limitMeters: Double)
        /// Deeper than recreational diving goes (40 m).
        case pastRecreationalDepth
        /// The gas has helium, which these limits don't cover.
        case helium
        /// The typed time is longer than the no-stop limit.
        case pastNoStopLimit
        /// The gas runs into the reserve before the end.
        case notEnoughGas
        /// Nothing left at this depth after the earlier dives.
        case noTimeLeft
        /// A dive before this one in the plan has no known time, so what it
        /// leaves over is unknown too.
        case earlierDiveUnknown
    }

    public struct Stage: Sendable, Equatable, Identifiable {
        public var dive: PlannedDive
        /// 1 for the first dive.
        public var number: Int
        public var start: Date
        /// The time at the surface before it. Nil for the first dive, unless
        /// another dive came less than 48 hours before.
        public var surfaceIntervalSeconds: TimeInterval?
        /// Typed or worked out. Nil when it can't be.
        public var durationSeconds: TimeInterval?
        public var isAutomatic: Bool
        /// What an automatic time is held back by.
        public var limitedBy: Limit?
        /// Whole minutes. Nil: no depth, or no practical limit (`hasNoLimit`).
        public var noStopMinutes: Int?
        public var noStopMinutesAtMaxDepth: Int?
        public var hasNoLimit: Bool
        public var gas: GasPlan?
        public var ppO2: Double?
        public var maxOperatingDepthMeters: Double?
        /// The gas's limit when the dive is planned deeper than that. Shown
        /// first and everywhere the dive is: too much oxygen can cause a
        /// seizure under water, whatever the no-stop limit says.
        public var exceededGasLimitMeters: Double? {
            for case .tooDeepForGas(let limit) in problems { return limit }
            return nil
        }
        /// Nitrox only.
        public var equivalentAirDepthMeters: Double?
        public var problems: [Problem]
        /// When the typed time is past the limit: the shortest break before
        /// this dive that would allow it, to 5 minutes. Nil when none does.
        public var neededSurfaceIntervalSeconds: TimeInterval?
        /// Nitrogen left when this dive starts. Nil when unknown.
        public var tissues: TissueState?
        public var isLogged: Bool

        public var id: UUID { dive.id }
        /// Whether what this dive leaves over can be worked out.
        var canCarryOver: Bool { (dive.maxDepthMeters ?? 0) > 0 && durationSeconds != nil && dive.tank.mix.isRecreational }
        public var end: Date { start.addingTimeInterval(durationSeconds ?? 0) }
    }

    public var stages: [Stage]
    /// Dives in the 48 hours before that couldn't be counted.
    public var uncountedDives: Int

    public static let noStopShare = 0.9
    public static let carryOver: TimeInterval = 48 * 3_600

    /// Whether every dive is planned within its limits.
    public var hasProblems: Bool { stages.contains { !$0.problems.isEmpty } }

    // MARK: Making one

    public static func make(for plan: DivePlan, history: [DiveLog] = [], otherPlans: [DivePlan] = [], usualRMV: Double? = nil) -> DiveSchedule {
        let logs = Dictionary(history.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let own = Set(plan.dives.compactMap(\.loggedDiveID))
        let from = plan.startTime.addingTimeInterval(-carryOver)

        enum Before { case log(DiveLog), plan(DivePlan) }
        // Logged dives, and other plans whose dives aren't in the log yet.
        var before: [(start: Date, what: Before)] = history
            .filter { !own.contains($0.id) && $0.startTime < plan.startTime && $0.startTime > from }
            .map { ($0.startTime, .log($0)) }
        before += otherPlans
            .filter { $0.id != plan.id && !$0.isLogged && $0.startTime < plan.startTime && $0.startTime > from }
            .map { ($0.startTime, .plan($0)) }
        before.sort { $0.start < $1.start }

        var diver = Diver()
        var uncounted = 0
        for item in before {
            switch item.what {
            case .log(let dive):
                if !diver.add(dive) { uncounted += 1 }
            case .plan(let other):
                for stage in stages(of: other, for: &diver, logs: logs, usualRMV: usualRMV, countsLogged: false) where !stage.isLogged && !stage.canCarryOver {
                    uncounted += 1
                }
                diver.isUnknown = false // reported instead
            }
        }
        return DiveSchedule(stages: stages(of: plan, for: &diver, logs: logs, usualRMV: usualRMV, countsLogged: true), uncountedDives: uncounted)
    }

    /// Nitrogen as the day goes on.
    private struct Diver {
        var tissues = TissueState.rested
        /// When the last dive ended.
        var surfaced: Date?
        /// A dive before had no known time.
        var isUnknown = false

        func tissues(at start: Date) -> TissueState {
            guard let surfaced else { return tissues }
            return tissues.afterSurface(minutes: max(0, start.timeIntervalSince(surfaced)) / 60)
        }

        mutating func dive(_ shape: DiveShape, start: Date, seconds: TimeInterval, mix: GasMix, water: WaterType) {
            tissues = tissues(at: start).after(shape, minutes: seconds / 60, mix: mix, water: water)
            surfaced = max(surfaced ?? .distantPast, start.addingTimeInterval(seconds))
        }

        /// False when the logged dive lacks a depth or time, or used helium.
        mutating func add(_ log: DiveLog) -> Bool {
            guard let depth = log.details.maxDepthMeters, depth > 0, let seconds = log.details.durationSeconds ?? log.details.bottomTimeSeconds, seconds > 0,
                  log.gas.tanks.allSatisfy(\.mix.isRecreational) else { return false }
            // Several gases: the one with the most nitrogen, for the whole dive.
            let mix = log.gas.tanks.map(\.mix).max { $0.nitrogen < $1.nitrogen } ?? .air
            dive(DiveShape(maxDepthMeters: depth, averageDepthMeters: log.details.averageDepthMeters), start: log.startTime, seconds: seconds, mix: mix, water: log.environment.water ?? .salt)
            return true
        }
    }

    private static func stages(of plan: DivePlan, for diver: inout Diver, logs: [UUID: DiveLog], usualRMV: Double?, countsLogged: Bool) -> [Stage] {
        var result: [Stage] = []
        var nextStart = plan.startTime
        for (index, dive) in plan.dives.enumerated() {
            if index > 0 { nextStart = (result.last?.end ?? nextStart).addingTimeInterval(max(0, dive.surfaceIntervalSeconds)) }
            let stage: Stage
            if let log = dive.loggedDiveID.flatMap({ logs[$0] }) {
                stage = logged(log, as: dive, number: index + 1, diver: diver)
                // Another plan's logged dives are counted with the log.
                if countsLogged { diver.isUnknown = !diver.add(log) || diver.isUnknown }
            } else {
                stage = planned(dive, number: index + 1, start: nextStart, plan: plan, diver: diver, usualRMV: usualRMV)
                if stage.canCarryOver, let depth = dive.maxDepthMeters, let seconds = stage.durationSeconds {
                    diver.dive(DiveShape(maxDepthMeters: depth, averageDepthMeters: dive.averageDepthMeters), start: stage.start, seconds: seconds, mix: dive.tank.mix, water: plan.water)
                } else {
                    diver.isUnknown = true
                }
            }
            result.append(stage)
        }
        return result
    }

    /// What really happened, once a dive of the plan is in the log.
    private static func logged(_ log: DiveLog, as dive: PlannedDive, number: Int, diver: Diver) -> Stage {
        var shown = dive
        shown.maxDepthMeters = log.details.maxDepthMeters
        shown.averageDepthMeters = log.details.averageDepthMeters
        return Stage(dive: shown, number: number, start: log.startTime, surfaceIntervalSeconds: diver.surfaced.map { max(0, log.startTime.timeIntervalSince($0)) },
                     durationSeconds: log.details.durationSeconds ?? log.details.bottomTimeSeconds, isAutomatic: false, hasNoLimit: false, problems: [], isLogged: true)
    }

    private static func planned(_ dive: PlannedDive, number: Int, start: Date, plan: DivePlan, diver: Diver, usualRMV: Double?) -> Stage {
        let mix = dive.tank.mix
        let tissues = diver.isUnknown ? nil : diver.tissues(at: start)
        var stage = Stage(dive: dive, number: number, start: start, surfaceIntervalSeconds: diver.surfaced.map { max(0, start.timeIntervalSince($0)) },
                          durationSeconds: dive.durationSeconds.flatMap { $0 > 0 ? $0 : nil }, isAutomatic: false, hasNoLimit: false, problems: [], tissues: tissues, isLogged: false)
        if number > 1 { stage.surfaceIntervalSeconds = max(0, dive.surfaceIntervalSeconds) }
        stage.isAutomatic = stage.durationSeconds == nil
        if diver.isUnknown { stage.problems.append(.earlierDiveUnknown) }
        guard let depth = dive.maxDepthMeters, depth > 0 else { return stage }

        // Oxygen.
        stage.ppO2 = NitroxMath.ppO2(atDepthMeters: depth, mix: mix)
        stage.maxOperatingDepthMeters = GasPlan.maxOperatingDepthMeters(for: mix)
        if mix.kind == .nitrox { stage.equivalentAirDepthMeters = NitroxMath.equivalentAirDepthMeters(atDepthMeters: depth, mix: mix) }
        let isTooDeep = GasPlan.isTooDeep(depth, for: mix)
        if isTooDeep, let limit = stage.maxOperatingDepthMeters { stage.problems.append(.tooDeepForGas(limitMeters: limit)) }
        // To 0.5 m, so 130 ft (39.6 m) and 40 m both pass.
        if depth > Double(NoStopChart.deepestMeters) + 0.5 { stage.problems.append(.pastRecreationalDepth) }

        // Nitrogen.
        let shape = DiveShape(maxDepthMeters: depth, averageDepthMeters: dive.averageDepthMeters)
        if !mix.isRecreational {
            stage.problems.append(.helium)
        } else if let tissues {
            stage.noStopMinutesAtMaxDepth = tissues.noStopMinutes(atDepthMeters: depth, mix: mix, water: plan.water, caution: plan.caution)
            stage.noStopMinutes = tissues.noStopMinutes(shape, mix: mix, water: plan.water, caution: plan.caution)
            stage.hasNoLimit = stage.noStopMinutes == nil
        }

        // Gas.
        let rmv = plan.rmvLitersPerMinute ?? usualRMV
        let gasMinutes = dive.gasPlan(durationSeconds: 60, rmvLitersPerMinute: rmv, water: plan.water).map { Int($0.longestDurationSeconds / 60 + 1e-9) }

        if stage.isAutomatic {
            let knowsNoStop = stage.noStopMinutes != nil || stage.hasNoLimit
            if knowsNoStop, !isTooDeep {
                let noStop = stage.noStopMinutes.map { Int(Double($0) * noStopShare + 1e-9) }
                if let best = [noStop, gasMinutes].compactMap({ $0 }).min() {
                    if best > 0 {
                        stage.durationSeconds = Double(best) * 60
                        stage.limitedBy = noStop == best ? .noStop : .gas
                    } else {
                        stage.problems.append(noStop == 0 ? .noTimeLeft : .notEnoughGas)
                    }
                }
            }
        } else if let seconds = stage.durationSeconds, let limit = stage.noStopMinutes, seconds > Double(limit) * 60 {
            stage.problems.append(.pastNoStopLimit)
            stage.neededSurfaceIntervalSeconds = neededInterval(before: start, shape: shape, minutes: seconds / 60, mix: mix, plan: plan, diver: diver)
        }
        if let seconds = stage.durationSeconds {
            stage.gas = dive.gasPlan(durationSeconds: seconds, rmvLitersPerMinute: rmv, water: plan.water)
            // An automatic time is already held to the reserve.
            if !stage.isAutomatic, stage.gas?.isEnough == false { stage.problems.append(.notEnoughGas) }
        }
        return stage
    }

    private static func neededInterval(before start: Date, shape: DiveShape, minutes: Double, mix: GasMix, plan: DivePlan, diver: Diver) -> TimeInterval? {
        guard diver.surfaced != nil else { return nil }
        return stride(from: 5, through: 24 * 60, by: 5).first {
            diver.tissues.afterSurface(minutes: Double($0)).isNoStop(shape, minutes: minutes, mix: mix, water: plan.water, caution: plan.caution)
        }.map { Double($0) * 60 }
    }
}
