import Foundation
import Testing
@testable import PelagicKit

/// Drawing dive site outlines and sending them to the team. Placeholder
/// shapes only; nothing here is a real dive site.
struct OutlineShapeTests {
    static func c(_ lat: Double, _ lon: Double) -> Coordinate { Coordinate(latitude: lat, longitude: lon) }
    static let square = [c(0, 0), c(0, 0.01), c(0.01, 0.01), c(0.01, 0), c(0, 0)]

    @Test func ringsOpenForEditingAndCloseForStorage() {
        let shape = OutlineShape([Self.square])
        #expect(shape.pointCount == 4)
        #expect(shape.closedRings == [Self.square])
        #expect(OutlineShape(nil).isEmpty)
    }

    @Test func storedPointsKeepFiveDecimals() {
        let shape = OutlineShape([[Self.c(1.123456789, 2.000004), Self.c(1, 3), Self.c(2, 3)]])
        #expect(shape.closedRings[0].first == Self.c(1.12346, 2))
        #expect(shape.closedRings[0].last == Self.c(1.12346, 2))
        // Two points that round to the same spot are stored once.
        let near = OutlineShape([[Self.c(1, 2), Self.c(1.000001, 2), Self.c(1, 3), Self.c(2, 3)]])
        #expect(near.closedRings[0].count == 4)
    }

    @Test func pointsMoveInsertAndGo() {
        var shape = OutlineShape([Self.square])
        shape.move(.init(ring: 0, index: 1), to: Self.c(0, 0.02))
        #expect(shape.rings[0][1] == Self.c(0, 0.02))
        // After the last corner: on the closing line.
        #expect(shape.insert(Self.c(0.005, -0.001), after: .init(ring: 0, index: 3)) == .init(ring: 0, index: 4))
        #expect(shape.pointCount == 5)
        shape.remove(.init(ring: 0, index: 4))
        shape.remove(.init(ring: 0, index: 3))
        #expect(shape.pointCount == 3)
        // Three corners is the least a shape can have.
        shape.remove(.init(ring: 0, index: 0))
        #expect(shape.isEmpty)
        // A point that isn't there is ignored.
        shape.move(.init(ring: 4, index: 0), to: Self.c(1, 1))
        #expect(shape.insert(Self.c(1, 1), after: .init(ring: 0, index: 9)) == nil)
    }

    @Test func aNewShapeReplacesOrJoinsTheOthers() {
        var shape = OutlineShape([Self.square])
        shape.add([Self.c(1, 1), Self.c(1, 2)], keepingOthers: true)
        #expect(shape.rings.count == 1) // two points are no shape
        // A corner tapped twice counts once.
        shape.add([Self.c(1, 1), Self.c(1, 2), Self.c(1.000001, 2)], keepingOthers: false)
        #expect(shape.closedRings == [Self.square])
        shape.add([Self.c(1, 1), Self.c(1, 2), Self.c(2, 2)], keepingOthers: true)
        #expect(shape.rings.count == 2)
        shape.add([Self.c(1, 1), Self.c(1, 2), Self.c(2, 2)], keepingOthers: false)
        #expect(shape.rings.count == 1)
    }

    @Test func aFigureEightIsAProblem() {
        #expect(OutlineShape([Self.square]).problems.isEmpty)
        #expect(OutlineShape([[Self.c(0, 0), Self.c(1, 1), Self.c(1, 0), Self.c(0, 1)]]).problems == [.crossesItself])
        #expect(OutlineShape([[Self.c(0, 0), Self.c(0, 0), Self.c(1, 0)]]).problems == [.tooFewPoints])
    }

    /// An island cut out through a slit touches itself but doesn't cross.
    @Test func aSlitToAnIslandIsFine() {
        let ring = [Self.c(0, 0), Self.c(0, 4), Self.c(4, 4), Self.c(4, 2), Self.c(3, 2), Self.c(3, 3), Self.c(2, 3), Self.c(2, 1), Self.c(3, 1), Self.c(3, 2), Self.c(4, 2), Self.c(4, 0)]
        #expect(OutlineShape([ring]).problems.isEmpty)
    }

    @Test func everyBundledOutlineCanBeEdited() {
        for site in DiveSiteRegistry.bundled.sites where site.outline != nil {
            let shape = OutlineShape(site.outline)
            #expect(shape.closedRings == site.outline, "\(site.name)")
            #expect(!shape.problems.contains(.tooFewPoints), "\(site.name)")
        }
    }

    // MARK: Freehand

    /// A circle of about 1.1 km radius, drawn with a point every 2°.
    static func circle(from start: Double = 0, to end: Double = 360) -> [Coordinate] {
        stride(from: start, through: end, by: 2).map { c(0.01 * sin($0 * .pi / 180), 0.01 * cos($0 * .pi / 180)) }
    }

    @Test func aHandDrawnCircleBecomesAFewPoints() throws {
        let ring = try #require(OutlineShape.ring(fromStroke: Self.circle(to: 350), toleranceMeters: 20))
        #expect((8...40).contains(ring.count))
        #expect(OutlineShape([ring]).problems.isEmpty)
        // Every kept point is one that was drawn.
        #expect(Set(ring).isSubset(of: Set(Self.circle())))
    }

    @Test func overshootingTheStartIsTrimmed() throws {
        // Comes in from outside, goes round, and leaves again over its start.
        let stroke = [Self.c(-0.004, 0.012), Self.c(-0.002, 0.011)] + Self.circle(from: 0, to: 356) + [Self.c(0.001, 0.013)]
        let ring = try #require(OutlineShape.ring(fromStroke: stroke, toleranceMeters: 10))
        #expect(OutlineShape([ring]).problems.isEmpty)
        #expect(!ring.contains(Self.c(0.001, 0.013)))
        #expect(!ring.contains(Self.c(-0.004, 0.012)))
    }

    @Test func aDotIsNotAShape() {
        #expect(OutlineShape.ring(fromStroke: [Self.c(0, 0)], toleranceMeters: 10) == nil)
        #expect(OutlineShape.ring(fromStroke: [Self.c(0, 0), Self.c(0.00001, 0), Self.c(0, 0.00001)], toleranceMeters: 10) == nil)
        // A straight line encloses nothing.
        #expect(OutlineShape.ring(fromStroke: [Self.c(0, 0), Self.c(0, 0.01), Self.c(0, 0.02), Self.c(0, 0.03)], toleranceMeters: 10) == nil)
    }

    @Test func drawingAcrossThe180LineWorks() throws {
        let stroke = Self.circle(to: 350).map { Self.c($0.latitude, $0.longitude > 0 ? -180 + $0.longitude : 180 + $0.longitude) }
        let ring = try #require(OutlineShape.ring(fromStroke: stroke, toleranceMeters: 20))
        #expect((8...40).contains(ring.count))
    }

    // MARK: Undo

    @Test func undoAndRedoStepThroughChanges() {
        let start = OutlineShape([Self.square])
        var edit = OutlineEdit(original: start)
        #expect(!edit.isChanged && !edit.canUndo)
        edit.change { $0.remove(.init(ring: 0, index: 0)) }
        // A drag is one step however many moves it takes.
        edit.begin()
        edit.adjust { $0.move(.init(ring: 0, index: 0), to: Self.c(0.5, 0.5)) }
        edit.adjust { $0.move(.init(ring: 0, index: 0), to: Self.c(0.6, 0.6)) }
        #expect(edit.shape.rings[0][0] == Self.c(0.6, 0.6))
        edit.undo()
        #expect(edit.shape.pointCount == 3 && edit.shape.rings[0][0] == Self.c(0, 0.01))
        edit.undo()
        #expect(edit.shape == start && !edit.isChanged)
        edit.redo()
        edit.redo()
        #expect(edit.shape.rings[0][0] == Self.c(0.6, 0.6) && !edit.canRedo)
        // A change that does nothing is no step.
        edit.change { $0.removeRing(9) }
        edit.undo()
        #expect(edit.canRedo)
    }
}

@MainActor
struct OutlineReviewStoreTests {
    static let square = OutlineShapeTests.square
    static let triangle = [Coordinate(latitude: 1, longitude: 1), Coordinate(latitude: 1, longitude: 2), Coordinate(latitude: 2, longitude: 2), Coordinate(latitude: 1, longitude: 1)]
    static let day = Date(timeIntervalSince1970: 1_800_000_000)

    static func site(_ outline: [[Coordinate]]?, name: String = "Sample Reef (placeholder)") -> RegistrySite {
        RegistrySite(id: DiveSiteRegistry.id(countryCode: "PH", name: name), name: name, countryCode: "PH", latitude: 0, longitude: 0, pin: .area, outline: outline)
    }

    @Test func theVerdictFollowsWhatWasDrawn() {
        let site = Self.site([Self.square])
        #expect(OutlineDecision(site: site, shape: OutlineShape(site.outline)).verdict == .approved)
        #expect(OutlineDecision(site: site, shape: OutlineShape([Self.triangle])).verdict == .changed)
        #expect(OutlineDecision(site: site, shape: OutlineShape()).verdict == .removed)
        #expect(OutlineDecision(site: Self.site(nil), shape: OutlineShape([Self.triangle])).verdict == .changed)
    }

    @Test func statusFollowsTheAppsOutline() {
        let store = OutlineReviewStore.temporary()
        let site = Self.site([Self.square]), updated = Self.site([Self.triangle])
        #expect(store.status(of: site) == .toCheck)
        #expect(store.status(of: Self.site(nil)) == .noOutline)

        store.save(OutlineDecision(site: site, shape: OutlineShape(site.outline)))
        #expect(store.status(of: site) == .approved)
        // The outline changed since it was approved: look again.
        #expect(store.status(of: updated) == .toCheck)

        store.save(OutlineDecision(site: site, shape: OutlineShape([Self.triangle])))
        #expect(store.status(of: site) == .changed)
        #expect(store.edit(for: site).shape == OutlineShape([Self.triangle]))
        #expect(store.edit(for: site).original == OutlineShape([Self.square]))
        // The next app version has the drawn outline.
        #expect(store.status(of: updated) == .added)
        #expect(!store.edit(for: updated).isChanged)

        store.save(OutlineDecision(site: site, shape: OutlineShape()))
        #expect(store.status(of: site) == .changed)
        #expect(store.status(of: Self.site(nil)) == .added)

        store.discard(siteID: site.id)
        #expect(store.status(of: site) == .toCheck)
    }

    @Test func workSurvivesAndIsSentOnce() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = OutlineReviewStore(directory: folder, submissionsFolder: folder.appending(path: "Out"))
        #expect(first.submit() == nil)
        let a = Self.site([Self.square], name: "Sample B (placeholder)"), b = Self.site(nil, name: "Sample A (placeholder)")
        first.save(OutlineDecision(site: a, shape: OutlineShape(a.outline), decidedAt: Self.day))
        first.save(OutlineDecision(site: b, shape: OutlineShape([Self.triangle]), note: " North side \n", decidedAt: Self.day))

        let store = OutlineReviewStore(directory: folder, submissionsFolder: folder.appending(path: "Out"))
        #expect(store.unsubmitted.map(\.name) == ["Sample A (placeholder)", "Sample B (placeholder)"])
        let url = try #require(store.submit(now: Self.day))
        #expect(url.lastPathComponent == "outlines-2027-01-15T080000Z.json")
        let sent = try OutlineSubmission.decode(Data(contentsOf: url))
        #expect(sent.outlines.map(\.verdict) == [.changed, .approved])
        #expect(sent.outlines[0].note == "North side")
        #expect(sent.outlines[0].rings == [Self.triangle])
        #expect(store.unsubmitted.isEmpty && store.submit() == nil)

        // Changing one again sends just that one.
        store.save(OutlineDecision(site: a, shape: OutlineShape(), decidedAt: Self.day))
        let again = OutlineReviewStore(directory: folder, submissionsFolder: folder.appending(path: "Out"))
        #expect(again.unsubmitted.map(\.verdict) == [.removed])
        #expect(again.lastSubmission?.lastPathComponent == url.lastPathComponent)
    }

    /// The shape scripts/dive-sites/apply-outline-submission.py reads.
    @Test func theFileFormat() throws {
        let decision = OutlineDecision(site: Self.site(nil), shape: OutlineShape([Self.triangle]), decidedAt: Self.day)
        let json = try String(decoding: OutlineSubmission(createdAt: Self.day, outlines: [decision]).data(), as: UTF8.self)
        #expect(json == #"{"createdAt":"2027-01-15T08:00:00Z","format":"pelagic-outlines","outlines":[{"basis":[],"countryCode":"PH","decidedAt":"2027-01-15T08:00:00Z","decision":"changed","name":"Sample Reef (placeholder)","note":"","rings":[[[1,1],[1,2],[2,2],[1,1]]],"siteID":"\#(decision.siteID.uuidString)"}],"version":1}"#)
    }

    @Test func unreadableWorkIsSetAside() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("nonsense".utf8).write(to: folder.appending(path: "decisions.json"))
        let store = OutlineReviewStore(directory: folder, submissionsFolder: folder)
        #expect(store.saveError != nil && store.decisions.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.hasPrefix("decisions-unreadable") })
    }
}
