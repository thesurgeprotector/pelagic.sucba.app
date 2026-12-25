import Foundation
import Testing
@testable import PelagicKit

private let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()
private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
    utc.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
}
private func dive(_ start: Date, minutes: Double? = 50, zone: String = "UTC") -> DiveLog {
    var dive = DiveLog(startTime: start, timeZoneIdentifier: zone)
    dive.details.durationSeconds = minutes.map { $0 * 60 }
    dive.details.maxDepthMeters = 20
    return dive
}
private func snapshot(_ dives: [DiveLog], gear: [GearLockerItem]? = [], now: Date) -> WidgetSnapshot {
    WidgetSnapshot(dives: dives, gearItems: gear, units: .metric, now: now, calendar: utc)
}

struct WidgetSnapshotTests {
    @Test func countsDivesAndPicksTheLast() {
        let dives = [dive(date(2025, 12, 30)), dive(date(2026, 3, 1)), dive(date(2026, 5, 1), minutes: nil)]
        let shot = snapshot(dives, now: date(2026, 5, 3))
        #expect(shot.diveCount == 3)
        #expect(shot.totalTimeSeconds == 6000)
        #expect(shot.lastDive?.id == dives[2].id)
        #expect(shot.dives(inYearOf: date(2026, 6, 1), calendar: utc) == 2)
        #expect(shot.dives(inYearOf: date(2027, 1, 1), calendar: utc) == 0)
    }

    @Test func anEmptyLogHasNoLastDive() {
        let shot = snapshot([], now: date(2026, 5, 3))
        #expect(shot.lastDive == nil)
        #expect(shot.daysSinceLastDive(on: date(2026, 5, 3), calendar: utc) == nil)
    }

    @Test func aDiveDatedAheadIsNotTheLastDive() {
        let past = dive(date(2026, 5, 1))
        #expect(snapshot([past, dive(date(2027, 5, 1))], now: date(2026, 5, 3)).lastDive?.id == past.id)
    }

    @Test func daysSinceTurnAtMidnight() {
        let shot = snapshot([dive(date(2026, 5, 1, 22))], now: date(2026, 5, 1, 23))
        #expect(shot.daysSinceLastDive(on: date(2026, 5, 1, 23), calendar: utc) == 0)
        #expect(shot.daysSinceLastDive(on: date(2026, 5, 2, 0), calendar: utc) == 1)
        #expect(shot.daysSinceLastDive(on: date(2026, 5, 11), calendar: utc) == 10)
    }

    @Test func daysSinceUseTheDivesOwnLocalDay() {
        // 01:00 on 2 May in Manila is still 1 May in UTC.
        let shot = snapshot([dive(date(2026, 5, 1, 17), zone: "Asia/Manila")], now: date(2026, 5, 3))
        #expect(shot.daysSinceLastDive(on: date(2026, 5, 3), calendar: utc) == 1)
    }

    @Test func redrawsAtEachMidnight() {
        #expect(WidgetSnapshot.refreshDates(from: date(2026, 5, 1, 9), days: 2, calendar: utc) == [date(2026, 5, 1, 9), date(2026, 5, 2, 0), date(2026, 5, 3, 0)])
    }

    // MARK: Gear

    private func regulator(_ tasks: [MaintenanceTask], warrantyMonths: Int? = nil) -> GearLockerItem {
        var item = GearLockerItem(kind: .regulator, name: "Sample Regulator")
        item.purchaseDate = date(2026, 1, 1)
        item.maintenance = tasks
        if let warrantyMonths { item.warranty = .months(warrantyMonths) }
        return item
    }

    @Test func gearListsWhatIsDueThenWhatIsComing() throws {
        let item = regulator([MaintenanceTask(title: "Later", intervalMonths: 12), MaintenanceTask(title: "Overdue", intervalMonths: 3)], warrantyMonths: 24)
        let gear = try #require(snapshot([], gear: [item], now: date(2026, 5, 1)).gear)
        #expect(gear.map(\.title) == ["Overdue", "Later", nil])
        #expect(gear.map { $0.state(now: date(2026, 5, 1), calendar: utc) } == [.due, .ok, .ok])
    }

    @Test func aTaskComesDueWithoutTheAppOpening() throws {
        let gear = try #require(snapshot([], gear: [regulator([MaintenanceTask(title: "Service", intervalMonths: 12)])], now: date(2026, 5, 1)).gear?.first)
        #expect(gear.state(now: date(2026, 12, 15), calendar: utc) == .dueSoon)
        #expect(gear.state(now: date(2027, 1, 2), calendar: utc) == .due)
    }

    @Test func dueByDiveCount() {
        #expect(WidgetSnapshot.GearTask(id: "a", itemName: "BCD", title: "Check", divesLeft: 0).state(now: .now) == .due)
        #expect(WidgetSnapshot.GearTask(id: "a", itemName: "BCD", title: "Check", divesLeft: 5).state(now: .now) == .dueSoon)
        #expect(WidgetSnapshot.GearTask(id: "a", itemName: "BCD", title: "Check", divesLeft: 6).state(now: .now) == .ok)
    }

    @Test func gearIsLeftOutWithoutThePlanForIt() {
        #expect(snapshot([], gear: nil, now: date(2026, 5, 1)).gear == nil)
        #expect(snapshot([], gear: [], now: date(2026, 5, 1)).gear == [])
    }

    // MARK: File

    @Test func theFileKeepsEverythingAndNoticesNoChange() throws {
        let file = WidgetSnapshotFile(url: FileManager.default.temporaryDirectory.appendingPathComponent("widgets-\(UUID().uuidString).json"))
        defer { try? FileManager.default.removeItem(at: file.url) }
        let shot = snapshot([dive(date(2026, 5, 1))], gear: [regulator([MaintenanceTask(title: "Service", intervalMonths: 12)])], now: date(2026, 5, 3))
        #expect(file.read() == nil)
        #expect(try file.write(shot))
        #expect(file.read() == shot)
        #expect(try !file.write(shot))
    }

    @Test func theAppAndItsWidgetsShareOneGroup() {
        #expect(WidgetSnapshotFile.groupID(bundleIdentifier: "com.example.app") == "group.com.example.app")
        #expect(WidgetSnapshotFile.groupID(bundleIdentifier: "com.example.app.widgets") == "group.com.example.app")
        #expect(WidgetSnapshotFile.groupID(bundleIdentifier: nil) == nil)
    }
}

struct AppLinkTests {
    @Test func linksSurviveTheTripThroughAURL() {
        for link in [AppLink.log, .dive(UUID()), .newDive, .diveTimer, .gear, .plan(UUID()), .plans] {
            #expect(AppLink(url: link.url) == link)
        }
    }

    @Test func otherURLsAreIgnored() {
        #expect(AppLink(url: URL(string: "https://example.com/dive")!) == nil)
        #expect(AppLink(url: URL(string: "divelog://dive/not-an-id")!) == nil)
        #expect(AppLink(url: URL(string: "divelog://elsewhere")!) == nil)
        #expect(AppLink(url: URL(string: "divelog://plan")!) == nil)
    }
}
