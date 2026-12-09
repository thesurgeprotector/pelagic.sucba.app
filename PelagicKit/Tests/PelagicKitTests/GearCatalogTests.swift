import Foundation
import Testing
@testable import PelagicKit

struct GearCatalogTests {
    private let sample = GearCatalog(items: [
        GearCatalogItem(kind: .computer, manufacturer: "Maker A (placeholder)", model: "Reef 2", aliases: ["REEF II"], connection: .ble, warrantyMonths: 24, sources: [URL(string: "https://example.com/warranty")!], isPlaceholder: true),
        GearCatalogItem(kind: .computer, manufacturer: "Maker A (placeholder)", model: "Reef 2 Pro", connection: .ble, isPlaceholder: true),
        GearCatalogItem(kind: .computer, manufacturer: "Maker B (placeholder)", model: "Reef", formFactor: .watch, connection: .file, serviceTitle: "Battery and seal check", serviceIntervalMonths: 18, serviceIntervalDives: 150, sources: [URL(string: "https://example.com/service")!], isPlaceholder: true),
        GearCatalogItem(kind: .computer, manufacturer: "Maker C (placeholder)", model: "Reef", isPlaceholder: true),
        GearCatalogItem(kind: .regulator, manufacturer: "Maker A (placeholder)", model: "Reg 1", isPlaceholder: true),
    ])

    // MARK: Ids

    @Test func idsAreUUIDv5LikeTheScript() {
        // Same value as Python: uuid.uuid5(UUID("6f1d3c2e-8b4a-5e9f-a1c7-3d2b0e4f5a61"), "computer|shearwater|peregrine tx")
        #expect(GearCatalog.id(kind: .computer, manufacturer: "Shearwater", model: "Peregrine TX") == UUID(uuidString: "73e987c6-e522-5be4-bba5-ccdb73c7db08"))
    }

    @Test func idsIgnoreCase() {
        #expect(GearCatalog.id(kind: .computer, manufacturer: "SHEARWATER", model: "peregrine tx") == GearCatalog.id(kind: .computer, manufacturer: "Shearwater", model: "Peregrine TX"))
        #expect(GearCatalog.id(kind: .computer, manufacturer: "Shearwater", model: "Perdix") != GearCatalog.id(kind: .regulator, manufacturer: "Shearwater", model: "Perdix"))
    }

    // MARK: Bundled data

    @Test func bundledCatalogLoads() throws {
        let catalog = try GearCatalog.loadBundled()
        #expect(catalog.items(of: .computer).count >= 100)
        #expect(catalog.items.allSatisfy { !$0.isPlaceholder })
    }

    @Test func bundledIdsMatchTheirNames() throws {
        let catalog = try GearCatalog.loadBundled()
        for item in catalog.items {
            #expect(item.id == GearCatalog.id(kind: item.kind, manufacturer: item.manufacturer, model: item.model), "\(item.displayName)")
        }
        #expect(Set(catalog.items.map(\.id)).count == catalog.items.count)
    }

    @Test func bundledValuesHaveSources() throws {
        let catalog = try GearCatalog.loadBundled()
        for item in catalog.items where item.warranty != nil || item.serviceTask != nil {
            #expect(!item.sources.isEmpty, "\(item.displayName) has a warranty or service value without a source")
            #expect(item.verifiedOn != nil, "\(item.displayName)")
        }
        // Photos only with a credit and licence.
        for item in catalog.items {
            if let photo = item.photo { #expect(!photo.credit.isEmpty && !photo.license.isEmpty) }
        }
    }

    @Test func bundledHasSergesComputer() throws {
        let catalog = try GearCatalog.loadBundled()
        let peregrine = try #require(catalog.match("Shearwater Peregrine TX"))
        #expect(peregrine.connection == .ble)
        #expect(peregrine.warranty == .months(24))
        // Garmin has no direct download protocol: file import only.
        #expect(catalog.match("Garmin Descent Mk3i")?.connection == .file)
    }

    // MARK: Decoding

    @Test func decodingIsLenient() throws {
        let json = #"""
        {"version": 2, "items": [
          {"id": "11111111-1111-1111-1111-111111111111", "kind": "computer", "manufacturer": "Maker (placeholder)", "model": "X",
           "formFactor": "implant", "connection": "telepathy", "newField": 1}
        ]}
        """#
        let catalog = try GearCatalog.decode(Data(json.utf8))
        let item = try #require(catalog.items.first)
        #expect(item.formFactor == nil)
        #expect(item.connection == nil)
        #expect(item.aliases.isEmpty && item.sources.isEmpty && !item.warrantyLifetime)
        #expect(throws: GearCatalog.LoadError.unreadable) { try GearCatalog.decode(Data("nope".utf8)) }
    }

    @Test func roundTripsThroughJSON() throws {
        let data = try JSONEncoder().encode(sample.items)
        #expect(try JSONDecoder().decode([GearCatalogItem].self, from: data) == sample.items)
    }

    // MARK: Search

    @Test func searchRanksExactThenPrefixThenContains() {
        let names = sample.search("reef 2", kind: .computer).map(\.model)
        #expect(names == ["Reef 2", "Reef 2 Pro"])
        // Exact model first, across makers, then the rest alphabetically.
        #expect(sample.search("reef", kind: .computer).map(\.displayName) == [
            "Maker B (placeholder) Reef", "Maker C (placeholder) Reef",
            "Maker A (placeholder) Reef 2", "Maker A (placeholder) Reef 2 Pro",
        ])
    }

    @Test func searchIgnoresCaseSpacesAndPunctuation() {
        #expect(sample.search("REEF2PRO").map(\.model) == ["Reef 2 Pro"])
        #expect(sample.search("maker b reef").map(\.model) == ["Reef"])
        #expect(sample.search("reef ii").map(\.model) == ["Reef 2"])
    }

    @Test func searchFiltersByKind() {
        #expect(sample.search("", kind: .regulator).map(\.model) == ["Reg 1"])
        #expect(sample.search("", kind: .computer).count == 4)
        #expect(sample.search("nothing like this").isEmpty)
    }

    @Test func manufacturersAreSortedAndUnique() {
        #expect(sample.manufacturers(of: .computer) == ["Maker A (placeholder)", "Maker B (placeholder)", "Maker C (placeholder)"])
    }

    // MARK: Matching import names

    @Test func matchesFullNamesAndAliases() {
        #expect(sample.match("Maker A (placeholder) Reef 2")?.model == "Reef 2")
        #expect(sample.match("maker a (placeholder) REEF II")?.model == "Reef 2")
        #expect(sample.match("Reef 2 Pro")?.model == "Reef 2 Pro")
    }

    @Test func doesNotGuessBetweenMakers() {
        // Two makers have a "Reef": only the full name decides.
        #expect(sample.match("Reef") == nil)
        #expect(sample.match("Maker C (placeholder) Reef")?.manufacturer == "Maker C (placeholder)")
        #expect(sample.match("") == nil)
        #expect(sample.match("Reg 1") == nil) // other kind
        #expect(sample.match("Reg 1", kind: .regulator)?.model == "Reg 1")
    }

    // MARK: Autofill

    @Test func autofillFillsANewItem() {
        let model = sample.items[0]
        let blank = GearLockerItem(kind: .computer, name: "", maintenance: GearMaintenance.suggestedTasks(for: .computer))
        let filled = GearCatalogAutofill.apply(model, to: blank, catalog: sample)
        #expect(filled.manufacturer == "Maker A (placeholder)")
        #expect(filled.model == "Reef 2")
        #expect(filled.name == "Reef 2")
        #expect(filled.catalogItemID == model.id)
        #expect(filled.warranty == .months(24))
        // No maker schedule: keeps the computer suggestion.
        #expect(filled.maintenance.map(\.title) == GearMaintenance.suggestedTasks(for: .computer).map(\.title))
    }

    @Test func autofillUsesTheMakersSchedule() {
        let model = sample.items[2]
        let filled = GearCatalogAutofill.apply(model, to: GearLockerItem(kind: .computer, name: ""), catalog: sample)
        #expect(filled.maintenance.count == 1)
        #expect(filled.maintenance[0].title == "Battery and seal check")
        #expect(filled.maintenance[0].intervalMonths == 18)
        #expect(filled.maintenance[0].intervalDives == 150)
    }

    @Test func autofillKeepsWhatTheDiverChose() {
        let custom = [MaintenanceTask(title: "My own check", intervalMonths: 6)]
        let bought = Date(timeIntervalSince1970: 1_700_000_000)
        let item = GearLockerItem(kind: .other, name: "Wrist unit", serialNumber: "SN-1", purchaseDate: bought, warranty: .lifetime, maintenance: custom, notes: "Mine")
        // Model with no known warranty and a maker schedule.
        let filled = GearCatalogAutofill.apply(sample.items[2], to: item, catalog: sample)
        #expect(filled.kind == .computer)
        #expect(filled.name == "Wrist unit")
        #expect(filled.warranty == .lifetime)
        #expect(filled.maintenance == custom)
        #expect(filled.serialNumber == "SN-1" && filled.purchaseDate == bought && filled.notes == "Mine")
        #expect(filled.id == item.id)
    }

    @Test func pickingAgainReplacesTheEarlierPick() {
        let first = GearCatalogAutofill.apply(sample.items[2], to: GearLockerItem(kind: .computer, name: ""), catalog: sample)
        let second = GearCatalogAutofill.apply(sample.items[0], to: first, catalog: sample)
        #expect(second.name == "Reef 2")
        #expect(second.model == "Reef 2")
        #expect(second.catalogItemID == sample.items[0].id)
        // The first model's schedule was untouched, so it follows the new pick.
        #expect(second.maintenance.map(\.title) == GearMaintenance.suggestedTasks(for: .computer).map(\.title))
    }

    // MARK: BCD sub-categories

    private let bcds = GearCatalog(items: [
        GearCatalogItem(kind: .bcd, manufacturer: "Maker B (placeholder)", model: "Jacket 1", category: .bcd, isPlaceholder: true),
        GearCatalogItem(kind: .bcd, manufacturer: "Maker A (placeholder)", model: "Jacket 2", category: .bcd, isPlaceholder: true),
        GearCatalogItem(kind: .bcd, manufacturer: "Maker A (placeholder)", model: "Wing 30", aliases: ["Donut 30"], category: .wing, isPlaceholder: true),
        GearCatalogItem(kind: .bcd, manufacturer: "Maker A (placeholder)", model: "Steel Plate", category: .backplate, isPlaceholder: true),
        GearCatalogItem(kind: .bcd, manufacturer: "Maker C (placeholder)", model: "Ballast System", category: .other, isPlaceholder: true),
        GearCatalogItem(kind: .bcd, manufacturer: "Maker C (placeholder)", model: "Uncategorised", isPlaceholder: true),
        GearCatalogItem(kind: .computer, manufacturer: "Maker A (placeholder)", model: "Wrist 1", isPlaceholder: true),
    ])

    @Test func browseGroupsBCDsBySubCategoryThenMaker() {
        let groups = bcds.browse("", kind: .bcd)
        // Fixed order: all-in-one, wing, backplate, other; unknown last.
        #expect(groups.map(\.category) == [.bcd, .wing, .backplate, .other, nil])
        #expect(groups[0].makers.map(\.name) == ["Maker A (placeholder)", "Maker B (placeholder)"])
        #expect(groups[0].count == 2)
        #expect(groups[1].makers.flatMap(\.items).map(\.model) == ["Wing 30"])
        #expect(groups[4].makers.flatMap(\.items).map(\.model) == ["Uncategorised"])
        // Every BCD-kind model appears once; computers never do.
        #expect(groups.reduce(0) { $0 + $1.count } == 6)
    }

    @Test func browseSearchKeepsOnlyMatchingGroups() {
        let groups = bcds.browse("plate", kind: .bcd)
        #expect(groups.map(\.category) == [.backplate])
        #expect(bcds.browse("donut", kind: .bcd).first?.makers.first?.items.map(\.model) == ["Wing 30"])
        #expect(bcds.browse("ballast", kind: .bcd).map(\.category) == [.other])
        #expect(bcds.browse("uncategorised", kind: .bcd).map(\.category) == [nil])
        #expect(bcds.browse("nothing like this", kind: .bcd).isEmpty)
    }

    @Test func browseSearchPutsTheBestMakerFirst() {
        // "Jacket 1" is Maker B's: an exact match beats Maker A's "Jacket 2".
        let groups = bcds.browse("jacket 1", kind: .bcd)
        #expect(groups.first?.makers.map(\.name) == ["Maker B (placeholder)"])
        let both = bcds.browse("jacket", kind: .bcd)
        #expect(both.first?.makers.map(\.name) == ["Maker A (placeholder)", "Maker B (placeholder)"])
    }

    @Test func kindsWithoutSubCategoriesGiveOneGroup() {
        let groups = sample.browse("", kind: .computer)
        #expect(groups.count == 1)
        #expect(groups[0].category == nil)
        #expect(groups[0].makers.map(\.name) == sample.manufacturers(of: .computer))
        #expect(GearCatalogItem.Category.ordered(for: .computer).isEmpty)
        #expect(GearCatalogItem.Category.ordered(for: .bcd) == [.bcd, .wing, .backplate, .other])
    }

    @Test func categoryDecodesLeniently() throws {
        let json = #"""
        {"version": 1, "items": [
          {"id": "11111111-1111-1111-1111-111111111111", "kind": "bcd", "manufacturer": "M (placeholder)", "model": "A", "category": "wing"},
          {"id": "22222222-2222-2222-2222-222222222222", "kind": "bcd", "manufacturer": "M (placeholder)", "model": "B", "category": "hovercraft"}
        ]}
        """#
        let catalog = try GearCatalog.decode(Data(json.utf8))
        #expect(catalog.items.map(\.category) == [.wing, nil])
    }

    @Test func aBackplateStartsWithNoSchedule() {
        let blank = GearLockerItem(kind: .bcd, name: "", maintenance: GearMaintenance.suggestedTasks(for: .bcd))
        let plate = GearCatalogAutofill.apply(bcds.items[3], to: blank, catalog: bcds)
        #expect(plate.maintenance.isEmpty)
        // Changing the pick to a wing brings the BCD schedule back.
        let wing = GearCatalogAutofill.apply(bcds.items[2], to: plate, catalog: bcds)
        #expect(wing.maintenance.map(\.title) == GearMaintenance.suggestedTasks(for: .bcd).map(\.title))
        #expect(GearMaintenance.suggestedTasks(for: .bcd, category: .other).count == 2)
        #expect(GearMaintenance.suggestedTasks(for: .computer, category: .backplate).count == 1)
    }

    @Test func bundledBCDsAllHaveASubCategory() throws {
        let catalog = try GearCatalog.loadBundled()
        let all = catalog.items(of: .bcd)
        #expect(all.count >= 100)
        #expect(all.allSatisfy { $0.category != nil })
        #expect(catalog.items(of: .computer).allSatisfy { $0.category == nil })
        let groups = catalog.browse("", kind: .bcd)
        #expect(groups.map(\.category) == [.bcd, .wing, .backplate, .other])
        // Serge: Avelo (water ballast) sits in Other.
        let avelo = catalog.browse("avelo", kind: .bcd)
        #expect(avelo.map(\.category) == [.other])
        #expect(catalog.search("shearwater jetpack", kind: .bcd).first?.model == "Avelo System")
        // No BCD warranty is published in the catalog yet.
        #expect(all.allSatisfy { $0.warranty == nil })
    }

    // MARK: Regulator sub-categories

    @Test func regulatorsGroupBySetThenStagesThenOctopus() {
        #expect(GearCatalogItem.Category.ordered(for: .regulator) == [.set, .firstStage, .secondStage, .octopus])
        let regs = GearCatalog(items: [
            GearCatalogItem(kind: .regulator, manufacturer: "Maker A (placeholder)", model: "Octo 1", category: .octopus, isPlaceholder: true),
            GearCatalogItem(kind: .regulator, manufacturer: "Maker A (placeholder)", model: "First 1/Second 1", category: .set, isPlaceholder: true),
            GearCatalogItem(kind: .regulator, manufacturer: "Maker A (placeholder)", model: "First 1", category: .firstStage, isPlaceholder: true),
            GearCatalogItem(kind: .regulator, manufacturer: "Maker A (placeholder)", model: "Second 1", category: .secondStage, isPlaceholder: true),
        ])
        #expect(regs.browse("", kind: .regulator).map(\.category) == [.set, .firstStage, .secondStage, .octopus])
        // "first 1" finds the first stage and the set that contains it.
        #expect(regs.browse("first 1", kind: .regulator).map(\.category) == [.set, .firstStage])
    }

    @Test func regulatorCategoryRawValuesMatchTheDatabase() {
        #expect(GearCatalogItem.Category.firstStage.rawValue == "first_stage")
        #expect(GearCatalogItem.Category.secondStage.rawValue == "second_stage")
        #expect(GearCatalogItem.Category.set.rawValue == "set")
        #expect(GearCatalogItem.Category.octopus.rawValue == "octopus")
    }

    @Test func bundledRegulatorsAllHaveASubCategory() throws {
        let catalog = try GearCatalog.loadBundled()
        let all = catalog.items(of: .regulator)
        #expect(all.count >= 100)
        #expect(all.allSatisfy { $0.category.map(GearCatalogItem.Category.ordered(for: .regulator).contains) ?? false })
        #expect(catalog.browse("", kind: .regulator).map(\.category) == [.set, .firstStage, .secondStage, .octopus])
        #expect(catalog.search("mk25 s620", kind: .regulator).first?.model == "MK25 EVO/S620 Ti")
        #expect(catalog.match("Aqualung Legend", kind: .regulator)?.model == "Leg3nd")
        #expect(all.allSatisfy { $0.warranty == nil })
    }

    // MARK: Tanks: material, then use, then maker

    private let tanks = GearCatalog(items: [
        GearCatalogItem(kind: .tank, manufacturer: "Maker A (placeholder)", model: "Alu 80", category: .aluminum, uses: [.backGas, .stage], waterCapacityLiters: 11.1, workingPressureBar: 207, sources: [URL(string: "https://example.com/specs")!], isPlaceholder: true),
        GearCatalogItem(kind: .tank, manufacturer: "Maker B (placeholder)", model: "Alu 40", category: .aluminum, uses: [.pony, .stage], isPlaceholder: true),
        GearCatalogItem(kind: .tank, manufacturer: "Maker A (placeholder)", model: "Steel 12", category: .steel, uses: [.backGas], isPlaceholder: true),
        GearCatalogItem(kind: .tank, manufacturer: "Maker C (placeholder)", model: "Wrapped", category: .composite, isPlaceholder: true),
    ])

    @Test func tanksGroupByMaterialThenUse() {
        #expect(GearCatalogItem.Category.ordered(for: .tank) == [.aluminum, .steel, .composite])
        #expect(GearCatalogItem.Use.ordered(for: .tank) == [.backGas, .stage, .pony])
        #expect(GearCatalogItem.Use.ordered(for: .bcd).isEmpty)
        let groups = tanks.browse("", kind: .tank)
        #expect(groups.map(\.category) == [.aluminum, .steel, .composite])
        let aluminum = groups[0]
        #expect(aluminum.hasUses)
        #expect(aluminum.subgroups.map(\.use) == [.backGas, .stage, .pony])
        // A tank with two uses is listed under both, but counted once.
        #expect(aluminum.subgroups[1].makers.flatMap(\.items).map(\.model) == ["Alu 80", "Alu 40"])
        #expect(aluminum.count == 2)
        #expect(aluminum.makers.flatMap(\.items).count == 2)
        // A tank with no use goes in a last, unnamed subgroup.
        #expect(groups[2].subgroups.map(\.use) == [nil])
    }

    @Test func tankSearchKeepsMatchingUses() {
        let groups = tanks.browse("alu 40", kind: .tank)
        #expect(groups.map(\.category) == [.aluminum])
        #expect(groups[0].subgroups.map(\.use) == [.stage, .pony])
    }

    @Test func otherKindsHaveNoUses() {
        #expect(!bcds.browse("", kind: .bcd)[0].hasUses)
        #expect(!sample.browse("", kind: .computer)[0].hasUses)
    }

    @Test func tankSpecComesFromTheCatalog() {
        let spec = tanks.items[0].tankSpec
        #expect(spec?.waterCapacityLiters == 11.1)
        #expect(spec?.workingPressureBar == 207)
        #expect(spec?.material == .aluminum)
        #expect(tanks.items[3].tankSpec?.material == .carbon)
        #expect(sample.items[0].tankSpec == nil)
    }

    @Test func tankFieldsDecodeLeniently() throws {
        let json = #"""
        {"version": 1, "items": [
          {"id": "33333333-3333-3333-3333-333333333333", "kind": "tank", "manufacturer": "M (placeholder)", "model": "T",
           "category": "steel", "uses": ["back_gas", "snorkel"], "waterCapacityLiters": 12, "workingPressureBar": 232}
        ]}
        """#
        let item = try #require(try GearCatalog.decode(Data(json.utf8)).items.first)
        #expect(item.uses == [.backGas])
        #expect(item.waterCapacityLiters == 12 && item.workingPressureBar == 232)
    }

    @Test func bundledTanksHaveMaterialUseAndSourcedSizes() throws {
        let catalog = try GearCatalog.loadBundled()
        let all = catalog.items(of: .tank)
        #expect(all.count >= 15)
        #expect(all.allSatisfy { $0.category != nil && !$0.uses.isEmpty })
        for item in all where item.waterCapacityLiters != nil || item.workingPressureBar != nil {
            #expect(!item.sources.isEmpty && item.verifiedOn != nil, "\(item.displayName)")
        }
        let al80 = try #require(catalog.search("al80", kind: .tank).first)
        #expect(al80.manufacturer == "Catalina" && al80.model == "S80")
        #expect(al80.waterCapacityLiters == 11.1 && al80.workingPressureBar == 207)
        #expect(catalog.items.filter { $0.kind != .tank }.allSatisfy { $0.uses.isEmpty && $0.waterCapacityLiters == nil })
    }

    // MARK: Locker link storage

    @Test func lockerItemKeepsItsCatalogLink() throws {
        let id = UUID()
        var item = GearLockerItem(kind: .computer, name: "Computer", catalogItemID: id)
        let data = try JSONEncoder().encode(item.details)
        let details = try JSONDecoder().decode(GearDetails.self, from: data)
        #expect(details.catalogItemID == id)
        item.details = GearDetails()
        #expect(item.catalogItemID == nil)

        // Payload key for Supabase (gear_items_columns reads catalogItemID).
        let payload = try JSONSerialization.jsonObject(with: JSONEncoder().encode(GearLockerItem(kind: .computer, name: "C", catalogItemID: id))) as? [String: Any]
        #expect(payload?["catalogItemID"] as? String == id.uuidString)

        // The diver's own photo is kept the same way, and autofill never touches it.
        let photo = UUID()
        let withPhoto = GearLockerItem(kind: .computer, name: "C", photoID: photo)
        let stored = try JSONDecoder().decode(GearDetails.self, from: JSONEncoder().encode(withPhoto.details))
        #expect(stored.photoID == photo)
        #expect(GearCatalogAutofill.apply(sample.items[0], to: withPhoto, catalog: sample).photoID == photo)

        // Older stored details without the field still read.
        let old = try JSONDecoder().decode(GearDetails.self, from: Data(#"{"manufacturer":"M"}"#.utf8))
        #expect(old.catalogItemID == nil && old.photoID == nil && old.manufacturer == "M")
    }
}
