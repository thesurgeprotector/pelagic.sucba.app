import Foundation

/// Service schedules, warranty expiry and reminders for locker gear.
///
/// Suggested schedules are starting points the diver can change. They
/// follow the guidance Serge gave (December 2026) and, for cylinders, the
/// common inspection rules; always check the maker's manual and local law.
public enum GearMaintenance {
    // MARK: Suggestions

    /// The schedule a new item of this kind starts with.
    /// - Regulator: service every 12 months or 100 dives.
    /// - BCD: service every 12 months; o-rings, bladder and low-pressure
    ///   inflator checked every 40 dives.
    /// - Computer: service every 24 months (makers say 1 to 2 years; see the manual).
    /// - Suit: drysuit service every 12 months.
    /// - Tank: visual inspection every 12 months; hydrostatic test every
    ///   5 years (the US DOT interval for steel and aluminum scuba
    ///   cylinders; some countries test more often).
    /// - Camera, gauges, tech diving gear and other gear: none (no
    ///   general schedule we can stand behind; the diver adds their own).
    public static func suggestedTasks(for kind: GearKind) -> [MaintenanceTask] {
        switch kind {
        case .regulator:
            [MaintenanceTask(title: String(localized: "Service"), intervalMonths: 12, intervalDives: 100)]
        case .bcd:
            [
                MaintenanceTask(title: String(localized: "Service"), intervalMonths: 12),
                MaintenanceTask(title: String(localized: "Check o-rings, bladder and inflator"), intervalDives: 40),
            ]
        case .computer:
            [MaintenanceTask(title: String(localized: "Service (see the manual: 1–2 years)"), intervalMonths: 24)]
        case .suit:
            [MaintenanceTask(title: String(localized: "Drysuit service"), intervalMonths: 12)]
        case .tank:
            [
                MaintenanceTask(title: String(localized: "Visual inspection"), intervalMonths: 12, role: .visualInspection),
                MaintenanceTask(title: String(localized: "Hydrostatic test"), intervalMonths: 60, role: .hydroTest),
            ]
        case .mask, .fins, .camera, .gauge, .tech, .other:
            []
        }
    }

    /// The schedule for a catalog sub-category. A backplate or harness on
    /// its own has no bladder or inflator to service, so it starts with
    /// none; every other sub-category starts with the kind's suggestion.
    public static func suggestedTasks(for kind: GearKind, category: GearCatalogItem.Category?) -> [MaintenanceTask] {
        if kind == .bcd, category == .backplate { return [] }
        // Wet and semi-dry suits, shorties and skins have no service schedule;
        // only drysuits keep the drysuit service.
        if kind == .suit, let category, category != .drysuit { return [] }
        return suggestedTasks(for: kind)
    }

    /// More reminders the diver can add with one tap from "Add a Reminder"
    /// (Serge, 2026-12-14: every kind of gear can have a reminder). None is
    /// added on its own. The intervals are starting points the app picked,
    /// not maker or legal figures, and the diver sets them from their
    /// manual before adding.
    public static func optionalTasks(for kind: GearKind) -> [MaintenanceTask] {
        func task(_ title: String.LocalizationValue, months: Int? = nil, dives: Int? = nil) -> MaintenanceTask {
            MaintenanceTask(title: String(localized: title), intervalMonths: months, intervalDives: dives)
        }
        return switch kind {
        case .computer: [task("Battery check", months: 12), task("Firmware update check", months: 6)]
        case .bcd: [task("Check harness and webbing", months: 12), task("Rinse and dry inside the bladder", dives: 10)]
        case .regulator: [task("Hoses and mouthpiece check", months: 6)]
        case .tank: [task("Valve service", months: 12), task("Burst disc replacement", months: 60)]
        case .suit: [task("Zip wax or lube", dives: 10), task("Seams and seals check", months: 12)]
        case .mask: [task("Strap and skirt check", months: 12)]
        case .fins: [task("Strap and buckle check", months: 12)]
        case .camera: [task("Housing o-ring replacement", months: 12), task("O-ring clean and grease", dives: 5), task("Strobe and light battery check", months: 6)]
        case .gauge: [task("Transmitter battery", months: 12), task("Gauge service", months: 12)]
        case .tech: [task("Rebreather service", months: 12), task("Oxygen cell replacement", months: 12), task("Scrubber and o-ring check", dives: 10)]
        case .other: [task("Battery and o-ring check", months: 6), task("Service", months: 12), task("Check for wear", months: 12)]
        }
    }

    // MARK: Status

    public enum State: Int, Sendable, Comparable {
        case ok, dueSoon, due
        public static func < (a: State, b: State) -> Bool { a.rawValue < b.rawValue }
    }

    /// "Due soon" this many days before a date.
    public static let soonDays = 30
    /// "Due soon" with this many dives left.
    public static let soonDives = 5
    /// Warranty "ending soon" this many days before.
    public static let warrantySoonDays = 60

    public struct TaskStatus: Sendable, Equatable {
        public var task: MaintenanceTask
        /// When it's due by time, if it has a time interval.
        public var dueDate: Date?
        /// Dives logged with the item since it was last done.
        public var divesSince: Int
        /// Dives left before it's due by count, if it has a dive interval.
        public var divesLeft: Int?
        public var state: State
    }

    /// When counting starts for a task: last done, else purchase, else added.
    public static func baseline(of task: MaintenanceTask, on item: GearLockerItem) -> Date {
        task.lastDone ?? item.purchaseDate ?? item.addedAt
    }

    /// `locker` lets kit gear count the dives of what it's kept with
    /// (`GearKits`); without it only dives the item is linked to count.
    public static func status(of task: MaintenanceTask, on item: GearLockerItem, dives: [DiveLog], locker: [GearLockerItem] = [], now: Date = .now, calendar: Calendar = .current) -> TaskStatus {
        let start = baseline(of: task, on: item)
        let dueDate = task.intervalMonths.flatMap { calendar.date(byAdding: .month, value: $0, to: start) }
        // Kit gear (an attached second stage, a housing...) dives whenever what it's kept with does.
        let onDives = GearKits.diveIDs(of: item, in: dives, locker: locker.contains { $0.id == item.id } ? locker : locker + [item])
        let divesSince = dives.filter { $0.startTime > start && onDives.contains($0.id) }.count
        let divesLeft = task.intervalDives.map { $0 - divesSince }

        var state = State.ok
        if let dueDate {
            if now >= dueDate { state = .due }
            else if let soon = calendar.date(byAdding: .day, value: -soonDays, to: dueDate), now >= soon { state = max(state, .dueSoon) }
        }
        if let divesLeft {
            if divesLeft <= 0 { state = .due }
            else if divesLeft <= soonDives { state = max(state, .dueSoon) }
        }
        return TaskStatus(task: task, dueDate: dueDate, divesSince: divesSince, divesLeft: divesLeft, state: state)
    }

    /// When the warranty ends: nil without a purchase date, for no warranty
    /// and for lifetime warranties.
    public static func warrantyEnd(of item: GearLockerItem, calendar: Calendar = .current) -> Date? {
        guard case .months(let months) = item.warranty, let bought = item.purchaseDate else { return nil }
        return calendar.date(byAdding: .month, value: months, to: bought)
    }

    public static func warrantyState(of item: GearLockerItem, now: Date = .now, calendar: Calendar = .current) -> State? {
        guard let end = warrantyEnd(of: item, calendar: calendar) else { return nil }
        if now >= end { return .due }
        if let soon = calendar.date(byAdding: .day, value: -warrantySoonDays, to: end), now >= soon { return .dueSoon }
        return .ok
    }

    // MARK: Reminders

    public struct Reminder: Sendable, Equatable, Identifiable {
        public enum Kind: Sendable, Equatable {
            case maintenance(MaintenanceTask)
            /// Warranty ends (`dueSoon`) or has ended (`due`).
            case warranty
        }
        public var item: GearLockerItem
        public var kind: Kind
        public var state: State
        public var dueDate: Date?
        public var divesLeft: Int?

        public var id: String {
            switch kind {
            case .maintenance(let task): "\(item.id.uuidString)-\(task.id.uuidString)"
            case .warranty: "\(item.id.uuidString)-warranty"
            }
        }
    }

    /// Everything due or due soon, most urgent first, then soonest.
    /// An expired warranty is listed for `warrantySoonDays` after it ends,
    /// then dropped.
    public static func reminders(items: [GearLockerItem], dives: [DiveLog], now: Date = .now, calendar: Calendar = .current) -> [Reminder] {
        var result: [Reminder] = []
        for item in items {
            for task in item.maintenance {
                let status = status(of: task, on: item, dives: dives, locker: items, now: now, calendar: calendar)
                if status.state > .ok {
                    result.append(Reminder(item: item, kind: .maintenance(task), state: status.state, dueDate: status.dueDate, divesLeft: status.divesLeft))
                }
            }
            if let state = warrantyState(of: item, now: now, calendar: calendar), state > .ok,
               let end = warrantyEnd(of: item, calendar: calendar),
               let forget = calendar.date(byAdding: .day, value: warrantySoonDays, to: end), now < forget {
                result.append(Reminder(item: item, kind: .warranty, state: state, dueDate: end, divesLeft: nil))
            }
        }
        return result.sorted { a, b in
            if a.state != b.state { return a.state > b.state }
            return (a.dueDate ?? .distantFuture) < (b.dueDate ?? .distantFuture)
        }
    }

    /// Dated reminders to schedule as notifications: each time-based task's
    /// due date and each warranty end that are still ahead.
    public static func upcomingDates(items: [GearLockerItem], now: Date = .now, calendar: Calendar = .current) -> [(id: String, item: GearLockerItem, title: String, date: Date)] {
        var result: [(id: String, item: GearLockerItem, title: String, date: Date)] = []
        for item in items {
            for task in item.maintenance {
                guard let months = task.intervalMonths,
                      let due = calendar.date(byAdding: .month, value: months, to: baseline(of: task, on: item)),
                      due > now else { continue }
                result.append(("\(item.id.uuidString)-\(task.id.uuidString)", item, task.title, due))
            }
            if let end = warrantyEnd(of: item, calendar: calendar), end > now {
                result.append(("\(item.id.uuidString)-warranty", item, String(localized: "Warranty ends"), end))
            }
        }
        return result.sorted { $0.date < $1.date }
    }
}
