import Foundation
import Testing
@testable import PelagicKit

struct GearMaintenanceTests {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d))!
    }

    private func dives(_ count: Int, after start: Date, using item: GearLockerItem) -> [DiveLog] {
        (1...max(1, count)).prefix(count).map { i in
            var dive = DiveLog(startTime: start.addingTimeInterval(Double(i) * 86_400))
            dive.gear.lockerItemIDs = [item.id]
            return dive
        }
    }

    @Test func suggestedSchedules() {
        let reg = GearMaintenance.suggestedTasks(for: .regulator)
        #expect(reg.count == 1 && reg[0].intervalMonths == 12 && reg[0].intervalDives == 100)
        let bcd = GearMaintenance.suggestedTasks(for: .bcd)
        #expect(bcd.map(\.intervalMonths) == [12, nil])
        #expect(bcd.map(\.intervalDives) == [nil, 40])
        #expect(GearMaintenance.suggestedTasks(for: .computer).first?.intervalMonths == 24)
        #expect(GearMaintenance.suggestedTasks(for: .suit).first?.intervalMonths == 12)
        #expect(GearMaintenance.suggestedTasks(for: .tank).map(\.intervalMonths) == [12, 60])
        #expect(GearMaintenance.suggestedTasks(for: .camera).isEmpty)
        #expect(GearMaintenance.suggestedTasks(for: .other).isEmpty)
    }

    @Test func dueByTimeOrDivesWhicheverFirst() {
        let task = MaintenanceTask(title: "Service", intervalMonths: 12, intervalDives: 100, lastDone: day(2026, 1, 1))
        let item = GearLockerItem(kind: .regulator, name: "Reg", maintenance: [task])

        // 10 dives, mid-year: fine.
        let ok = GearMaintenance.status(of: task, on: item, dives: dives(10, after: day(2026, 1, 1), using: item), now: day(2026, 6, 1), calendar: calendar)
        #expect(ok.state == .ok)
        #expect(ok.dueDate == day(2027, 1, 1))
        #expect(ok.divesLeft == 90)

        // 96 dives: due soon by count.
        let soonByDives = GearMaintenance.status(of: task, on: item, dives: dives(96, after: day(2026, 1, 1), using: item), now: day(2026, 6, 1), calendar: calendar)
        #expect(soonByDives.state == .dueSoon)

        // 100 dives: due, even though the year isn't up.
        let dueByDives = GearMaintenance.status(of: task, on: item, dives: dives(100, after: day(2026, 1, 1), using: item), now: day(2026, 6, 1), calendar: calendar)
        #expect(dueByDives.state == .due)

        // Few dives but within 30 days of the date: due soon; after it: due.
        #expect(GearMaintenance.status(of: task, on: item, dives: [], now: day(2026, 12, 15), calendar: calendar).state == .dueSoon)
        #expect(GearMaintenance.status(of: task, on: item, dives: [], now: day(2027, 1, 1), calendar: calendar).state == .due)
    }

    @Test func countsFromPurchaseThenAddedWhenNeverDone() {
        let task = MaintenanceTask(title: "Visual inspection", intervalMonths: 12)
        var item = GearLockerItem(kind: .tank, name: "Tank", addedAt: day(2025, 3, 1), maintenance: [task])
        #expect(GearMaintenance.baseline(of: task, on: item) == day(2025, 3, 1))
        item.purchaseDate = day(2024, 5, 1)
        #expect(GearMaintenance.status(of: task, on: item, dives: [], now: day(2025, 6, 1), calendar: calendar).dueDate == day(2025, 5, 1))
    }

    @Test func onlyDivesWithTheItemAfterTheLastServiceCount() {
        let task = MaintenanceTask(title: "Check", intervalDives: 40, lastDone: day(2026, 3, 1))
        let item = GearLockerItem(kind: .bcd, name: "BCD", maintenance: [task])
        var before = DiveLog(startTime: day(2026, 2, 1))
        before.gear.lockerItemIDs = [item.id]
        let other = DiveLog(startTime: day(2026, 4, 1))
        let counted = dives(3, after: day(2026, 3, 1), using: item)
        let status = GearMaintenance.status(of: task, on: item, dives: [before, other] + counted, now: day(2026, 5, 1), calendar: calendar)
        #expect(status.divesSince == 3)
        #expect(status.divesLeft == 37)
    }

    @Test func warrantyEndAndState() {
        var item = GearLockerItem(kind: .computer, name: "Computer", purchaseDate: day(2024, 6, 1), warranty: .months(24))
        #expect(GearMaintenance.warrantyEnd(of: item, calendar: calendar) == day(2026, 6, 1))
        #expect(GearMaintenance.warrantyState(of: item, now: day(2026, 1, 1), calendar: calendar) == .ok)
        #expect(GearMaintenance.warrantyState(of: item, now: day(2026, 5, 1), calendar: calendar) == .dueSoon)
        #expect(GearMaintenance.warrantyState(of: item, now: day(2026, 6, 2), calendar: calendar) == .due)
        item.warranty = .lifetime
        #expect(GearMaintenance.warrantyEnd(of: item, calendar: calendar) == nil)
        item.warranty = .months(12)
        item.purchaseDate = nil
        #expect(GearMaintenance.warrantyState(of: item, calendar: calendar) == nil)
    }

    @Test func remindersMostUrgentFirst() {
        let soon = GearLockerItem(kind: .tank, name: "Tank", maintenance: [MaintenanceTask(title: "Visual inspection", intervalMonths: 12, lastDone: day(2025, 7, 1))])
        let overdue = GearLockerItem(kind: .regulator, name: "Reg", maintenance: [MaintenanceTask(title: "Service", intervalMonths: 12, lastDone: day(2025, 1, 1))])
        let fine = GearLockerItem(kind: .regulator, name: "New reg", maintenance: [MaintenanceTask(title: "Service", intervalMonths: 12, lastDone: day(2026, 5, 1))])
        let warranty = GearLockerItem(kind: .computer, name: "Computer", purchaseDate: day(2024, 7, 10), warranty: .months(24))
        let reminders = GearMaintenance.reminders(items: [soon, overdue, fine, warranty], dives: [], now: day(2026, 6, 15), calendar: calendar)
        #expect(reminders.map(\.item.name) == ["Reg", "Tank", "Computer"])
        #expect(reminders.map(\.state) == [.due, .dueSoon, .dueSoon])
        #expect(reminders.last?.kind == .warranty)
    }

    @Test func upcomingDatesSkipThePastAndDiveOnlyTasks() {
        let item = GearLockerItem(kind: .bcd, name: "BCD", purchaseDate: day(2026, 1, 1), warranty: .months(12), maintenance: [
            MaintenanceTask(title: "Service", intervalMonths: 12),
            MaintenanceTask(title: "Check", intervalDives: 40),
        ])
        let dates = GearMaintenance.upcomingDates(items: [item], now: day(2026, 6, 1), calendar: calendar)
        #expect(dates.map(\.date) == [day(2027, 1, 1), day(2027, 1, 1)])
        #expect(GearMaintenance.upcomingDates(items: [item], now: day(2027, 2, 1), calendar: calendar).isEmpty)
    }

    @Test func detailsRoundTripAndTolerateOldData() throws {
        let item = GearLockerItem(kind: .regulator, name: "Reg", manufacturer: "Maker (placeholder)", model: "Model 1", serialNumber: "SN1", purchaseDate: day(2025, 1, 1), warranty: .lifetime, maintenance: GearMaintenance.suggestedTasks(for: .regulator), notes: "Hi")
        let data = try JSONEncoder().encode(item.details)
        #expect(try JSONDecoder().decode(GearDetails.self, from: data) == item.details)
        let partial = try JSONDecoder().decode(GearDetails.self, from: Data(#"{"model":"X","warranty":{"weird":{}}}"#.utf8))
        #expect(partial.model == "X")
        #expect(partial.warranty == .none)
        #expect(try JSONDecoder().decode(GearKind.self, from: Data(#""scooter""#.utf8)) == .other)
    }
}

#if canImport(SwiftData)
@MainActor
struct GearLockerEditingTests {
    @Test func addGivesSuggestedScheduleAndUpdatesAndDeletes() throws {
        let store = DiveStore.inMemory()
        let ids = try store.addToLocker([GearLockerItem(kind: .regulator, name: "Reg")])
        var item = try #require(try store.lockerItems().first)
        #expect(item.maintenance.count == 1)

        item.kind = .bcd
        item.serialNumber = "SN-1"
        item.warranty = .months(24)
        try store.updateLockerItem(item)
        let saved = try #require(try store.lockerItems().first)
        #expect(saved.kind == .bcd)
        #expect(saved.serialNumber == "SN-1")
        #expect(saved.warranty == .months(24))

        var dive = SampleDives.blank
        dive.gear.lockerItemIDs = ids
        try store.save(dive)
        try store.deleteLockerItem(id: item.id)
        #expect(try store.lockerItems().isEmpty)
        #expect(try store.dive(id: dive.id)?.gear.lockerItemIDs.isEmpty == true)
    }
}
#endif
