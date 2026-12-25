import Foundation

/// Everything the widgets show, written by the app each time it changes.
/// Widgets run without the app and never open the dive store. Metric, like
/// everything stored, with the diver's display settings alongside.
///
/// What depends on today (days since a dive, what is due) is worked out
/// when a widget draws, so a snapshot stays right for days.
public struct WidgetSnapshot: Codable, Sendable, Equatable {
    public struct LastDive: Codable, Sendable, Equatable {
        public var id: UUID
        /// Custom title or site name; nil when the dive has neither.
        public var title: String?
        public var place: String?
        /// Log number, nil with automatic numbers off.
        public var number: Int?
        public var startTime: Date
        public var timeZoneIdentifier: String?
        public var maxDepthMeters: Double?
        public var durationSeconds: TimeInterval?

        public init(id: UUID, title: String? = nil, place: String? = nil, number: Int? = nil, startTime: Date, timeZoneIdentifier: String? = nil, maxDepthMeters: Double? = nil, durationSeconds: TimeInterval? = nil) {
            self.id = id
            self.title = title
            self.place = place
            self.number = number
            self.startTime = startTime
            self.timeZoneIdentifier = timeZoneIdentifier
            self.maxDepthMeters = maxDepthMeters
            self.durationSeconds = durationSeconds
        }

        public var timeZone: TimeZone { timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current }
    }

    public struct GearTask: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var itemName: String
        /// Nil for a warranty that ends.
        public var title: String?
        public var dueDate: Date?
        public var divesLeft: Int?

        public init(id: String, itemName: String, title: String? = nil, dueDate: Date? = nil, divesLeft: Int? = nil) {
            self.id = id
            self.itemName = itemName
            self.title = title
            self.dueDate = dueDate
            self.divesLeft = divesLeft
        }

        public func state(now: Date, calendar: Calendar = .current) -> GearMaintenance.State {
            if let divesLeft, divesLeft <= 0 { return .due }
            if let dueDate, now >= dueDate { return .due }
            if let divesLeft, divesLeft <= GearMaintenance.soonDives { return .dueSoon }
            let lead = title == nil ? GearMaintenance.warrantySoonDays : GearMaintenance.soonDays
            if let dueDate, let soon = calendar.date(byAdding: .day, value: -lead, to: dueDate), now >= soon { return .dueSoon }
            return .ok
        }
    }

    public var diveCount: Int
    public var totalTimeSeconds: TimeInterval
    /// Dives per calendar year, by each dive's own local date.
    public var divesByYear: [Int: Int]
    public var lastDive: LastDive?
    /// The next gear tasks, soonest first. Nil when gear reminders are not
    /// part of the diver's plan.
    public var gear: [GearTask]?
    /// Planned dives still to do, soonest first. Nil in a file from before
    /// there were plans.
    public var nextDives: [NextDive]?
    public var units: UnitPreferences
    public var dateTime: DateTimePreferences

    public init(diveCount: Int = 0, totalTimeSeconds: TimeInterval = 0, divesByYear: [Int: Int] = [:], lastDive: LastDive? = nil, gear: [GearTask]? = nil, nextDives: [NextDive]? = nil, units: UnitPreferences = .metric, dateTime: DateTimePreferences = .init()) {
        self.diveCount = diveCount
        self.totalTimeSeconds = totalTimeSeconds
        self.divesByYear = divesByYear
        self.lastDive = lastDive
        self.gear = gear
        self.nextDives = nextDives
        self.units = units
        self.dateTime = dateTime
    }

    // MARK: Building

    static let maxGearTasks = 8

    /// `gearItems` is nil when gear reminders are not in the diver's plan.
    public init(dives: [DiveLog], numbers: [UUID: Int] = [:], gearItems: [GearLockerItem]?, gearSettings: GearAutomationSettings = .init(), plans: [DivePlan] = [], units: UnitPreferences, dateTime: DateTimePreferences = .init(), now: Date = .now, calendar: Calendar = .current) {
        var years: [Int: Int] = [:]
        for dive in dives {
            var local = Calendar(identifier: .gregorian)
            local.timeZone = dive.timeZone
            years[local.component(.year, from: dive.startTime), default: 0] += 1
        }
        // A dive dated ahead by mistake is not the last dive.
        let last = dives.filter { $0.startTime <= now }.max { $0.startTime < $1.startTime }
        self.init(
            diveCount: dives.count,
            totalTimeSeconds: dives.compactMap(\.details.durationSeconds).reduce(0, +),
            divesByYear: years,
            lastDive: last.map { dive in
                LastDive(
                    id: dive.id, title: dive.displayTitle, place: dive.listLocation, number: numbers[dive.id],
                    startTime: dive.startTime, timeZoneIdentifier: dive.timeZoneIdentifier,
                    maxDepthMeters: dive.details.maxDepthMeters, durationSeconds: dive.details.durationSeconds
                )
            },
            gear: gearItems.map { Self.gearTasks(items: $0, dives: dives, settings: gearSettings, now: now, calendar: calendar) },
            nextDives: Self.nextDives(plans: plans, history: dives, now: now),
            units: units,
            dateTime: dateTime
        )
    }

    /// What is due now or by dive count, then what comes up by date.
    static func gearTasks(items: [GearLockerItem], dives: [DiveLog], settings: GearAutomationSettings, now: Date, calendar: Calendar) -> [GearTask] {
        let current = GearAlerts.reminders(items: items, dives: dives, settings: settings, now: now, calendar: calendar).map { reminder in
            var title: String?
            if case .maintenance(let task) = reminder.kind { title = task.title }
            return GearTask(id: reminder.id, itemName: reminder.item.name, title: title, dueDate: reminder.dueDate, divesLeft: reminder.divesLeft)
        }
        let listed = Set(current.map(\.id))
        let later = GearAlerts.upcomingDates(items: items, settings: settings, now: now, calendar: calendar)
            .filter { !listed.contains($0.id) }
            .map { GearTask(id: $0.id, itemName: $0.item.name, title: $0.id.hasSuffix("-warranty") ? nil : $0.title, dueDate: $0.date) }
        return Array((current + later).prefix(maxGearTasks))
    }

    // MARK: Drawing

    /// Dives in the year `date` falls in.
    public func dives(inYearOf date: Date, calendar: Calendar = .current) -> Int {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return divesByYear[gregorian.component(.year, from: date)] ?? 0
    }

    /// Whole calendar days since the last dive: 0 on the day itself.
    public func daysSinceLastDive(on date: Date, calendar: Calendar = .current) -> Int? {
        guard let lastDive else { return nil }
        // The dive's own local day, laid over the diver's calendar, so a
        // late dive abroad doesn't count as the next day at home.
        var there = calendar
        there.timeZone = lastDive.timeZone
        let parts = there.dateComponents([.era, .year, .month, .day], from: lastDive.startTime)
        guard let day = calendar.date(from: parts) else { return nil }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: calendar.startOfDay(for: date)).day ?? 0
        return max(0, days)
    }

    /// When widgets should redraw: now, then each midnight for a week.
    public static func refreshDates(from now: Date, days: Int = 7, calendar: Calendar = .current) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return [now] + (1...max(1, days)).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }
}

public extension WidgetSnapshot {
    /// For previews and the widget gallery. Clearly sample data.
    static func sample(units: UnitPreferences = .metric, now: Date = .now) -> WidgetSnapshot {
        WidgetSnapshot(
            diveCount: 128,
            totalTimeSeconds: 98 * 3_600,
            divesByYear: [Calendar(identifier: .gregorian).component(.year, from: now): 24],
            lastDive: LastDive(id: UUID(), title: "Sample Reef", place: "Sample Bay", number: 128, startTime: now.addingTimeInterval(-12 * 86_400), maxDepthMeters: 24.4, durationSeconds: 52 * 60),
            gear: [
                GearTask(id: "1", itemName: "Sample Regulator", title: "Service", dueDate: now.addingTimeInterval(-3 * 86_400)),
                GearTask(id: "2", itemName: "Sample BCD", title: "Check o-rings", divesLeft: 3),
                GearTask(id: "3", itemName: "Sample Tank", title: "Visual inspection", dueDate: now.addingTimeInterval(90 * 86_400)),
            ],
            nextDives: [
                NextDive(planID: UUID(), title: "Sample Reef", start: now.addingTimeInterval(3 * 86_400), number: 1, divesInPlan: 2, maxDepthMeters: 18, durationSeconds: 45 * 60, mix: .nitrox(32), shownUntil: now.addingTimeInterval(4 * 86_400)),
            ],
            units: units
        )
    }
}
