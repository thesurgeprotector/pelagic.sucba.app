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
