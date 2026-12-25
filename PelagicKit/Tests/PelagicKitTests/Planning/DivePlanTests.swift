import Foundation
import Testing
@testable import PelagicKit

struct DivePlanTests {
    static let pin = DivabilityTests.pin
    static func date(_ text: String) -> Date { SyncCoding.parse(text)! }
    static let empty = DiveSiteRegistry(sites: [])

    static func plan(at start: String = "2026-12-24T19:00:00Z") -> DivePlan {
        DivePlan(location: DiveLocation(siteName: "Sample Reef (placeholder)", coordinate: pin), startTime: date(start), timeZoneIdentifier: DivabilityTests.zone,
                 maxDepthMeters: 18, durationSeconds: 2_700, tank: TankUse(tank: TankSpec(waterCapacityLiters: 11.1), mix: .nitrox(32), startPressureBar: 200))
    }

    @Test func aNewPlanStartsTomorrowAtNineWithTheUsualSetup() throws {
        let zone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let gear = DiveGear(bcd: "Sample BCD")
        let plan = DivePlan.new(history: SampleDives.all, gear: gear, now: Self.date("2026-12-24T01:00:00Z"), timeZone: zone) // Dec 23, 5 PM there
        #expect(plan.startTime == Self.date("2026-12-24T17:00:00Z"))
        #expect(plan.gear == gear)
        let usual = DiveAutofill.suggestions(from: SampleDives.all)
        #expect(plan.tank.setup == usual.tankSetup)
        #expect(plan.water == usual.water)
        #expect(DivePlan.new(history: [], gear: nil).tank.mix == .air)
    }

    @Test func movingToThePlacesZoneKeepsTheClockTime() throws {
        var plan = Self.plan()
        plan.timeZoneIdentifier = "America/Los_Angeles" // 11:00
        let manila = try #require(TimeZone(identifier: "Asia/Manila"))
        let moved = try #require(plan.placed(in: manila))
        #expect(moved.startTime == Self.date("2026-12-24T03:00:00Z"))
        #expect(moved.placed(in: moved.timeZone) == nil)
    }

    /// Evening in California is already tomorrow in the Philippines.
    @Test func aNewPlanAcrossTheWorldIsNeverInThePast() throws {
        let zone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let now = Self.date("2026-12-24T04:00:00Z") // Dec 23 20:00 there, Dec 24 12:00 in Bohol
        let bohol = DiveLocation(siteName: "Sample Reef (placeholder)", coordinate: Coordinate(latitude: 9.5, longitude: 123.25))
        let nineThere = Self.date("2026-12-25T01:00:00Z")
        #expect(DivePlan.new(at: bohol, history: [], gear: nil, now: now, timeZone: zone).startTime == nineThere)

        // The place picked in the editor afterwards.
        var plan = DivePlan.new(history: [], gear: nil, now: now, timeZone: zone)
        #expect(plan.movedToPlace(untouchedStart: true, now: now) == plan) // no place yet
        plan.location = bohol
        #expect(plan.movedToPlace(untouchedStart: true, now: now).startTime == nineThere)
        plan.startTime = Self.date("2026-12-28T22:30:00Z") // the diver chose Dec 28, 14:30
        #expect(plan.movedToPlace(untouchedStart: false, now: now).startTime == Self.date("2026-12-28T06:30:00Z"))
        // Close by, the phone's own zone is the better guess.
        plan.location.coordinate = Coordinate(latitude: 33.4, longitude: -118.4)
        #expect(plan.movedToPlace(untouchedStart: true, now: now) == plan)
    }

    @Test func theDraftLogCarriesThePlanButNotWhatHasntHappened() {
        var plan = Self.plan()
        plan.buddies = ["Sample Buddy"]
        plan.notes = "Look for the arch"
        plan.tank.endPressureBar = 60
        let dive = plan.draftLog()
        #expect(dive.startTime == plan.startTime && dive.timeZoneIdentifier == plan.timeZoneIdentifier)
        #expect(dive.location == plan.location && dive.people.buddies == ["Sample Buddy"] && dive.notes.text == "Look for the arch")
        #expect(dive.gas.primary?.startPressureBar == 200 && dive.gas.primary?.endPressureBar == nil)
        #expect(dive.details.maxDepthMeters == nil && dive.details.durationSeconds == nil)
        #expect(dive.id != plan.id)
    }

    @Test func plansStayUpcomingUntilLoggedOrHalfADayLate() {
        let now = Self.date("2026-12-24T20:00:00Z")
        let today = Self.plan(), old = Self.plan(at: "2026-12-24T07:00:00Z"), later = Self.plan(at: "2026-12-30T07:00:00Z")
        var logged = Self.plan()
        logged.loggedDiveID = UUID()
        let all = [later, old, logged, today]
        #expect(DivePlan.upcoming(all, now: now).map(\.id) == [today.id, later.id])
        #expect(DivePlan.past(all, now: now).map(\.id) == [logged.id, old.id])
    }

    @Test func codingRoundTripsAndForgivesMissingKeys() throws {
        var plan = Self.plan()
        plan.createdAt = Self.date("2026-12-23T00:00:00Z")
        plan.packed = ["suit", "tank"]
        plan.gear.suit = ExposureSuit(kind: .wetsuit, thicknessMillimeters: 5)
        plan.caution = .high
        plan.addDive()
        plan.moreDives[0].location = DiveLocation(siteName: "Sample Wall (placeholder)")
        plan.moreDives[0].surfaceIntervalSeconds = 5_400
        #expect(try SyncCoding.decoder.decode(DivePlan.self, from: SyncCoding.encoder.encode(plan)) == plan)
        let bare = #"{"id":"5A3E0000-0000-4000-8000-000000000001","startTime":"2026-12-24T19:00:00Z","water":"lava"}"#
        #expect(try SyncCoding.decoder.decode(DivePlan.self, from: Data(bare.utf8)).water == .salt)
        // A plan saved before a plan could hold several dives.
        let old = try SyncCoding.decoder.decode(DivePlan.self, from: Data(bare.utf8))
        #expect(old.dives.count == 1 && old.dives[0].id == old.id && old.caution == .medium)
    }

    @Test func aLaterDiveIsLoggedWithItsOwnPlaceTimeAndTank() {
        var plan = Self.plan()
        plan.addDive()
        plan.moreDives[0].tank.mix = .air
        let start = plan.startTime.addingTimeInterval(6_000)
        let same = plan.draftLog(of: plan.moreDives[0], start: start)
        #expect(same.location == plan.location && same.startTime == start && same.gas.primary?.mix == .air)
        plan.moreDives[0].location = DiveLocation(siteName: "Sample Wall (placeholder)")
        #expect(plan.draftLog(of: plan.moreDives[0], start: start).location.siteName == "Sample Wall (placeholder)")
    }

    @Test func eachDivesTankIsPacked() {
        var plan = Self.plan()
        plan.addDive()
        #expect(PackingItem.list(for: plan).map(\.content) == [.tank(plan.tank, dive: 1), .tank(plan.tank, dive: 2)])
        #expect(PackingItem.list(for: Self.plan()).map(\.content) == [.tank(plan.tank, dive: nil)])
        #expect(PackingItem.list(for: plan).map(\.id) == ["tank", "tank:" + plan.moreDives[0].id.uuidString])
    }

    // MARK: Packing list

    @Test func theChecklistNamesEachThingOnce() {
        var plan = Self.plan()
        let reg = GearLockerItem(kind: .regulator, name: "sample regulator"), mask = GearLockerItem(kind: .mask, name: "Sample Mask")
        let suit = GearLockerItem(kind: .suit, name: "Sample Suit"), unused = GearLockerItem(kind: .fins, name: "Spare Fins")
        plan.gear = DiveGear(weightKilograms: 4, suit: ExposureSuit(kind: .wetsuit), bcd: "Sample BCD", regulator: "Sample Regulator", computers: ["Sample Computer"],
                             cameras: ["Sample Camera"], other: [" "], lockerItemIDs: [reg.id, mask.id, suit.id])
        plan.extraItems = ["Sunscreen", "sunscreen", ""]
        let list = PackingItem.list(for: plan, locker: [reg, mask, suit, unused])
        #expect(list.map(\.id) == ["suit", "gear:sample bcd", "gear:sample regulator", "gear:sample computer", "tank", "weight", "gear:sample mask", "gear:sample camera", "extra:sunscreen"])
        #expect(PackingItem.list(for: DivePlan(startTime: .now)).isEmpty)
    }

    @Test func noSuitIsNotPacked() {
        var plan = DivePlan(startTime: .now)
        plan.gear.suit = ExposureSuit(kind: .none)
        #expect(PackingItem.list(for: plan).isEmpty)
    }

    @Test func freshWaterSitesSkipTheSea() {
        func water(_ types: [SiteType]) -> WaterType {
            RegistrySite(id: UUID(), name: "Sample (placeholder)", countryCode: "MX", latitude: 20, longitude: -87, types: types).water
        }
        #expect(water([.cenote, .cave]) == .fresh && water([.freshWater]) == .fresh && water([.reef]) == .salt)
    }

    // MARK: Gas

    @Test func theGasPlanSaysWhatItNeeds() throws {
        #expect(PlannedDive().missingForGasPlan(rmvLitersPerMinute: nil) == [.depth, .tankSize, .startPressure, .breathingRate])
        let dive = Self.plan().dives[0]
        #expect(dive.missingForGasPlan(rmvLitersPerMinute: nil) == [.breathingRate])
        #expect(dive.gasPlan(durationSeconds: 2_700, rmvLitersPerMinute: nil, water: .salt) == nil)
        let usual = try #require(dive.gasPlan(durationSeconds: 2_700, rmvLitersPerMinute: 15, water: .salt))
        #expect(try #require(dive.gasPlan(durationSeconds: 2_700, rmvLitersPerMinute: 20, water: .salt)).usedBar > usual.usedBar)
    }

    // MARK: Outlook

    @Test func aDiveInTheForecastGetsAScore() throws {
        let forecast = DivabilityTests.forecast { i, h in
            h.seaLevelMeters = sin(Double(i) / 12 * 2 * .pi)
            h.seaSurfaceTemperatureCelsius = 25
            h.windSpeedMetersPerSecond = i == 9 ? 8 : 3 // 9:00, the dive's hour
        }
        let outlook = PlanOutlook.make(for: Self.plan(), forecast: forecast, registry: Self.empty, now: Self.date("2026-12-24T12:00:00Z"))
        guard case .ready(let conditions, let score) = outlook.forecast else { Issue.record("no forecast"); return }
        #expect(conditions.time == Self.date("2026-12-24T19:00:00Z"))
        #expect(score.score == 85)
        #expect(outlook.waterTemperature == .forecast(celsius: 25))
        #expect(outlook.slacks.count == 4)
        #expect(outlook.tide?.stage == .low)
        #expect(outlook.day?.date == Self.date("2026-12-24T10:00:00Z"))
        #expect(outlook.period == .day)
    }

    @Test func farOffPlansSayWhenTheForecastArrives() {
        let plan = Self.plan(at: "2027-01-10T19:00:00Z")
        let outlook = PlanOutlook.make(for: plan, forecast: nil, registry: Self.empty, now: Self.date("2026-12-24T12:00:00Z"))
        // Midnight in Honolulu on Jan 3: eight forecast days end on the 10th.
        #expect(outlook.forecast == .notYet(from: Self.date("2027-01-03T10:00:00Z")))
        #expect(outlook.sun?.sunrise != nil)
        #expect(!PlanOutlook.isInForecastRange(plan, now: Self.date("2027-01-03T09:59:00Z")))
        #expect(PlanOutlook.isInForecastRange(plan, now: Self.date("2027-01-03T10:00:00Z")))
    }

    @Test func otherReasonsForNoScore() {
        let now = Self.date("2026-12-24T12:00:00Z")
        #expect(PlanOutlook.make(for: Self.plan(), forecast: nil, registry: Self.empty, now: now).forecast == .unavailable)
        #expect(PlanOutlook.make(for: Self.plan(at: "2026-12-20T19:00:00Z"), forecast: nil, registry: Self.empty, now: now).forecast == .past)
        var nowhere = Self.plan()
        nowhere.location = DiveLocation(siteName: "Somewhere")
        let outlook = PlanOutlook.make(for: nowhere, forecast: nil, registry: Self.empty, now: now)
        #expect(outlook.forecast == .noPlace && outlook.sun == nil)
    }

    @Test func theSitesUsualWaterFillsInWithoutAForecast() {
        let id = UUID()
        let site = RegistrySite(id: id, name: "Sample Wall (placeholder)", countryCode: "PH", latitude: 9.5, longitude: 123, details: SiteDetails(waterTempMinC: 26, waterTempMaxC: 29))
        let plan = DivePlan(location: site.location(), startTime: Self.date("2027-03-01T01:00:00Z"))
        let outlook = PlanOutlook.make(for: plan, forecast: nil, registry: DiveSiteRegistry(sites: [site]), now: Self.date("2026-12-24T12:00:00Z"))
        #expect(outlook.waterTemperature == .usual(min: 26, max: 29))
    }

    @Test func onlyAlertsDuringTheDiveShow() {
        let morning = MarineAlert(id: "1", event: "Gale Warning", level: .warning, starts: Self.date("2026-12-24T18:00:00Z"), ends: Self.date("2026-12-24T21:00:00Z"))
        let evening = MarineAlert(id: "2", event: "Gale Warning", level: .warning, starts: Self.date("2026-12-25T04:00:00Z"))
        let outlook = PlanOutlook.make(for: Self.plan(), forecast: DivabilityTests.forecast(), alerts: [morning, evening], registry: Self.empty, now: Self.date("2026-12-24T12:00:00Z"))
        #expect(outlook.alerts == [morning])
        if case .ready(_, let score) = outlook.forecast { #expect(score.score == 15) } else { Issue.record("no forecast") }
    }

    @Test func planningIsPro() {
        #expect(ProFeature.allCases.contains(.divePlanning))
    }
}
