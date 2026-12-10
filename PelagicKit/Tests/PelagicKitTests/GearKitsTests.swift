import Foundation
import Testing
@testable import PelagicKit

/// Gear that dives together (Serge, 2026-12-10): kit gear follows the dives
/// of what it's kept with, and the diver can untick single dives.
struct GearKitsTests {
    private func dive(_ day: Int, _ ids: [UUID] = []) -> DiveLog {
        var log = DiveLog(startTime: Date(timeIntervalSince1970: Double(day) * 86_400))
        log.gear = DiveGear(lockerItemIDs: ids)
        return log
    }

    private func bcd(_ name: String, _ part: BCDPart?, attachedTo: UUID? = nil) -> GearLockerItem {
        var item = GearLockerItem(kind: .bcd, name: name)
        item.specs.bcdPart = part
        item.specs.attachedToID = attachedTo
        return item
    }

    @Test func aHousingFollowsItsCamera() {
        var camera = GearLockerItem(kind: .camera, name: "Camera")
        camera.specs.cameraType = .actionCamera
        var housing = GearLockerItem(kind: .camera, name: "Housing")
        housing.specs.cameraType = .housing
        housing.specs.cameraID = camera.id
        let dives = [dive(1, [camera.id]), dive(2, [camera.id]), dive(3)]
        let counts = GearKits.diveCounts(in: dives, locker: [camera, housing])
        #expect(counts[camera.id] == 2)
        #expect(counts[housing.id] == 2)
        // A camera never follows anything, even with a stale camera link.
        var stale = camera
        stale.specs.cameraID = housing.id
        #expect(GearKits.parentID(of: stale) == nil)
    }

    @Test func aTransmitterFollowsItsRegulator() {
        var first = GearLockerItem(kind: .regulator, name: "First")
        first.specs.regulatorPart = .firstStage
        var transmitter = GearLockerItem(kind: .gauge, name: "Transmitter")
        transmitter.specs.gaugeType = .transmitter
        transmitter.specs.transmitterRegulatorID = first.id
        let dives = [dive(1, [first.id]), dive(2, [first.id])]
        #expect(GearKits.diveIDs(of: transmitter, in: dives, locker: [first, transmitter]) == Set(dives.map(\.id)))
    }

    @Test func otherGearAttachesToAnyBCDAndFollowsAChain() {
        let plate = bcd("Plate", .backplate)
        let wing = bcd("Wing", .wing, attachedTo: plate.id)
        var light = GearLockerItem(kind: .other, name: "Light")
        light.specs.attachedToID = wing.id
        let locker = [plate, wing, light]
        #expect(GearLockerItem.attachTargets(for: light, in: locker).map(\.name) == ["Plate", "Wing"])
        let dives = [dive(1, [plate.id]), dive(2, [wing.id]), dive(3)]
        let counts = GearKits.diveCounts(in: dives, locker: locker)
        #expect(counts[plate.id] == 1)
        #expect(counts[wing.id] == 2)
        #expect(counts[light.id] == 2)
    }

    @Test func wingsAndBackplatesKitWithEachOtherOnly() {
        let plate = bcd("Plate", .backplate)
        let wing = bcd("Wing", .wing, attachedTo: plate.id)
        let jacket = bcd("Jacket", .bcd)
        let otherWing = bcd("Other wing", .wing)
        let locker = [plate, wing, jacket, otherWing]
        #expect(GearLockerItem.attachTargets(for: otherWing, in: locker).map(\.name) == ["Plate"])
        // The plate can't attach to the wing already attached to it (no loops).
        #expect(GearLockerItem.attachTargets(for: plate, in: locker).map(\.name) == ["Other wing"])
        #expect(GearLockerItem.attachTargets(for: jacket, in: locker).isEmpty)
        #expect(GearLockerItem.attached(to: plate, in: locker).map(\.name) == ["Wing"])
    }

    @Test func aLoopDoesNotHang() {
        var a = bcd("A", .wing)
        var b = bcd("B", .backplate)
        a.specs.attachedToID = b.id
        b.specs.attachedToID = a.id
        let dives = [dive(1, [a.id]), dive(2, [b.id])]
        let counts = GearKits.diveCounts(in: dives, locker: [a, b])
        #expect(counts[a.id] == 2 && counts[b.id] == 2)
    }

    @Test func untickingAFollowedDiveSkipsItAndTickingItBackClearsTheSkip() {
        var first = GearLockerItem(kind: .regulator, name: "First")
        first.specs.regulatorPart = .firstStage
        var octo = GearLockerItem(kind: .regulator, name: "Octo")
        octo.specs.regulatorPart = .octopus
        octo.specs.attachedToID = first.id
        let one = dive(1, [first.id]), two = dive(2, [first.id]), three = dive(3)
        let dives = [one, two, three]
        let locker = [first, octo]
        #expect(GearKits.diveIDs(of: octo, in: dives, locker: locker) == [one.id, two.id])

        // Untick dive 2, add dive 3.
        let result = GearKits.applying(selection: [one.id, three.id], to: octo, dives: dives, locker: locker)
        #expect(result.item.specs.skippedDiveIDs == [two.id])
        #expect(result.dives.map(\.id) == [three.id])
        #expect(result.dives[0].gear.lockerItemIDs == [octo.id])
        let after = dives.map { d in result.dives.first { $0.id == d.id } ?? d }
        #expect(GearKits.diveIDs(of: result.item, in: after, locker: [first, result.item]) == [one.id, three.id])
        #expect(GearKits.diveCounts(in: after, locker: [first, result.item])[result.item.id] == 2)

        // Tick dive 2 back, untick dive 3 (it was linked directly).
        let back = GearKits.applying(selection: [one.id, two.id], to: result.item, dives: after, locker: [first, result.item])
        #expect(back.item.specs.skippedDiveIDs.isEmpty)
        #expect(back.dives.map(\.id) == [three.id])
        #expect(back.dives[0].gear.lockerItemIDs.isEmpty)
    }

    @Test func serviceCountsFollowTheKit() {
        var camera = GearLockerItem(kind: .camera, name: "Camera")
        camera.specs.cameraType = .camera
        var light = GearLockerItem(kind: .camera, name: "Strobe", addedAt: Date(timeIntervalSince1970: 0))
        light.specs.cameraType = .lighting
        light.specs.cameraID = camera.id
        let task = MaintenanceTask(title: "O-rings (placeholder)", intervalDives: 2)
        light.maintenance = [task]
        let dives = [dive(1, [camera.id]), dive(2, [camera.id])]
        #expect(GearMaintenance.status(of: task, on: light, dives: dives, locker: [camera, light]).divesLeft == 0)
        #expect(GearMaintenance.reminders(items: [camera, light], dives: dives).contains { $0.item.id == light.id })
    }

    @Test func aTransmitterTakesItsComputersMaker() {
        let computer = GearLockerItem(kind: .computer, name: "Computer", manufacturer: "Maker (placeholder)")
        var transmitter = GearLockerItem(kind: .gauge, name: "Transmitter")
        transmitter.specs.gaugeType = .transmitter
        transmitter.specs.transmitterComputerID = computer.id
        #expect(AirIntegration.suggestedManufacturer(for: transmitter, in: [computer]) == "Maker (placeholder)")
        #expect(AirIntegration.backfillingTransmitterMakers(in: [computer, transmitter]).map(\.manufacturer) == ["Maker (placeholder)"])
        var typed = transmitter
        typed.manufacturer = "Other maker (placeholder)"
        #expect(AirIntegration.backfillingTransmitterMakers(in: [computer, typed]).isEmpty)

        // A new transmitter made from the computer side gets the maker too.
        var aiComputer = computer
        aiComputer.specs.airIntegration = true
        let made = AirIntegration.updates(for: aiComputer, in: [aiComputer])
        #expect(made.first { $0.kind == .gauge }?.manufacturer == "Maker (placeholder)")
    }

    @Test func oldGearDecodesWithNoSkipsOrBCDPart() throws {
        let specs = try JSONDecoder().decode(GearSpecs.self, from: Data("{}".utf8))
        #expect(specs.skippedDiveIDs.isEmpty && specs.bcdPart == nil)
        var round = GearSpecs()
        round.bcdPart = .wing
        round.skippedDiveIDs = [UUID()]
        #expect(try JSONDecoder().decode(GearSpecs.self, from: JSONEncoder().encode(round)) == round)
    }
}
