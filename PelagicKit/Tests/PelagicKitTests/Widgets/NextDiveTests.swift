import Foundation
import Testing
@testable import PelagicKit

struct NextDiveTests {
    private let start = DivePlanTests.date("2026-12-28T01:00:00Z")
    private let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func plan(_ site: String = "Sample Reef", start: Date? = nil, depth: Double? = 18, minutes: Double? = 40, mix: GasMix = .air) -> DivePlan {
        DivePlan(location: DiveLocation(siteName: site), startTime: start ?? self.start, timeZoneIdentifier: "Asia/Manila", maxDepthMeters: depth,
                 durationSeconds: minutes.map { $0 * 60 }, tank: TankUse(mix: mix))
    }

    private func shot(_ plans: [DivePlan], dives: [DiveLog] = [], now: Date? = nil) -> WidgetSnapshot {
        WidgetSnapshot(dives: dives, gearItems: nil, plans: plans, units: .metric, now: now ?? start.addingTimeInterval(-86_400), calendar: utc)
    }

    @Test func theSoonestPlanIsNext() throws {
        let later = plan("Sample Wall", start: start.addingTimeInterval(5 * 86_400))
        let soon = plan()
        let next = try #require(shot([later, soon]).nextDive(at: start.addingTimeInterval(-3_600)))
        #expect(next.planID == soon.id)
        #expect(next.title == "Sample Reef")
        #expect(next.maxDepthMeters == 18)
        #expect(next.durationSeconds == 2_400)
        #expect(!next.isLongestTime)
        #expect(next.warning == nil)
    }

    @Test func theSecondDiveFollowsTheFirst() throws {
        var day = plan()
        day.addDive()
        day.moreDives[0].location = DiveLocation(siteName: "Sample Wall")
        let shot = shot([day])
        #expect(shot.nextDive(at: start.addingTimeInterval(39 * 60))?.number == 1)
        let second = try #require(shot.nextDive(at: start.addingTimeInterval(41 * 60)))
        #expect(second.number == 2)
        #expect(second.divesInPlan == 2)
        #expect(second.title == "Sample Wall")
        #expect(second.start == start.addingTimeInterval(100 * 60))
        #expect(second.isLongestTime)
    }

    @Test func theLastDiveStaysTwoHoursForALateBoat() {
        let shot = shot([plan()])
        #expect(shot.nextDive(at: start.addingTimeInterval(159 * 60)) != nil)
        #expect(shot.nextDive(at: start.addingTimeInterval(161 * 60)) == nil)
    }

    @Test func loggedDivesAreLeftOut() throws {
        var day = plan()
        day.addDive()
        let log = DiveLog(startTime: start, details: DiveDetails(durationSeconds: 2_400, maxDepthMeters: 18))
        day.setLogged(log.id, for: day.id)
        #expect(shot([day], dives: [log]).nextDives?.map(\.number) == [2])
        day.setLogged(UUID(), for: day.moreDives[0].id)
        #expect(shot([day], dives: [log]).nextDives == [])
    }

    @Test func pastTheGasDepthShowsAWarningAndNoTime() throws {
        for minutes in [nil, 20.0] {
            let next = try #require(shot([plan(depth: 40, minutes: minutes, mix: .nitrox(32))]).nextDives?.first)
            #expect(next.warning == .pastSafeDepth)
            #expect(next.durationSeconds == nil)
        }
    }

    @Test func aTypedTimePastTheNoStopLimitAsksToCheckThePlan() throws {
        let next = try #require(shot([plan(depth: 30, minutes: 90)]).nextDives?.first)
        #expect(next.warning == .checkPlan)
        #expect(next.durationSeconds == nil)
    }

    @Test func daysCountInTheDivesOwnZone() throws {
        // 07:00 on 28 December in Manila is still 27 December in UTC.
        let next = try #require(shot([plan(start: DivePlanTests.date("2026-12-27T23:00:00Z"))]).nextDives?.first)
        #expect(next.daysUntil(from: DivePlanTests.date("2026-12-26T12:00:00Z"), calendar: utc) == 2)
        #expect(next.daysUntil(from: DivePlanTests.date("2026-12-27T00:00:00Z"), calendar: utc) == 1)
        #expect(next.daysUntil(from: DivePlanTests.date("2026-12-28T00:30:00Z"), calendar: utc) == 0)
        #expect(next.daysUntil(from: DivePlanTests.date("2026-12-29T00:30:00Z"), calendar: utc) == 0)
    }

    @Test func widgetsRedrawWhenTheNextDiveChanges() {
        let now = DivePlanTests.date("2026-12-28T00:30:00Z")
        let dates = shot([plan()], now: now).refreshDates(from: now, days: 1, calendar: utc)
        #expect(dates == [now, start.addingTimeInterval(160 * 60), DivePlanTests.date("2026-12-29T00:00:00Z")])
    }

    @Test func aFileFromBeforePlansStillReads() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(shot([plan()]))) as? [String: Any])
        json["nextDives"] = nil
        let old = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.nextDives == nil)
        #expect(old.nextDive(at: start) == nil)
    }
}
