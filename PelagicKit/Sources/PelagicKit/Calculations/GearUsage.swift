import Foundation

/// Usage stats per locker item (Serge, 2026-12-14): dives, time
/// underwater, deepest dive, first and last use, and dives this year.
/// Kit gear counts the dives of what it's kept with (`GearKits`).
public enum GearUsage {
    public struct Stats: Sendable, Equatable {
        public var dives: Int
        /// Total time underwater on dives with a duration, in seconds.
        public var totalSeconds: TimeInterval
        /// Deepest dive with a depth logged, in meters.
        public var deepestMeters: Double?
        public var firstUsed: Date?
        public var lastUsed: Date?
        /// Dives in the calendar year of `now`.
        public var divesThisYear: Int
        /// Sites dived with it (distinct names, ignoring case).
        public var sites: Int
        /// Average time of the dives with a duration, in seconds.
        public var averageSeconds: TimeInterval?

        public static let unused = Stats(dives: 0, totalSeconds: 0, deepestMeters: nil, firstUsed: nil, lastUsed: nil, divesThisYear: 0, sites: 0, averageSeconds: nil)
    }

    public static func stats(for item: GearLockerItem, dives: [DiveLog], locker: [GearLockerItem], now: Date = .now, calendar: Calendar = .current) -> Stats {
        let lockerWithItem = locker.contains { $0.id == item.id } ? locker : locker + [item]
        let ids = GearKits.diveIDs(of: item, in: dives, locker: lockerWithItem)
        let used = dives.filter { ids.contains($0.id) }
        guard !used.isEmpty else { return .unused }
        let year = calendar.component(.year, from: now)
        let durations = used.compactMap(\.details.durationSeconds)
        let sites = Set(used.map { $0.location.siteName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
        return Stats(
            dives: used.count,
            totalSeconds: durations.reduce(0, +),
            deepestMeters: used.compactMap(\.details.maxDepthMeters).max(),
            firstUsed: used.map(\.startTime).min(),
            lastUsed: used.map(\.startTime).max(),
            divesThisYear: used.filter { calendar.component(.year, from: $0.startTime) == year }.count,
            sites: sites.count,
            averageSeconds: durations.isEmpty ? nil : durations.reduce(0, +) / Double(durations.count)
        )
    }
}

/// Tank inspection alerts (Serge, 2026-12-14): each tank's visual
/// inspection (VIP) and hydrostatic test, from its service tasks.
public enum TankInspections {
    public struct Status: Sendable, Equatable, Identifiable {
        public var item: GearLockerItem
        public var role: MaintenanceTask.Role
        /// The task the status comes from; nil when the tank has none.
        public var task: MaintenanceTask?
        /// Last done (from the task), if recorded.
        public var lastDone: Date?
        public var dueDate: Date?
        /// `.due` when out of date or never recorded; nil when the tank has
        /// no task for it.
        public var state: GearMaintenance.State?

        public var id: String { "\(item.id.uuidString)-\(role.rawValue)" }
    }

    /// Visual inspection and hydro test status for one tank, in that order.
    public static func statuses(for tank: GearLockerItem, now: Date = .now, calendar: Calendar = .current) -> [Status] {
        MaintenanceTask.Role.allCases.map { role in
            guard let task = tank.maintenance.first(where: { $0.resolvedRole == role }) else {
                return Status(item: tank, role: role, task: nil, lastDone: nil, dueDate: nil, state: nil)
            }
            let status = GearMaintenance.status(of: task, on: tank, dives: [], now: now, calendar: calendar)
            return Status(item: tank, role: role, task: task, lastDone: task.lastDone, dueDate: status.dueDate, state: status.state)
        }
    }

    /// Tanks on `dive` (linked locker items) whose inspection or hydro test
    /// was out of date on the dive's day: for a warning on the log form.
    public static func outOfDate(on dive: DiveLog, locker: [GearLockerItem], calendar: Calendar = .current) -> [Status] {
        let ids = Set(dive.gear.lockerItemIDs)
        return locker
            .filter { $0.kind == .tank && ids.contains($0.id) }
            .flatMap { statuses(for: $0, now: dive.startTime, calendar: calendar) }
            .filter { $0.state == .due }
    }
}

/// Certification expiry (Serge, 2026-12-14): cards with an expiry date,
/// such as first aid, oxygen provider or instructor renewals.
public enum CertificationExpiry {
    /// "Expires soon" this many days before.
    public static let soonDays = 60

    public struct Alert: Sendable, Equatable, Identifiable {
        public var certification: Certification
        public var expiresOn: Date
        /// `.dueSoon` before the date, `.due` from it.
        public var state: GearMaintenance.State
        public var id: UUID { certification.id }
    }

    public static func state(of certification: Certification, now: Date = .now, calendar: Calendar = .current) -> GearMaintenance.State? {
        guard let end = certification.expiresOn else { return nil }
        if now >= end { return .due }
        if let soon = calendar.date(byAdding: .day, value: -soonDays, to: end), now >= soon { return .dueSoon }
        return .ok
    }

    /// Cards expired or expiring soon, expired first, then soonest. An
    /// expired card is listed for `soonDays` after it ends, then dropped
    /// (renewed or let go, it stays on the card either way).
    public static func alerts(for certifications: [Certification], now: Date = .now, calendar: Calendar = .current) -> [Alert] {
        certifications.compactMap { cert -> Alert? in
            guard let end = cert.expiresOn, let state = state(of: cert, now: now, calendar: calendar), state > .ok,
                  let forget = calendar.date(byAdding: .day, value: soonDays, to: end), now < forget else { return nil }
            return Alert(certification: cert, expiresOn: end, state: state)
        }
        .sorted { a, b in
            if a.state != b.state { return a.state > b.state }
            return a.expiresOn < b.expiresOn
        }
    }
}

/// What the Gear Locker's Needs Attention list and the notifications show,
/// following the diver's alert settings.
public enum GearAlerts {
    /// Reminders the settings let through: tank inspection and hydro tasks
    /// follow `tankAlerts`, everything else (service, warranty) follows
    /// `serviceReminders`.
    public static func reminders(items: [GearLockerItem], dives: [DiveLog], settings: GearAutomationSettings, now: Date = .now, calendar: Calendar = .current) -> [GearMaintenance.Reminder] {
        GearMaintenance.reminders(items: items, dives: dives, now: now, calendar: calendar).filter { allows($0.kind, on: $0.item, settings: settings) }
    }

    /// Dated reminders to schedule as notifications, per the settings.
    public static func upcomingDates(items: [GearLockerItem], settings: GearAutomationSettings, now: Date = .now, calendar: Calendar = .current) -> [(id: String, item: GearLockerItem, title: String, date: Date)] {
        let filtered = items.map { item in
            var copy = item
            copy.maintenance = item.maintenance.filter { allows(.maintenance($0), on: item, settings: settings) }
            if !settings.serviceReminders { copy.warranty = .none }
            return copy
        }
        return GearMaintenance.upcomingDates(items: filtered, now: now, calendar: calendar)
    }

    /// Certification alerts, if turned on.
    public static func certifications(_ certifications: [Certification], settings: GearAutomationSettings, now: Date = .now, calendar: Calendar = .current) -> [CertificationExpiry.Alert] {
        settings.certificationAlerts ? CertificationExpiry.alerts(for: certifications, now: now, calendar: calendar) : []
    }

    /// How many things need attention: for the tab badge.
    public static func count(items: [GearLockerItem], dives: [DiveLog], certifications: [Certification], settings: GearAutomationSettings, now: Date = .now) -> Int {
        reminders(items: items, dives: dives, settings: settings, now: now).count
            + self.certifications(certifications, settings: settings, now: now).count
    }

    private static func allows(_ kind: GearMaintenance.Reminder.Kind, on item: GearLockerItem, settings: GearAutomationSettings) -> Bool {
        switch kind {
        case .maintenance(let task): item.kind == .tank && task.resolvedRole != nil ? settings.tankAlerts : settings.serviceReminders
        case .warranty: settings.serviceReminders
        }
    }
}
