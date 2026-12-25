import Foundation
import Testing
@testable import PelagicKit

struct DiveScheduleTests {
    static let start = DivePlanTests.date("2026-12-24T19:00:00Z")
    static let aluminum = TankSpec(waterCapacityLiters: 11.1)

    /// A plan with depths only: no tank size, so nothing but nitrogen limits it.
    static func plan(max: Double?, average: Double? = nil, minutes: Double? = nil, mix: GasMix = .air) -> DivePlan {
        DivePlan(startTime: start, maxDepthMeters: max, averageDepthMeters: average, durationSeconds: minutes.map { $0 * 60 }, tank: TankUse(mix: mix))
    }

    static func log(hoursBefore: Double, max: Double? = 18, minutes: Double? = 40, mix: GasMix = .air) -> DiveLog {
        var dive = DiveLog(startTime: start.addingTimeInterval(-hoursBefore * 3_600), details: DiveDetails(durationSeconds: minutes.map { $0 * 60 }, maxDepthMeters: max))
        dive.gas.tanks = [TankUse(mix: mix)]
        return dive
    }

    @Test func theDiveTimeComesFromBothDepths() throws {
        let stage = try #require(DiveSchedule.make(for: Self.plan(max: 30, average: 18)).stages.first)
        #expect(stage.noStopMinutesAtMaxDepth == 12)
        #expect(stage.noStopMinutes == 36)
        #expect(stage.durationSeconds == 1_920) // 32 min: 90%
        #expect(stage.isAutomatic && stage.limitedBy == .noStop && stage.problems.isEmpty)
        #expect(stage.surfaceIntervalSeconds == nil)
        #expect(abs(try #require(stage.ppO2) - 0.84) < 1e-9)
        #expect(stage.equivalentAirDepthMeters == nil)
    }

    @Test func gasCanBeTheShorterLimit() throws {
        var plan = Self.plan(max: 18, average: 11)
        plan.tank = TankUse(tank: Self.aluminum, mix: .air, startPressureBar: 200)
        let stage = try #require(DiveSchedule.make(for: plan, usualRMV: 18).stages.first)
        let gas = try #require(stage.gas)
        #expect(stage.limitedBy == .gas)
        #expect(try #require(stage.durationSeconds) == (gas.longestDurationSeconds / 60).rounded(.down) * 60)
        #expect(gas.isEnough && stage.problems.isEmpty)
        plan.rmvLitersPerMinute = 12 // a typed rate wins over the logbook's
        #expect(try #require(DiveSchedule.make(for: plan, usualRMV: 18).stages[0].durationSeconds) > stage.durationSeconds!)
    }

    @Test func withoutADepthOrAnyLimitThereIsNoTime() {
        let blank = DiveSchedule.make(for: Self.plan(max: nil)).stages[0]
        #expect(blank.durationSeconds == nil && !blank.hasNoLimit && blank.problems.isEmpty)
        let shallow = DiveSchedule.make(for: Self.plan(max: 5)).stages[0]
        #expect(shallow.durationSeconds == nil && shallow.hasNoLimit)
    }

    @Test func aTypedTimeIsKeptAndChecked() {
        let fine = DiveSchedule.make(for: Self.plan(max: 18, minutes: 43)).stages[0]
        #expect(!fine.isAutomatic && fine.durationSeconds == 43 * 60 && fine.problems.isEmpty)
        let long = DiveSchedule.make(for: Self.plan(max: 18, minutes: 44)).stages[0]
        #expect(long.problems == [.pastNoStopLimit])
        #expect(long.neededSurfaceIntervalSeconds == nil) // no earlier dive to wait for
    }

    /// Said whether the time is worked out or typed, and never at the limit
    /// itself. No time is offered past it.
    @Test func aDepthPastTheGasLimitIsReported() throws {
        let past = DiveSchedule.make(for: Self.plan(max: 30, mix: .nitrox(36))).stages[0]
        let limit = try #require(past.exceededGasLimitMeters)
        let expected: Double = (1.4 / 0.36 - 1) * 10
        #expect(abs(limit - expected) < 1e-9)
        #expect(past.durationSeconds == nil)
        #expect(DiveSchedule.make(for: Self.plan(max: 30, minutes: 10, mix: .nitrox(36))).stages[0].exceededGasLimitMeters != nil)
        #expect(DiveSchedule.make(for: Self.plan(max: 28.9, mix: .nitrox(36))).stages[0].exceededGasLimitMeters == nil)
        #expect(DiveSchedule.make(for: Self.plan(max: 30)).stages[0].exceededGasLimitMeters == nil)
        #expect(DiveSchedule.make(for: SampleForecast.tooDeepPlan()).stages.allSatisfy { $0.exceededGasLimitMeters != nil })
    }

    @Test func gasAndDepthLimitsAreFlagged() {
        #expect(DiveSchedule.make(for: Self.plan(max: 36, mix: .nitrox(32))).stages[0].problems == [.tooDeepForGas(limitMeters: (1.4 / 0.32 - 1) * 10)])
        #expect(DiveSchedule.make(for: Self.plan(max: 36, mix: .nitrox(32))).stages[0].durationSeconds == nil)
        #expect(DiveSchedule.make(for: Self.plan(max: 45)).stages[0].problems == [.pastRecreationalDepth])
        #expect(DiveSchedule.make(for: Self.plan(max: 40)).stages[0].problems.isEmpty)
        #expect(DiveSchedule.make(for: Self.plan(max: 30, mix: GasMix(oxygen: 0.21, helium: 0.35))).stages[0].problems == [.helium])
        var plan = Self.plan(max: 18, minutes: 40)
        plan.tank = TankUse(tank: Self.aluminum, startPressureBar: 100)
        #expect(DiveSchedule.make(for: plan, usualRMV: 20).stages[0].problems == [.notEnoughGas])
    }

    // MARK: Several dives

    @Test func laterDivesAreShorterAndABreakHelps() throws {
        var plan = Self.plan(max: 18, minutes: 40)
        plan.addDive()
        #expect(plan.moreDives[0].maxDepthMeters == 18 && plan.moreDives[0].durationSeconds == nil)
        plan.moreDives[0].surfaceIntervalSeconds = 30 * 60
        let short = DiveSchedule.make(for: plan).stages
        #expect(short.map(\.noStopMinutes) == [43, 30])
        #expect(short[1].start == Self.start.addingTimeInterval(70 * 60))
        #expect(short[1].surfaceIntervalSeconds == 1_800)
        plan.moreDives[0].surfaceIntervalSeconds = 60 * 60
        #expect(DiveSchedule.make(for: plan).stages[1].noStopMinutes == 39)
    }

    @Test func aTypedTimeSaysHowLongToWait() throws {
        var plan = Self.plan(max: 18, minutes: 40)
        plan.addDive()
        plan.moreDives[0].surfaceIntervalSeconds = 30 * 60
        plan.moreDives[0].durationSeconds = 39 * 60
        let stage = DiveSchedule.make(for: plan).stages[1]
        #expect(stage.problems == [.pastNoStopLimit])
        let wait = try #require(stage.neededSurfaceIntervalSeconds)
        #expect(wait > 30 * 60 && wait <= 60 * 60)
        plan.moreDives[0].surfaceIntervalSeconds = wait
        #expect(DiveSchedule.make(for: plan).stages[1].problems.isEmpty)
        plan.moreDives[0].durationSeconds = 60 * 60 // longer than a rested diver may stay
        #expect(DiveSchedule.make(for: plan).stages[1].neededSurfaceIntervalSeconds == nil)
    }

    @Test func anUnknownDiveMakesLaterOnesUnknown() {
        var plan = Self.plan(max: nil)
        plan.moreDives = [PlannedDive(maxDepthMeters: 12)]
        let stages = DiveSchedule.make(for: plan).stages
        #expect(stages[1].problems == [.earlierDiveUnknown])
        #expect(stages[1].noStopMinutes == nil && !stages[1].hasNoLimit && stages[1].durationSeconds == nil)
    }

    @Test func eachDiveHasItsOwnGas() {
        var plan = Self.plan(max: 30)
        plan.moreDives = [PlannedDive(surfaceIntervalSeconds: 86_400, maxDepthMeters: 30, tank: TankUse(mix: .nitrox(32)))]
        #expect(DiveSchedule.make(for: plan).stages.map(\.noStopMinutes) == [12, 19])
    }

    // MARK: Dives before the plan

    @Test func loggedDivesCountForTwoDays() {
        let plan = Self.plan(max: 18)
        func limit(_ history: [DiveLog]) -> Int? { DiveSchedule.make(for: plan, history: history).stages[0].noStopMinutes }
        #expect(limit([Self.log(hoursBefore: 1 + 40.0 / 60)]) == 39)
        #expect(limit([Self.log(hoursBefore: 49)]) == 43)
        #expect(limit([Self.log(hoursBefore: -5)]) == 43) // after the plan
        let stage = DiveSchedule.make(for: plan, history: [Self.log(hoursBefore: 1 + 40.0 / 60)]).stages[0]
        #expect(abs((stage.surfaceIntervalSeconds ?? 0) - 3_600) < 1)
    }

    @Test func divesThatCantBeCountedAreReported() {
        let history = [Self.log(hoursBefore: 5, max: nil), Self.log(hoursBefore: 4, minutes: nil), Self.log(hoursBefore: 3, mix: GasMix(oxygen: 0.21, helium: 0.35)), Self.log(hoursBefore: 60, max: nil)]
        #expect(DiveSchedule.make(for: Self.plan(max: 18), history: history).uncountedDives == 3)
    }

    @Test func anotherPlanThatDayCounts() {
        var morning = Self.plan(max: 18, minutes: 40)
        morning.startTime = Self.start.addingTimeInterval(-100 * 60)
        let plan = Self.plan(max: 18)
        #expect(DiveSchedule.make(for: plan, otherPlans: [morning, plan]).stages[0].noStopMinutes == 39)
        morning.maxDepthMeters = nil
        let schedule = DiveSchedule.make(for: plan, otherPlans: [morning])
        #expect(schedule.uncountedDives == 1 && schedule.stages[0].noStopMinutes == 43)
        // Once logged, the log counts instead of the plan.
        morning.loggedDiveID = UUID()
        #expect(DiveSchedule.make(for: plan, otherPlans: [morning]).uncountedDives == 0)
    }

    @Test func aLoggedDiveOfThePlanReplacesWhatWasPlanned() {
        var plan = Self.plan(max: 30)
        plan.moreDives = [PlannedDive(maxDepthMeters: 18)]
        let log = Self.log(hoursBefore: 0) // 18 m, 40 min
        plan.setLogged(log.id, for: plan.id)
        #expect(!plan.isLogged)
        let stages = DiveSchedule.make(for: plan, history: [log]).stages
        #expect(stages[0].isLogged && stages[0].durationSeconds == 2_400 && stages[0].dive.maxDepthMeters == 18)
        #expect(stages[1].noStopMinutes == 39 && stages[1].start == Self.start.addingTimeInterval(100 * 60))
        plan.setLogged(UUID(), for: plan.moreDives[0].id)
        #expect(plan.isLogged)
    }
}
