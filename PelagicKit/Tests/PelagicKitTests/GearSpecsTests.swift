import Foundation
import Testing
@testable import PelagicKit

/// Tank details, gas, DIN/yoke defaults, icon colors and air integration
/// (Serge, 2026-12-09).
struct GearSpecsTests {
    // MARK: Max operating depth

    @Test func maxOperatingDepthFollowsTheNitroxRule() throws {
        // (1.4 / 0.32 − 1) × 10 = 33.75 m
        let ean32 = try #require(TankGas.maxOperatingDepthMeters(oxygenPercent: 32))
        #expect(abs(ean32 - 33.75) < 0.001)
        // (1.6 / 0.36 − 1) × 10 = 34.44 m
        let ean36 = try #require(TankGas.maxOperatingDepthMeters(oxygenPercent: 36, maxPPO2: 1.6))
        #expect(abs(ean36 - 34.444) < 0.001)
        // Pure oxygen at 1.6: 6 m
        #expect(abs((TankGas.maxOperatingDepthMeters(oxygenPercent: 100, maxPPO2: 1.6) ?? 0) - 6) < 0.001)
    }

    @Test func maxOperatingDepthNeedsASaneOxygenPercentage() {
        #expect(TankGas.maxOperatingDepthMeters(oxygenPercent: 0) == nil)
        #expect(TankGas.maxOperatingDepthMeters(oxygenPercent: 101) == nil)
        #expect(TankGas.maxOperatingDepthMeters(oxygenPercent: 32, maxPPO2: 0) == nil)
        // ppO2 limit below the mix's surface ppO2: never negative.
        #expect(TankGas.maxOperatingDepthMeters(oxygenPercent: 100, maxPPO2: 0.5) == 0)
    }

    @Test func tankDepthIsCalculatedOnlyForNitroxOrTechGas() {
        var specs = GearSpecs()
        specs.manualMaxDepthMeters = 40
        specs.gas.oxygen = 32
        #expect(specs.maxOperatingDepthMeters == 40)
        #expect(!specs.maxOperatingDepthIsCalculated)
        specs.nitrox = true
        #expect(specs.maxOperatingDepthIsCalculated)
        #expect(abs((specs.maxOperatingDepthMeters ?? 0) - 33.75) < 0.001)
        specs.nitrox = false
        specs.techGas = true
        specs.maxPPO2Bar = 1.6
        #expect(abs((specs.maxOperatingDepthMeters ?? 0) - 40) < 0.001)
    }

    // MARK: Gas

    @Test func nitroxStartsAtEAN32AndKeepsATypedMix() {
        var specs = GearSpecs()
        specs.setNitrox(true)
        #expect(specs.gas.oxygen == 32)
        specs.gas.oxygen = 36
        specs.setNitrox(false)
        specs.setNitrox(true)
        #expect(specs.gas.oxygen == 36)
    }

    @Test func techGasAfterNitroxKeepsTheMixWhole() {
        var specs = GearSpecs()
        specs.setNitrox(true)
        specs.setTechGas(true)
        #expect(specs.gas.oxygen == 32 && specs.gas.nitrogen == 68 && specs.gas.addsUp)
        specs.gas.nitrogen = 50
        specs.setTechGas(false)
        specs.setTechGas(true)
        #expect(specs.gas.nitrogen == 50)
    }

    @Test func gasTotalsAndBalance() {
        let trimix = TankGas(oxygen: 18, nitrogen: 37, helium: 45)
        #expect(trimix.total == 100 && trimix.addsUp)
        #expect(trimix.nitrogenBalance == 37)
        let partial = TankGas(oxygen: 21, argon: 1)
        #expect(!partial.addsUp)
        #expect(partial.nitrogenBalance == 78)
        #expect(TankGas(oxygen: 80, helium: 40).nitrogenBalance == 0)
    }

    @Test func gasLabels() {
        var specs = GearSpecs()
        #expect(specs.gasLabel == nil)
        specs.setNitrox(true)
        #expect(specs.gasLabel == "EAN32")
        specs.techGas = true
        specs.gas = TankGas(oxygen: 18, nitrogen: 37, helium: 45)
        #expect(specs.gasLabel == "Tx 18/45")
    }

    // MARK: Defaults and colors

    @Test func dinIsTheDefaultInTheEUOnly() {
        #expect(ValveConnection.regionalDefault(region: "DE") == .din)
        #expect(ValveConnection.regionalDefault(region: "fr") == .din)
        #expect(ValveConnection.regionalDefault(region: "US") == .yoke)
        #expect(ValveConnection.regionalDefault(region: "GB") == .yoke)
        #expect(ValveConnection.regionalDefault(region: nil) == .yoke)
        #expect(ValveConnection.dinRegions.count == 27)
    }

    @Test func ratedTankPressuresRoundToTheNearest100psi() {
        let psi = UnitPreferences(system: .imperial, pressure: .psi)
        #expect(psi.displayRatedPressure(207) == 3000)   // 3002 psi
        #expect(psi.displayRatedPressure(228) == 3300)   // 3307 psi
        #expect(psi.displayRatedPressure(237) == 3400)   // 3437 psi
        #expect(psi.displayRatedPressure(182) == 2600)   // 2640 psi
        let bar = UnitPreferences(system: .metric, pressure: .bar)
        #expect(bar.displayRatedPressure(207) == 207)
        #expect(bar.displayRatedPressure(217.4) == 217)
    }

    @Test func nitroxTanksAreGreenUnlessTheDiverPicksAColor() {
        var specs = GearSpecs()
        #expect(specs.iconColor == nil)
        specs.nitrox = true
        #expect(specs.iconColor == .green)
        specs.color = .orange
        #expect(specs.iconColor == .orange)
    }

    @Test func rawValuesStayStable() {
        // Stored in synced payloads: other platforms read these.
        #expect(GearKind.gauge.rawValue == "gauge" && GearKind.tech.rawValue == "tech")
        #expect(GaugeType.allCases.map(\.rawValue) == ["depth", "pressure", "depth_pressure", "ai_transmitter", "other"])
        #expect(TankValve.allCases.map(\.rawValue) == ["k", "h", "y"])
        #expect(ValveConnection.allCases.map(\.rawValue) == ["yoke", "din"])
    }

    // MARK: Storage

    @Test func specsRoundTripAndDecodeLeniently() throws {
        var item = GearLockerItem(kind: .tank, name: "Stage")
        item.specs.valve = .h
        item.specs.valveConnection = .din
        item.specs.hasAdaptor = true
        item.specs.workingPressureBar = 232
        item.specs.alloyCode = "6061"
        item.specs.hydroTestNumber = "H-123"
        item.specs.tankLabel = "7"
        item.specs.setNitrox(true)
        item.specs.color = .purple
        let data = try JSONEncoder().encode(item)
        #expect(try JSONDecoder().decode(GearLockerItem.self, from: data) == item)
        #expect(try JSONDecoder().decode(GearDetails.self, from: JSONEncoder().encode(item.details)).specs == item.specs)

        let newer = try JSONDecoder().decode(GearSpecs.self, from: Data(#"{"color":"chartreuse","valve":"z","nitrox":true,"gas":{"oxygen":40},"future":1}"#.utf8))
        #expect(newer.color == nil && newer.valve == nil)
        #expect(newer.nitrox && newer.gas.oxygen == 40)
        #expect(newer.maxPPO2Bar == TankGas.defaultMaxPPO2)
    }

    @Test func itemsFromOlderVersionsStillRead() throws {
        let old = #"{"id":"11111111-1111-1111-1111-111111111111","kind":"regulator","name":"Main reg","addedAt":0,"manufacturer":"M"}"#
        let item = try JSONDecoder().decode(GearLockerItem.self, from: Data(old.utf8))
        #expect(item.name == "Main reg" && item.manufacturer == "M")
        #expect(item.specs == GearSpecs())
        let unknownKind = #"{"id":"11111111-1111-1111-1111-111111111111","kind":"scooter","name":"DPV","addedAt":0}"#
        #expect(try JSONDecoder().decode(GearLockerItem.self, from: Data(unknownKind.utf8)).kind == .other)
    }

    @Test func gaugesAndTechGearHaveNoSuggestedSchedule() {
        #expect(GearMaintenance.suggestedTasks(for: .gauge).isEmpty)
        #expect(GearMaintenance.suggestedTasks(for: .tech).isEmpty)
    }

    // MARK: Catalog

    @Test func pickingATankFillsPressureAndSize() {
        let model = GearCatalogItem(kind: .tank, manufacturer: "Maker (placeholder)", model: "T80", category: .aluminum, uses: [.backGas], waterCapacityLiters: 11.1, workingPressureBar: 207, sources: [URL(string: "https://example.com")!], isPlaceholder: true)
        var item = GearLockerItem(kind: .tank, name: "")
        item.specs.alloyCode = "6061"
        let filled = GearCatalogAutofill.apply(model, to: item, catalog: GearCatalog(items: [model]))
        #expect(filled.specs.workingPressureBar == 207 && filled.specs.waterCapacityLiters == 11.1)
        #expect(filled.specs.alloyCode == "6061")
    }

    @Test func bundledTanksIncludeTheNewMakersWithPressures() throws {
        let tanks = try GearCatalog.loadBundled().items(of: .tank)
        let makers = Set(tanks.map(\.manufacturer))
        for maker in ["Faber", "Sherwood", "Edge", "XS Sea Pearls", "Submersible Systems"] {
            #expect(makers.contains(maker), "\(maker)")
        }
        #expect(tanks.allSatisfy { $0.workingPressureBar != nil })
        #expect(Set(tanks.filter { $0.category == .steel }.map(\.manufacturer)).isSuperset(of: ["Faber", "Vitkovice", "Eurocylinder", "Worthington"]))
        #expect(Set(tanks.filter { $0.category == .composite }.map(\.manufacturer)).contains("Luxfer"))
    }

    @Test func airIntegratedComputersHaveASource() throws {
        let computers = try GearCatalog.loadBundled().items(of: .computer)
        let ai = computers.filter { $0.airIntegration == true }
        #expect(ai.count >= 15)
        #expect(ai.allSatisfy { $0.airIntegrationSource != nil })
        #expect(ai.contains { $0.manufacturer == "Shearwater" && $0.model == "Peregrine TX" })
        #expect(computers.allSatisfy { $0.airIntegration != false })
    }

    // MARK: Suits

    @Test func suitsGroupByTypeAndAllHaveASource() throws {
        let suits = try GearCatalog.loadBundled().items(of: .suit)
        #expect(suits.count >= 100)
        #expect(suits.allSatisfy { $0.category.map(GearCatalogItem.Category.ordered(for: .suit).contains) == true })
        #expect(suits.allSatisfy { !$0.sources.isEmpty })
        #expect(Set(suits.compactMap(\.category)) == [.wetsuit, .semiDry, .drysuit, .shorty])
        #expect(GearCatalogItem.Category.ordered(for: .suit).map(\.rawValue) == ["wetsuit", "semi_dry", "drysuit", "shorty"])
    }

    @Test func pickingASuitSetsItsTypeAndSchedule() {
        let wet = GearCatalogItem(kind: .suit, manufacturer: "Maker (placeholder)", model: "Wet 5", category: .wetsuit, isPlaceholder: true)
        let dry = GearCatalogItem(kind: .suit, manufacturer: "Maker (placeholder)", model: "Dry 1", category: .drysuit, isPlaceholder: true)
        let catalog = GearCatalog(items: [wet, dry])
        let new = GearLockerItem(kind: .suit, name: "", maintenance: GearMaintenance.suggestedTasks(for: .suit))
        let wetItem = GearCatalogAutofill.apply(wet, to: new, catalog: catalog)
        #expect(wetItem.specs.suitType == .wetsuit)
        #expect(wetItem.maintenance.isEmpty)
        let dryItem = GearCatalogAutofill.apply(dry, to: new, catalog: catalog)
        #expect(dryItem.specs.suitType == .drysuit)
        #expect(dryItem.maintenance.map(\.title) == GearMaintenance.suggestedTasks(for: .suit).map(\.title))
        #expect(SuitType(GearCatalogItem.Category.steel) == nil)
    }

    @Test func suitFieldsRoundTrip() throws {
        var specs = GearSpecs()
        specs.suitType = .drysuit
        specs.suitThickness = "7/5"
        specs.suitSize = "MT"
        specs.drysuitShell = .trilaminate
        specs.drysuitSeals = .silicone
        #expect(try JSONDecoder().decode(GearSpecs.self, from: JSONEncoder().encode(specs)) == specs)
        let newer = try JSONDecoder().decode(GearSpecs.self, from: Data(#"{"suitType":"hazmat","drysuitShell":"kevlar","suitSize":"L"}"#.utf8))
        #expect(newer.suitType == nil && newer.drysuitShell == nil && newer.suitSize == "L")
    }

    // MARK: Camera gear

    @Test func cameraGearHasActionModelsAndMakersForTheRest() throws {
        let gear = try GearCatalog.loadBundled().items(of: .camera)
        #expect(GearCatalogItem.Category.ordered(for: .camera).map(\.rawValue) == ["action_camera", "camera", "smartphone", "housing", "lighting", "accessory"])
        #expect(Set(gear.compactMap(\.category)) == Set(GearCatalogItem.Category.ordered(for: .camera)))
        #expect(gear.allSatisfy { !$0.sources.isEmpty })
        let action = gear.filter { $0.category == .actionCamera }
        #expect(action.count >= 10)
        #expect(action.allSatisfy { !$0.makerOnly })
        #expect(gear.filter { $0.category != .actionCamera }.allSatisfy { $0.makerOnly })
        #expect(action.contains { $0.displayName == "GoPro HERO13 Black" })
    }

    @Test func aMakerOnlyRowShowsAndSearchesAsTheMaker() throws {
        let catalog = try GearCatalog.loadBundled()
        let sony = try #require(catalog.items(of: .camera).first { $0.manufacturer == "Sony" && $0.category == .camera })
        #expect(sony.displayName == "Sony")
        #expect(catalog.search("sony", kind: .camera).contains(sony))
        // The stored placeholder model never matches a search.
        #expect(!catalog.search("any model", kind: .camera).contains { $0.makerOnly })
        // A maker in several groups is listed in each.
        let sealife = catalog.items(of: .camera).filter { $0.manufacturer == "SeaLife" }
        #expect(Set(sealife.compactMap(\.category)).isSuperset(of: [.actionCamera, .camera, .housing, .lighting]))
    }

    @Test func pickingAMakerOnlyRowLeavesTheModelToType() {
        let sony = GearCatalogItem(kind: .camera, manufacturer: "Maker (placeholder)", model: "Any model (camera)", category: .camera, isPlaceholder: true, makerOnly: true)
        let other = GearCatalogItem(kind: .camera, manufacturer: "Other maker (placeholder)", model: "Any model (camera)", category: .camera, isPlaceholder: true, makerOnly: true)
        let housing = GearCatalogItem(kind: .camera, manufacturer: "Maker (placeholder)", model: "Any model (housing)", category: .housing, isPlaceholder: true, makerOnly: true)
        let catalog = GearCatalog(items: [sony, other, housing])
        var item = GearCatalogAutofill.apply(sony, to: GearLockerItem(kind: .camera, name: ""), catalog: catalog)
        #expect(item.manufacturer == "Maker (placeholder)")
        #expect(item.model == "")
        #expect(item.name == "Maker (placeholder)")
        #expect(item.specs.cameraType == .camera)
        // The diver types the model; picking the same maker again keeps it.
        item.model = "A7 IV"
        #expect(GearCatalogAutofill.apply(sony, to: item, catalog: catalog).model == "A7 IV")
        // Another maker clears it, and replaces the name the first pick filled.
        let switched = GearCatalogAutofill.apply(other, to: item, catalog: catalog)
        #expect(switched.model == "")
        #expect(switched.name == "Other maker (placeholder)")
        #expect(GearMaintenance.suggestedTasks(for: .camera).isEmpty)
        // A camera can't be linked to a camera.
        var linked = GearLockerItem(kind: .camera, name: "Strobe")
        linked.specs.cameraID = UUID()
        #expect(GearCatalogAutofill.apply(sony, to: linked, catalog: catalog).specs.cameraID == nil)
        #expect(GearCatalogAutofill.apply(housing, to: linked, catalog: catalog).specs.cameraID == linked.specs.cameraID)
    }

    @Test func cameraFieldsRoundTrip() throws {
        var specs = GearSpecs()
        specs.cameraType = .lighting
        specs.cameraID = UUID()
        #expect(try JSONDecoder().decode(GearSpecs.self, from: JSONEncoder().encode(specs)) == specs)
        let newer = try JSONDecoder().decode(GearSpecs.self, from: Data(#"{"cameraType":"drone"}"#.utf8))
        #expect(newer.cameraType == nil && newer.cameraID == nil)
        #expect(CameraGearType(GearCatalogItem.Category.housing) == .housing)
        #expect(CameraGearType(GearCatalogItem.Category.wetsuit) == nil)
        #expect(CameraGearType.allCases.filter { $0.takesPictures } == [.actionCamera, .camera, .smartphone])
    }

    @Test func makerOnlyDecodesAndDefaultsToFalse() throws {
        let json = #"{"id":"6f1d3c2e-8b4a-5e9f-a1c7-3d2b0e4f5a61","kind":"camera","manufacturer":"M","model":"X"}"#
        let item = try JSONDecoder().decode(GearCatalogItem.self, from: Data(json.utf8))
        #expect(item.makerOnly == false)
    }

    // MARK: Masks, fins and other gear

    @Test func masksAndFinsHave25ModelsEachWithSources() throws {
        let catalog = try GearCatalog.loadBundled()
        let masks = catalog.items(of: .mask), fins = catalog.items(of: .fins)
        #expect(masks.count >= 25)
        #expect(fins.count >= 25)
        #expect((masks + fins).allSatisfy { !$0.sources.isEmpty && !$0.makerOnly })
        #expect(Set(masks.map { $0.manufacturer }).count >= 10)
        #expect(Set(fins.map { $0.manufacturer }).count >= 10)
        #expect(GearMaintenance.suggestedTasks(for: .mask).isEmpty && GearMaintenance.suggestedTasks(for: .fins).isEmpty)
        #expect(try JSONDecoder().decode(GearKind.self, from: Data(#""fins""#.utf8)) == .fins)
    }

    @Test func snorkelAndOtherCategoryRoundTrip() throws {
        var specs = GearSpecs()
        specs.hasSnorkel = true
        specs.snorkelMaker = "Maker (placeholder)"
        specs.snorkelModel = "S1"
        specs.otherCategory = "Lights"
        #expect(try JSONDecoder().decode(GearSpecs.self, from: JSONEncoder().encode(specs)) == specs)
        let older = try JSONDecoder().decode(GearSpecs.self, from: Data("{}".utf8))
        #expect(!older.hasSnorkel && older.snorkelMaker.isEmpty && older.otherCategory.isEmpty)
    }

    @Test func otherGearListsBuiltInThenOwnCategories() {
        func item(_ category: String, kind: GearKind = .other) -> GearLockerItem {
            var item = GearLockerItem(kind: kind, name: "Item")
            item.specs.otherCategory = category
            return item
        }
        let locker = [item("Spares"), item(" spares "), item("Cave"), item("SAFETY"), item("Lights"), item(""), item("Ignored", kind: .mask)]
        let all = OtherGearCategory.all(in: locker)
        #expect(all == ["protection", "lights", "safety", "tools", "scooters", "bags", "Cave", "Spares", "other"])
        #expect(OtherGearCategory.key(for: item(""), known: all) == "other")
        #expect(OtherGearCategory.key(for: item("SAFETY"), known: all) == "safety")
        // A category typed before it was built in joins the built-in one.
        #expect(OtherGearCategory.key(for: item("Lights"), known: all) == "lights")
        #expect(OtherGearCategory.key(for: item(" spares "), known: all) == "Spares")
        #expect(OtherGearCategory.key(for: item("Spares"), known: all) == "Spares")
    }

    // MARK: Air integration

    private func computer(_ name: String = "Peregrine TX") -> GearLockerItem { GearLockerItem(kind: .computer, name: name) }
    private func regulator(_ name: String = "Main reg") -> GearLockerItem { GearLockerItem(kind: .regulator, name: name) }

    private func applying(_ saved: GearLockerItem, to locker: [GearLockerItem]) -> [GearLockerItem] {
        var result = locker.filter { $0.id != saved.id } + [saved]
        for update in AirIntegration.updates(for: saved, in: locker) {
            result.removeAll { $0.id == update.id }
            result.append(update)
        }
        return result
    }

    @Test func turningOnAirIntegrationAddsATransmitterAndLinksTheRegulator() throws {
        var pc = computer()
        let reg = regulator()
        pc.specs.airIntegration = true
        pc.specs.airIntegrationPartnerID = reg.id
        let updates = AirIntegration.updates(for: pc, in: [pc, reg])
        #expect(updates.count == 2)
        let transmitter = try #require(updates.first { $0.kind == .gauge })
        #expect(transmitter.specs.gaugeType == .transmitter)
        #expect(transmitter.specs.transmitterComputerID == pc.id)
        #expect(transmitter.specs.transmitterRegulatorID == reg.id)
        let linked = try #require(updates.first { $0.id == reg.id })
        #expect(linked.specs.airIntegration && linked.specs.airIntegrationPartnerID == pc.id)

        // Saving again changes nothing, and the regulator's side agrees.
        let locker = [pc] + updates
        #expect(AirIntegration.updates(for: pc, in: locker).isEmpty)
        let savedReg = try #require(locker.first { $0.id == reg.id })
        #expect(AirIntegration.updates(for: savedReg, in: locker).isEmpty)
        #expect(AirIntegration.transmitter(for: savedReg, in: locker)?.id == transmitter.id)
    }

    @Test func theRegulatorIsOptional() throws {
        var pc = computer()
        pc.specs.airIntegration = true
        let updates = AirIntegration.updates(for: pc, in: [pc])
        let transmitter = try #require(updates.only)
        #expect(transmitter.specs.transmitterComputerID == pc.id && transmitter.specs.transmitterRegulatorID == nil)
    }

    @Test func aRegulatorCanStartTheLink() throws {
        let pc = computer()
        var reg = regulator()
        reg.specs.airIntegration = true
        reg.specs.airIntegrationPartnerID = pc.id
        let locker = applying(reg, to: [pc, reg])
        let transmitters = locker.filter { $0.kind == .gauge }
        #expect(transmitters.count == 1)
        #expect(transmitters[0].specs.transmitterRegulatorID == reg.id && transmitters[0].specs.transmitterComputerID == pc.id)
        #expect(locker.first { $0.id == pc.id }?.specs.airIntegration == true)
    }

    @Test func movingTheTransmitterToAnotherRegulatorUnlinksTheOldOne() throws {
        var pc = computer()
        let reg1 = regulator("Reg 1"), reg2 = regulator("Reg 2")
        pc.specs.airIntegration = true
        pc.specs.airIntegrationPartnerID = reg1.id
        var locker = applying(pc, to: [pc, reg1, reg2])
        pc.specs.airIntegrationPartnerID = reg2.id
        locker = applying(pc, to: locker)
        #expect(locker.filter { $0.kind == .gauge }.count == 1)
        #expect(locker.first { $0.kind == .gauge }?.specs.transmitterRegulatorID == reg2.id)
        #expect(locker.first { $0.id == reg1.id }?.specs.airIntegrationPartnerID == nil)
        #expect(locker.first { $0.id == reg2.id }?.specs.airIntegrationPartnerID == pc.id)
    }

    @Test func turningItOffKeepsTheTransmitterButUnlinksIt() throws {
        var pc = computer()
        let reg = regulator()
        pc.specs.airIntegration = true
        pc.specs.airIntegrationPartnerID = reg.id
        var locker = applying(pc, to: [pc, reg])
        pc.specs.airIntegration = false
        locker = applying(pc, to: locker)
        let transmitter = try #require(locker.first { $0.kind == .gauge })
        #expect(transmitter.specs.transmitterComputerID == nil)
        #expect(transmitter.specs.transmitterRegulatorID == reg.id)
        #expect(locker.first { $0.id == reg.id }?.specs.airIntegrationPartnerID == nil)
    }

    @Test func otherKindsAreLeftAlone() {
        var tank = GearLockerItem(kind: .tank, name: "AL80")
        tank.specs.airIntegration = true
        #expect(AirIntegration.updates(for: tank, in: [tank]).isEmpty)
    }
}

private extension Array {
    var only: Element? { count == 1 ? first : nil }
}
