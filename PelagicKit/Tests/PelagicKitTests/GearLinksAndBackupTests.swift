import Foundation
import Testing
@testable import PelagicKit

/// Regulator parts, adding gear to dives, shops and the backup file
/// (Serge, 2026-12-10).
struct GearLinksAndBackupTests {
    private func dive(_ day: Int, gear: DiveGear = DiveGear(), operatorName: String = "") -> DiveLog {
        var log = DiveLog(startTime: Date(timeIntervalSince1970: Double(day) * 86_400))
        log.gear = gear
        log.location.operatorName = operatorName
        return log
    }

    private func regulator(_ name: String, _ part: RegulatorPart?, attachedTo: UUID? = nil) -> GearLockerItem {
        var item = GearLockerItem(kind: .regulator, name: name)
        item.specs.regulatorPart = part
        item.specs.attachedToID = attachedTo
        return item
    }

    // MARK: Regulator parts

    @Test func onlyFirstStagesAndSetsMeetTheValve() {
        #expect(regulator("A", .firstStage).meetsTheValve)
        #expect(regulator("B", .set).meetsTheValve)
        #expect(regulator("C", nil).meetsTheValve)
        #expect(!regulator("D", .secondStage).meetsTheValve)
        #expect(!regulator("E", .octopus).meetsTheValve)
        #expect(!GearLockerItem(kind: .computer, name: "F").meetsTheValve)
    }

    @Test func secondsAndOctosAttachToFirstStagesAndSets() {
        let first = regulator("First", .firstStage)
        let set = regulator("Set", .set)
        let octo = regulator("Octo", .octopus, attachedTo: first.id)
        let second = regulator("Second", .secondStage)
        let locker = [first, set, octo, second]
        #expect(GearLockerItem.attachTargets(for: second, in: locker).map(\.name) == ["First", "Set"])
        #expect(GearLockerItem.attached(to: first, in: locker).map(\.name) == ["Octo"])
        #expect(RegulatorPart.octopus.attaches && RegulatorPart.secondStage.attaches && !RegulatorPart.set.attaches)
    }

    @Test func aCatalogFirstStageWithNoPartSetCanStillBeAttachedTo() throws {
        let model = try #require(GearCatalog.bundled.items.first { $0.kind == .regulator && $0.category == .firstStage })
        var first = GearLockerItem(kind: .regulator, name: "Old first stage")
        first.catalogItemID = model.id
        #expect(first.specs.regulatorPart == nil)
        #expect(first.resolvedRegulatorPart == .firstStage)
        let second = regulator("Second", .secondStage)
        #expect(GearLockerItem.attachTargets(for: second, in: [first, second]).map(\.name) == ["Old first stage"])
    }

    @Test func attachedGearCountsItsFirstStagesDives() {
        let first = regulator("First", .firstStage)
        let octo = regulator("Octo", .octopus, attachedTo: first.id)
        let dives = [
            dive(1, gear: DiveGear(lockerItemIDs: [first.id])),
            dive(2, gear: DiveGear(lockerItemIDs: [first.id, octo.id])),
            dive(3, gear: DiveGear(lockerItemIDs: [octo.id])),
        ]
        let counts = GearLockerItem.diveCounts(in: dives, locker: [first, octo])
        #expect(counts[first.id] == 2)
        #expect(counts[octo.id] == 3)
        var octoWithService = octo
        octoWithService.addedAt = Date(timeIntervalSince1970: 0)
        let task = MaintenanceTask(title: "Service", intervalDives: 3)
        octoWithService.maintenance = [task]
        #expect(GearMaintenance.status(of: task, on: octoWithService, dives: dives, locker: [first]).divesLeft == 0)
    }

    @Test func pickingASecondStageClearsTheValveEnd() {
        let second = GearCatalogItem(kind: .regulator, manufacturer: "Maker (placeholder)", model: "S2", category: .secondStage, isPlaceholder: true)
        var item = GearLockerItem(kind: .regulator, name: "")
        item.specs.valveConnection = .din
        item.specs.hasAdaptor = true
        item.specs.airIntegration = true
        let filled = GearCatalogAutofill.apply(second, to: item, catalog: GearCatalog(items: [second]))
        #expect(filled.specs.regulatorPart == .secondStage)
        #expect(filled.specs.valveConnection == nil && !filled.specs.hasAdaptor && !filled.specs.airIntegration)
    }

    // MARK: Add gear to dives

    @Test func addingGearToADiveLinksItAndFillsTheRightField() {
        let computer = GearLockerItem(kind: .computer, name: "Backup computer")
        let bcd = GearLockerItem(kind: .bcd, name: "Wing")
        let fins = GearLockerItem(kind: .fins, name: "Jets")
        var log = dive(1, gear: DiveGear(bcd: "Rental BCD", computers: ["Main"]))
        for item in [computer, bcd, fins, computer] { log = DiveGearLinking.adding(item, to: log) }
        #expect(log.gear.lockerItemIDs == [computer.id, bcd.id, fins.id])
        #expect(log.gear.computers == ["Main", "Backup computer"])
        #expect(log.gear.bcd == "Rental BCD")
        let empty = DiveGearLinking.adding(bcd, to: dive(2))
        #expect(empty.gear.bcd == "Wing")
        #expect(DiveGearLinking.dives(with: fins, in: [log, empty]) == [log.id])
    }

    @Test func changingTheDiveSelectionLinksAndUnlinks() {
        let fins = GearLockerItem(kind: .fins, name: "Jets")
        let linked = DiveGearLinking.adding(fins, to: dive(1))
        let other = dive(2)
        let untouched = dive(3)
        let changed = DiveGearLinking.changes(for: fins, from: [linked.id], to: [other.id], in: [linked, other, untouched])
        #expect(changed.count == 2)
        #expect(changed.first { $0.id == linked.id }?.gear.lockerItemIDs.isEmpty == true)
        #expect(changed.first { $0.id == other.id }?.gear.lockerItemIDs == [fins.id])
        #expect(!changed.contains { $0.id == untouched.id })
    }

    // MARK: Shops

    @Test func shopsMergeByNameAndPlace() {
        let pin = Coordinate(latitude: 25.0, longitude: -80.0)
        var shops = DiveShops.adding(DiveShop(name: " Reef Shop (placeholder) "), to: [])
        shops = DiveShops.adding(DiveShop(name: "reef shop (placeholder)", address: "1 Main St (placeholder)", coordinate: pin), to: shops)
        #expect(shops.count == 1)
        #expect(shops[0].name == "Reef Shop (placeholder)")
        #expect(shops[0].coordinate == pin && shops[0].address == "1 Main St (placeholder)")
        // Same name far away is another branch.
        shops = DiveShops.adding(DiveShop(name: "Reef Shop (placeholder)", coordinate: Coordinate(latitude: 10, longitude: 120)), to: shops)
        #expect(shops.count == 2)
        #expect(DiveShops.adding(DiveShop(name: "  "), to: shops).count == 2)
    }

    @Test func renamingAShopRenamesItOnItsDives() {
        let dives = [dive(1, operatorName: "Boat Co (placeholder)"), dive(2, operatorName: " boat co (placeholder) "), dive(3, operatorName: "Other Shop (placeholder)")]
        let changed = DiveShops.renaming("Boat Co (placeholder)", to: "Boat Company (placeholder)", in: dives)
        #expect(changed.count == 2)
        #expect(changed.allSatisfy { $0.location.operatorName == "Boat Company (placeholder)" })
        #expect(DiveShops.renaming("Boat Co (placeholder)", to: "  ", in: dives).isEmpty)
    }

    @Test func operatorsAndPurchasePlacesAreCollected() {
        var mask = GearLockerItem(kind: .mask, name: "Mask")
        mask.specs.purchasedFrom = DiveShop(name: "Gear Store (placeholder)")
        let dives = [dive(2, operatorName: "Boat Co (placeholder)"), dive(1, operatorName: " boat co (placeholder) "), dive(3)]
        let shops = DiveShops.collecting(from: dives, locker: [mask], into: [])
        #expect(shops.map(\.name) == ["Gear Store (placeholder)", "boat co (placeholder)"])
        #expect(DiveShops.matching("gear", in: shops).map(\.name) == ["Gear Store (placeholder)"])
    }

    @Test func shopFieldsRoundTripAndOldProfilesLoad() throws {
        var specs = GearSpecs()
        specs.purchasedFrom = DiveShop(name: "Shop (placeholder)", coordinate: Coordinate(latitude: 1, longitude: 2))
        specs.regulatorPart = .octopus
        specs.attachedToID = UUID()
        #expect(try JSONDecoder().decode(GearSpecs.self, from: JSONEncoder().encode(specs)) == specs)
        let old = try JSONDecoder().decode(DiverProfile.self, from: Data(#"{"name":"A","hasPhoto":false,"certifications":[]}"#.utf8))
        #expect(old.shops.isEmpty)
    }

    // MARK: Backup

    @Test func backupRoundTripsAndPlansARestore() throws {
        var profile = DiverProfile(name: "Diver (placeholder)", tagline: "Placeholder")
        profile.shops = [DiveShop(name: "Shop (placeholder)")]
        let a = dive(1, operatorName: "Op (placeholder)"), b = dive(2)
        // Whole-second dates: the file keeps times as seconds since 1970, which
        // can drift by a fraction of a microsecond on a default "now".
        let gear = [GearLockerItem(kind: .fins, name: "Fins", addedAt: Date(timeIntervalSince1970: 2_000_000))]
        let backup = Backup(exportedAt: Date(timeIntervalSince1970: 1_000_000), profile: profile, profilePhoto: Data([1, 2, 3]), dives: [a, b], gear: gear)
        let read = try Backup.decode(try backup.encoded())
        #expect(read == backup)
        let plan = read.plan(existingDives: [a], existingGear: [])
        #expect(plan == Backup.Plan(newDives: 1, updatedDives: 1, newGear: 1, updatedGear: 0))
        #expect(Backup.fileName(appName: "App", date: Date(timeIntervalSince1970: 0)) == "App Backup 1970-01-01.json")
    }

    @Test func backupCarriesPlansAndOlderBackupsHaveNone() throws {
        let plan = DivePlan(startTime: Date(timeIntervalSince1970: 1_800_000_000), createdAt: Date(timeIntervalSince1970: 1_790_000_000))
        let backup = Backup(profile: DiverProfile(), dives: [], gear: [], plans: [plan])
        #expect(try Backup.decode(try backup.encoded()).plans == [plan])
        #expect(try Backup.decode(try Backup(profile: DiverProfile(), dives: [], gear: []).encoded()).plans == nil)
    }

    @Test func backupRefusesOtherFilesAndNewerVersions() {
        #expect(throws: Backup.ReadError.unreadable) { try Backup.decode(Data("not json".utf8)) }
        #expect(throws: Backup.ReadError.newerVersion(99)) { try Backup.decode(Data(#"{"version":99}"#.utf8)) }
    }

    @Test func restoringOntoANewDeviceTakesTheWholeProfile() {
        let card = Certification(course: TrainingCourse(agency: .padi, name: "Open Water Diver"))
        let saved = DiverProfile(name: "Diver (placeholder)", certifications: [card], shops: [DiveShop(name: "Shop (placeholder)")])
        let backup = Backup(profile: saved, dives: [], gear: [])
        #expect(backup.mergedProfile(into: DiverProfile()) == saved)
        let here = DiverProfile(name: "Other name (placeholder)")
        let merged = backup.mergedProfile(into: here)
        #expect(merged.name == "Other name (placeholder)")
        #expect(merged.certifications == [card] && merged.shops.map(\.name) == ["Shop (placeholder)"])
    }
}
