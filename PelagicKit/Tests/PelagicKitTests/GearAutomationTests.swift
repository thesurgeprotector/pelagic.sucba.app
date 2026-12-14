import Foundation
import Testing
@testable import PelagicKit

/// Gear automations (2026-12-14): default kit, weight suggestion and
/// calculator, usage stats, tank inspection and certification alerts.
struct GearAutomationTests {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    private func dive(_ date: Date, site: String = "", weight: Double? = nil, suit: ExposureSuit? = nil, water: WaterType = .salt, tank: TankMaterial? = nil, gear ids: [UUID] = [], bcd: String = "") -> DiveLog {
        var d = DiveLog(startTime: date)
        d.location.siteName = site
        d.gear.weightKilograms = weight
        d.gear.suit = suit
        d.gear.bcd = bcd
        d.gear.lockerItemIDs = ids
        d.environment.water = water
        if let tank { d.gas.tanks = [TankUse(tank: TankSpec(waterCapacityLiters: 11.1, material: tank))] }
        return d
    }

    // MARK: Settings

    @Test func settingsDefaultsAndLenientDecoding() throws {
        let fresh = GearAutomationSettings()
        #expect(fresh.kitMode == .lastDive)
        #expect(fresh.suggestsWeight && fresh.serviceReminders && fresh.tankAlerts && fresh.certificationAlerts && fresh.showsUsageStats)

        let json = Data(#"{"kitMode":"from_the_future","tankAlerts":false,"bodyWeightKilograms":80}"#.utf8)
        let read = try JSONDecoder().decode(GearAutomationSettings.self, from: json)
        #expect(read.kitMode == .lastDive)
        #expect(read.tankAlerts == false)
        #expect(read.bodyWeightKilograms == 80)
        #expect(read.serviceReminders)

        var settings = GearAutomationSettings(kitMode: .chosenKit, kits: [SavedKit(name: "Trip", gear: DiveGear(bcd: "Travel BCD"))])
        settings.activeKitID = settings.kits[0].id
        let round = try JSONDecoder().decode(GearAutomationSettings.self, from: JSONEncoder().encode(settings))
        #expect(round == settings)
    }

    @MainActor @Test func preferencesStoreKeepsGearSettings() {
        let defaults = UserDefaults(suiteName: "GearAutomationTests.\(UUID().uuidString)")!
        let store = PreferencesStore(defaults: defaults)
        #expect(store.gear == GearAutomationSettings())
        store.gear.kitMode = .perSite
        store.gear.bodyWeightKilograms = 70
        let again = PreferencesStore(defaults: defaults)
        #expect(again.gear.kitMode == .perSite)
        #expect(again.gear.bodyWeightKilograms == 70)
    }

    // MARK: Default kit

    @Test func offStartsWithNoGear() {
        let history = [dive(day(2026, 1, 1), bcd: "Jacket")]
        #expect(GearDefaults.startingGear(on: day(2026, 2, 1), history: history, settings: GearAutomationSettings(kitMode: .off)) == nil)
    }

    @Test func lastDiveSkipsDivesWithoutGearAndPrefersEarlier() {
        let withGear = dive(day(2026, 1, 1), bcd: "Jacket")
        let noGear = dive(day(2026, 1, 5))
        let later = dive(day(2026, 3, 1), bcd: "Wing")
        let start = GearDefaults.startingGear(on: day(2026, 2, 1), history: [withGear, noGear, later], settings: GearAutomationSettings())
        #expect(start?.gear.bcd == "Jacket")
        #expect(start?.source == .lastDive(withGear.id))
        // Logging before every dive: the most recent overall.
        let first = GearDefaults.startingGear(on: day(2025, 1, 1), history: [withGear, later], settings: GearAutomationSettings())
        #expect(first?.gear.bcd == "Wing")
    }

    @Test func deletedLockerItemsAreDropped() {
        let kept = GearLockerItem(kind: .bcd, name: "Jacket")
        let gone = UUID()
        let history = [dive(day(2026, 1, 1), gear: [kept.id, gone])]
        let start = GearDefaults.startingGear(on: day(2026, 2, 1), history: history, settings: GearAutomationSettings(), locker: [kept])
        #expect(start?.gear.lockerItemIDs == [kept.id])
    }

    @Test func chosenKitUntilItsEndThenLastDive() {
        let kit = SavedKit(name: "Bonaire trip", gear: DiveGear(weightKilograms: 4, bcd: "Travel BCD"))
        let settings = GearAutomationSettings(kitMode: .chosenKit, kits: [kit], activeKitID: kit.id, activeKitUntil: day(2026, 3, 10))
        let history = [dive(day(2026, 1, 1), bcd: "Home BCD")]
        let during = GearDefaults.startingGear(on: day(2026, 3, 10), history: history, settings: settings, calendar: calendar)
        #expect(during?.gear.bcd == "Travel BCD")
        #expect(during?.source == .kit(kit.id))
        let after = GearDefaults.startingGear(on: day(2026, 3, 11), history: history, settings: settings, calendar: calendar)
        #expect(after?.gear.bcd == "Home BCD")
        // A deleted kit falls back too.
        var deleted = settings
        deleted.kits = []
        #expect(GearDefaults.startingGear(on: day(2026, 3, 1), history: history, settings: deleted, calendar: calendar)?.gear.bcd == "Home BCD")
    }

    @Test func siteGearMatchesByIDThenName() {
        let siteID = UUID()
        var reef = dive(day(2026, 1, 1), site: "Blue Hole (placeholder)", bcd: "Wing")
        reef.location.siteID = siteID
        let other = dive(day(2026, 2, 1), site: "Sample Reef (placeholder)", bcd: "Jacket")
        let history = [reef, other]

        var byName = DiveLocation()
        byName.siteName = "  blue hole (PLACEHOLDER) "
        #expect(GearDefaults.siteGear(for: byName, before: day(2026, 3, 1), history: history)?.gear.bcd == "Wing")

        var byID = DiveLocation()
        byID.siteID = siteID
        byID.siteName = "Renamed"
        let match = GearDefaults.siteGear(for: byID, before: day(2026, 3, 1), history: history)
        #expect(match?.gear.bcd == "Wing")
        #expect(match?.source == .site(reef.id))

        #expect(GearDefaults.siteGear(for: DiveLocation(), before: .now, history: history) == nil)
        var unknown = DiveLocation()
        unknown.siteName = "Nowhere"
        #expect(GearDefaults.siteGear(for: unknown, before: .now, history: history) == nil)
        // The dive being edited doesn't match itself.
        #expect(GearDefaults.siteGear(for: byName, before: .now, history: [reef], excluding: reef.id) == nil)
    }

    @Test func applyingReplacesOnlyGear() {
        var draft = dive(day(2026, 1, 1), site: "Here")
        draft.title = "Mine"
        let result = GearDefaults.applying(.init(gear: DiveGear(bcd: "Wing"), source: .kit(UUID())), to: draft)
        #expect(result.gear.bcd == "Wing")
        #expect(result.title == "Mine" && result.location.siteName == "Here")
        #expect(GearDefaults.applying(nil, to: draft) == draft)
        #expect(DiveGear().isEmpty)
        #expect(!DiveGear(weightKilograms: 0).isEmpty)
    }

    // MARK: Weight

    @Test func waterCorrectionIsDensityTimesDisplacedMass() {
        // (1000 - 1025) / 1000 × (75 + 20) = -2.375 kg
        #expect(abs(WeightCalculator.waterCorrection(from: .salt, to: .fresh, bodyWeightKilograms: nil) + 2.375) < 1e-9)
        #expect(abs(WeightCalculator.waterCorrection(from: .fresh, to: .salt, bodyWeightKilograms: 80) - 2.5) < 1e-9)
        #expect(WeightCalculator.waterCorrection(from: .salt, to: .salt, bodyWeightKilograms: 80) == 0)
    }

    @Test func suggestionPrefersSameSetupThenAdjustsForWater() {
        let wet5 = ExposureSuit(kind: .wetsuit, thicknessMillimeters: 5)
        let salt = dive(day(2026, 1, 1), weight: 6, suit: wet5, water: .salt, tank: .aluminum)
        let fresh = dive(day(2026, 2, 1), weight: 4, suit: wet5, water: .fresh, tank: .aluminum)
        let other = dive(day(2026, 3, 1), weight: 9, suit: ExposureSuit(kind: .drysuit), water: .salt, tank: .aluminum)

        let setup = WeightCalculator.Setup(suit: ExposureSuit(kind: .wetsuit, thicknessMillimeters: 5.5), water: .salt, tankMaterial: .aluminum)
        let same = WeightCalculator.suggestion(for: setup, history: [salt, fresh, other], bodyWeightKilograms: 80)
        #expect(same == .init(kilograms: 6, basis: .sameSetup(diveID: salt.id, date: salt.startTime)))

        let adjusted = WeightCalculator.suggestion(for: setup, history: [fresh, other], bodyWeightKilograms: 80)
        // 4 kg + 2.5 kg for salt, rounded to 0.5.
        #expect(adjusted?.kilograms == 6.5)
        if case .waterAdjusted(let id, _, let from, let by) = adjusted?.basis {
            #expect(id == fresh.id && from == .fresh && abs(by - 2.5) < 1e-9)
        } else {
            Issue.record("expected a water-adjusted suggestion")
        }

        // A steel tank doesn't match aluminum dives: falls back to the estimate.
        var steel = setup
        steel.tankMaterial = .steel
        #expect(WeightCalculator.suggestion(for: steel, history: [salt, fresh], bodyWeightKilograms: 80)?.basis == .estimated)
        #expect(WeightCalculator.suggestion(for: steel, history: [salt], bodyWeightKilograms: 80, estimateWithoutHistory: false) == nil)
    }

    @Test func estimateFollowsRulesOfThumb() {
        // 7 mm wetsuit: 10 % of 80 kg = 8; aluminum +1.5; salt.
        let warm = WeightCalculator.estimate(for: .init(suit: ExposureSuit(kind: .wetsuit, thicknessMillimeters: 7), water: .salt, tankMaterial: .aluminum), bodyWeightKilograms: 80)
        #expect(warm.lines.map(\.item) == [.suit, .tank])
        #expect(warm.totalKilograms == 9.5)
        // 3 mm in fresh water with steel doubles: 4 - 2 - 2.5 = -0.5 → 0.
        let fresh = WeightCalculator.estimate(for: .init(suit: ExposureSuit(kind: .wetsuit, thicknessMillimeters: 3), water: .fresh, tankMaterial: .steel, isDoubles: true), bodyWeightKilograms: 80)
        #expect(fresh.lines.map(\.item) == [.suit, .tank, .water])
        #expect(fresh.totalKilograms == 0)
        // 4 mm sits between 3 and 5 mm.
        #expect(abs(WeightCalculator.suitShare(ExposureSuit(kind: .wetsuit, thicknessMillimeters: 4)) - 0.065) < 1e-9)
        #expect(WeightCalculator.suitShare(nil) == 0)
        #expect(WeightCalculator.suitShare(ExposureSuit(kind: .drysuit)) == 0.10)
        #expect(WeightCalculator.rounded(3.26) == 3.5)
        #expect(WeightCalculator.rounded(3.24) == 3)
    }

    // MARK: Usage

    @Test func usageStatsCountKitDives() {
        let firstStage = GearLockerItem(kind: .regulator, name: "First stage")
        var second = GearLockerItem(kind: .regulator, name: "Second stage")
        second.specs.attachedToID = firstStage.id
        var a = dive(day(2025, 12, 30), site: "Reef A", gear: [firstStage.id])
        a.details.durationSeconds = 3000
        a.details.maxDepthMeters = 18
        var b = dive(day(2026, 1, 2), site: "reef a", gear: [firstStage.id])
        b.details.durationSeconds = 2400
        b.details.maxDepthMeters = 30
        let c = dive(day(2026, 1, 3), site: "Elsewhere")
        let stats = GearUsage.stats(for: second, dives: [a, b, c], locker: [firstStage, second], now: day(2026, 6, 1), calendar: calendar)
        #expect(stats.dives == 2)
        #expect(stats.totalSeconds == 5400)
        #expect(stats.averageSeconds == 2700)
        #expect(stats.deepestMeters == 30)
        #expect(stats.firstUsed == a.startTime && stats.lastUsed == b.startTime)
        #expect(stats.divesThisYear == 1)
        #expect(stats.sites == 1)
        #expect(GearUsage.stats(for: GearLockerItem(kind: .mask, name: "Unused"), dives: [a], locker: []) == .unused)
    }

    // MARK: Tanks

    @Test func tankTasksCarryRolesAndOldTitlesResolve() throws {
        let tasks = GearMaintenance.suggestedTasks(for: .tank)
        #expect(tasks.map(\.role) == [.visualInspection, .hydroTest])
        let old = MaintenanceTask(title: "Hydrostatic test", intervalMonths: 60)
        #expect(old.role == nil && old.resolvedRole == .hydroTest)
        // Older payloads without a role, and unknown roles, still read.
        let json = Data(#"{"id":"\#(UUID().uuidString)","title":"Visual inspection","intervalMonths":12,"role":"future"}"#.utf8)
        let read = try JSONDecoder().decode(MaintenanceTask.self, from: json)
        #expect(read.role == nil && read.resolvedRole == .visualInspection)
        let round = try JSONDecoder().decode(MaintenanceTask.self, from: JSONEncoder().encode(tasks[1]))
        #expect(round == tasks[1])
    }

    @Test func tankStatusesAndOutOfDateOnADive() {
        var tasks = GearMaintenance.suggestedTasks(for: .tank)
        tasks[0].lastDone = day(2025, 1, 1)   // visual due 2026-01-01
        tasks[1].lastDone = day(2024, 1, 1)   // hydro due 2029-01-01
        let tank = GearLockerItem(kind: .tank, name: "AL80 #7", addedAt: day(2023, 1, 1), maintenance: tasks)
        let statuses = TankInspections.statuses(for: tank, now: day(2026, 2, 1), calendar: calendar)
        #expect(statuses.map(\.role) == [.visualInspection, .hydroTest])
        #expect(statuses.map(\.state) == [.due, .ok])

        let bare = GearLockerItem(kind: .tank, name: "No tasks")
        #expect(TankInspections.statuses(for: bare).allSatisfy { $0.state == nil })

        let onDive = dive(day(2026, 2, 1), gear: [tank.id])
        #expect(TankInspections.outOfDate(on: onDive, locker: [tank], calendar: calendar).map(\.role) == [.visualInspection])
        let before = dive(day(2025, 6, 1), gear: [tank.id])
        #expect(TankInspections.outOfDate(on: before, locker: [tank], calendar: calendar).isEmpty)
    }

    @Test func alertSettingsFilterRemindersAndNotifications() {
        var tankTasks = GearMaintenance.suggestedTasks(for: .tank)
        tankTasks[0].lastDone = day(2024, 1, 1)
        let tank = GearLockerItem(kind: .tank, name: "Tank", addedAt: day(2024, 1, 1), maintenance: tankTasks)
        let reg = GearLockerItem(kind: .regulator, name: "Reg", addedAt: day(2024, 1, 1), maintenance: GearMaintenance.suggestedTasks(for: .regulator))
        let now = day(2026, 2, 1)
        let all = GearAlerts.reminders(items: [tank, reg], dives: [], settings: GearAutomationSettings(), now: now)
        #expect(all.count == 2)
        let noTanks = GearAlerts.reminders(items: [tank, reg], dives: [], settings: GearAutomationSettings(tankAlerts: false), now: now)
        #expect(noTanks.map(\.item.name) == ["Reg"])
        let noService = GearAlerts.reminders(items: [tank, reg], dives: [], settings: GearAutomationSettings(serviceReminders: false), now: now)
        #expect(noService.map(\.item.name) == ["Tank"])

        let upcoming = GearAlerts.upcomingDates(items: [tank], settings: GearAutomationSettings(tankAlerts: false), now: now)
        #expect(upcoming.isEmpty)
        #expect(GearAlerts.upcomingDates(items: [tank], settings: GearAutomationSettings(), now: now).count == 1)
    }

    // MARK: Certifications

    @Test func certificationExpiry() throws {
        let course = TrainingCourse(agency: .other, agencyName: "Sample agency (placeholder)", name: "First aid (placeholder)")
        let expired = Certification(course: course, expiresOn: day(2026, 1, 15))
        let soon = Certification(course: course, expiresOn: day(2026, 3, 1))
        let later = Certification(course: course, expiresOn: day(2027, 1, 1))
        let never = Certification(course: course)
        let now = day(2026, 2, 1)
        #expect(CertificationExpiry.state(of: never, now: now) == nil)
        #expect(CertificationExpiry.state(of: later, now: now, calendar: calendar) == .ok)
        let alerts = CertificationExpiry.alerts(for: [later, soon, never, expired], now: now, calendar: calendar)
        #expect(alerts.map(\.id) == [expired.id, soon.id])
        #expect(alerts.map(\.state) == [.due, .dueSoon])
        // Dropped 60 days after it ends.
        #expect(CertificationExpiry.alerts(for: [expired], now: day(2026, 3, 20), calendar: calendar).isEmpty)
        #expect(GearAlerts.certifications([expired], settings: GearAutomationSettings(certificationAlerts: false), now: now).isEmpty)

        // Cards saved before expiry existed still read.
        let old = Data(#"{"id":"\#(UUID().uuidString)","course":{"agency":"padi","name":"Open Water Diver"},"number":"1"}"#.utf8)
        #expect(try JSONDecoder().decode(Certification.self, from: old).expiresOn == nil)
    }

    @Test func everyKindHasOptionalReminders() {
        for kind in GearKind.allCases {
            let tasks = GearMaintenance.optionalTasks(for: kind)
            #expect(!tasks.isEmpty, "\(kind)")
            #expect(tasks.allSatisfy { $0.intervalMonths != nil || $0.intervalDives != nil })
        }
    }
}
