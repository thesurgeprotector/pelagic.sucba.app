import Foundation

/// Planned dives for the Next Dive widget.
///
/// Rules (the spec other platforms follow):
/// - Every dive of a coming plan that isn't logged yet counts on its own, so
///   the second dive of a day is next once the first is over.
/// - A dive is next until it should be over. The last dive of a plan stays
///   two hours longer, since boats run late. Without a dive time, an hour
///   stands in for it.
/// - A dive planned past its gas's depth says so and shows no time. One that
///   breaks another limit asks the diver to check it, also without a time.
public extension WidgetSnapshot {
    struct NextDive: Codable, Sendable, Equatable, Identifiable {
        public enum Warning: String, Codable, Sendable {
            /// Deeper than the gas allows at a ppO2 of 1.4.
            case pastSafeDepth
            /// Past the no-stop limit, or too little gas.
            case checkPlan
        }

        /// The planned dive.
        public var id: UUID
        public var planID: UUID
        /// The site or place; nil when neither is set.
        public var title: String?
        public var start: Date
        public var timeZoneIdentifier: String?
        /// 1 for the first dive of the plan.
        public var number: Int
        public var divesInPlan: Int
        public var maxDepthMeters: Double?
        public var durationSeconds: TimeInterval?
        /// The time is the longest the plan allows, not one the diver typed.
        public var isLongestTime: Bool
        public var mix: GasMix
        public var warning: Warning?
        /// When another dive takes its place.
        public var shownUntil: Date

        public init(id: UUID = UUID(), planID: UUID, title: String? = nil, start: Date, timeZoneIdentifier: String? = nil, number: Int = 1, divesInPlan: Int = 1, maxDepthMeters: Double? = nil, durationSeconds: TimeInterval? = nil, isLongestTime: Bool = false, mix: GasMix = .air, warning: Warning? = nil, shownUntil: Date) {
            self.id = id
            self.planID = planID
            self.title = title
            self.start = start
            self.timeZoneIdentifier = timeZoneIdentifier
            self.number = number
            self.divesInPlan = divesInPlan
            self.maxDepthMeters = maxDepthMeters
            self.durationSeconds = durationSeconds
            self.isLongestTime = isLongestTime
            self.mix = mix
            self.warning = warning
            self.shownUntil = shownUntil
        }

        public var timeZone: TimeZone { timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current }

        /// Whole calendar days until the dive: 0 on the day itself. Its own
        /// local day, laid over the diver's calendar.
        public func daysUntil(from date: Date, calendar: Calendar = .current) -> Int {
            var there = calendar
            there.timeZone = timeZone
            let parts = there.dateComponents([.era, .year, .month, .day], from: start)
            guard let day = calendar.date(from: parts) else { return 0 }
            return max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: day)).day ?? 0)
        }
    }

    internal static let maxPlans = 5
    internal static let lateBoat: TimeInterval = 2 * 3_600
    internal static let unknownDiveTime: TimeInterval = 3_600

    /// The dives still to do in the next few plans, soonest first.
    static func nextDives(plans: [DivePlan], history: [DiveLog], now: Date) -> [NextDive] {
        let usualRMV = GasPlan.usualRMV(in: history)
        return DivePlan.upcoming(plans, now: now).prefix(maxPlans).flatMap { plan in
            let stages = DiveSchedule.make(for: plan, history: history, otherPlans: plans, usualRMV: usualRMV).stages
            return stages.filter { !$0.isLogged }.map { stage in
                let warning = warning(for: stage)
                let over = stage.start.addingTimeInterval(stage.durationSeconds ?? unknownDiveTime)
                var place = plan
                if let own = stage.dive.location { place.location = own }
                return NextDive(
                    id: stage.id, planID: plan.id, title: place.title, start: stage.start, timeZoneIdentifier: plan.timeZoneIdentifier,
                    number: stage.number, divesInPlan: stages.count, maxDepthMeters: stage.dive.maxDepthMeters,
                    durationSeconds: warning == nil ? stage.durationSeconds : nil, isLongestTime: stage.isAutomatic,
                    mix: stage.dive.tank.mix, warning: warning,
                    shownUntil: stage.number == stages.count ? over.addingTimeInterval(lateBoat) : over
                )
            }
        }
        .sorted { $0.start < $1.start }
    }

    private static func warning(for stage: DiveSchedule.Stage) -> NextDive.Warning? {
        if stage.exceededGasLimitMeters != nil { return .pastSafeDepth }
        let broken = stage.problems.contains { [.pastNoStopLimit, .notEnoughGas, .noTimeLeft].contains($0) }
        return broken ? .checkPlan : nil
    }

    /// The dive to show at `date`.
    func nextDive(at date: Date) -> NextDive? {
        nextDives?.first { $0.shownUntil > date }
    }

    /// When widgets should redraw: now, each midnight for a week, and
    /// whenever the next dive changes in that time.
    func refreshDates(from now: Date, days: Int = 7, calendar: Calendar = .current) -> [Date] {
        let midnights = Self.refreshDates(from: now, days: days, calendar: calendar)
        guard let last = midnights.last else { return midnights }
        let changes = (nextDives ?? []).map(\.shownUntil).filter { $0 > now && $0 < last }
        return Set(midnights + changes).sorted()
    }
}
