import Foundation
import Testing
@testable import PelagicKit

private func close(_ a: Double?, _ b: Double, _ tolerance: Double = 0.01) -> Bool {
    guard let a else { return false }
    return abs(a - b) <= tolerance
}

private let importedAt = Date(timeIntervalSince1970: 1_800_000_000)

private func utc(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

struct FormatDetectionTests {
    @Test func detectsEachFormat() {
        #expect(DiveImport.detectFormat(Data(ImportFixtures.uddf.utf8), fileName: "log.uddf") == .uddf)
        #expect(DiveImport.detectFormat(Data(ImportFixtures.uddf.utf8), fileName: "log.xml") == .uddf)
        #expect(DiveImport.detectFormat(Data(ImportFixtures.subsurface.utf8), fileName: "log.xml") == .subsurface)
        #expect(DiveImport.detectFormat(Data(ImportFixtures.subsurface.utf8), fileName: "log.ssrf") == .subsurface)
        #expect(DiveImport.detectFormat(Data(ImportFixtures.macDiveXML.utf8), fileName: "export.xml") == .macDive)
        #expect(DiveImport.detectFormat(Data(ImportFixtures.csv.utf8), fileName: "log.csv") == .csv)
        #expect(DiveImport.detectFormat(ImportFixtures.fit, fileName: "123.fit") == .garminFIT)
        #expect(DiveImport.detectFormat(Data("hello".utf8), fileName: "notes.txt") == nil)
    }

    @Test func unknownAndEmptyFilesThrow() {
        #expect(throws: ImportError.unknownFormat) { try DiveImport.parse(Data("hello".utf8), fileName: "notes.pdf") }
        #expect(throws: ImportError.noDives) { try DiveImport.parse(Data("<uddf></uddf>".utf8), fileName: "empty.uddf") }
    }
}

struct UDDFImportTests {
    @Test func readsMacDiveStyleExport() throws {
        let result = try DiveImport.parse(Data(ImportFixtures.uddf.utf8), fileName: "MacDiveExport.uddf", importedAt: importedAt)
        #expect(result.format == .uddf)
        #expect(result.dives.count == 2)

        let first = result.dives[0]
        #expect(first.startTime == utc("2023-11-21T10:50:00Z"))
        #expect(first.timeZoneIdentifier == "UTC") // local wall-clock time, no zone in file
        #expect(first.manualNumber == 1)
        #expect(first.location.siteName == "Sample Reef (placeholder)")
        #expect(first.location.region == "Sample Bay")
        #expect(first.location.country == "Placeholderland")
        #expect(first.location.coordinate == Coordinate(latitude: 10.5, longitude: -20.25))
        #expect(first.people.buddies == ["Alex Sample"])
        #expect(close(first.details.maxDepthMeters, 11.28))
        #expect(first.details.durationSeconds == 2220)
        #expect(close(first.environment.bottomTemperatureCelsius, 27.78))
        #expect(first.source.computer == nil) // no computer linked
        #expect(first.samples.isEmpty)

        let second = result.dives[1]
        #expect(second.manualNumber == 8)
        #expect(second.details.surfaceIntervalOverrideSeconds == 3600)
        #expect(second.notes.text == "Rash guard, no wetsuit")
        #expect(second.source.computer?.model == "Peregrine")
        #expect(second.source.computer?.serialNumber == "ABC123")
        #expect(second.gear.computer == "Shearwater Peregrine")
        let tank = try #require(second.gas.primary)
        #expect(tank.mix == .air)
        #expect(close(tank.tank.waterCapacityLiters, 11.1)) // 0.0111 m³; no working pressure, so no preset
        #expect(tank.tank.presetID == nil)
        #expect(close(tank.startPressureBar, 194.16))
        #expect(close(tank.endPressureBar, 52.26))
        #expect(second.samples.count == 4)
        #expect(close(second.samples[1].temperatureCelsius, 19))
        #expect(close(second.samples[2].tankPressuresBar[0], 120))
        #expect(second.samples[0].events == [.gasSwitch(tankIndex: 0)])
        // Average depth worked out from the profile.
        #expect(second.details.averageDepthMeters != nil)
    }
}

struct ShearwaterUDDFImportTests {
    @Test func keepsOnlyTanksWithData() throws {
        let dive = try #require(try DiveImport.parse(Data(ImportFixtures.shearwaterUDDF.utf8), fileName: "dive.uddf").dives.first)
        #expect(dive.gas.tanks.count == 1)
        #expect(close(dive.gas.tanks[0].startPressureBar, 200))
        #expect(close(dive.gas.tanks[0].endPressureBar, 100))
        // "T1" is the first tank; the 562 bar "no transmitter" readings for
        // T3 and T4 are dropped.
        #expect(dive.samples[0].tankPressuresBar.isEmpty)
        #expect(dive.samples[1].tankPressuresBar == [0: 190])
        #expect(dive.samples.allSatisfy { $0.tankPressuresBar.keys.allSatisfy { $0 == 0 } })
        #expect(dive.samples[0].events == [.gasSwitch(tankIndex: 0)])
    }

    @Test func readsComputerChannels() throws {
        let dive = try #require(try DiveImport.parse(Data(ImportFixtures.shearwaterUDDF.utf8), fileName: "dive.uddf").dives.first)
        #expect(close(dive.samples[0].ppo2Bar, 0.29))
        #expect(dive.samples[1].heartRateBPM == 92)
        #expect(dive.samples[1].ndlSeconds == 5940)
        #expect(dive.samples[2].decoStopDepthMeters == 3)
        #expect(dive.samples[2].decoStopSeconds == 120)
        #expect(dive.samples[3].ppo2Bar == nil)
    }

    @Test func dropsEmptyNotesTemplate() throws {
        let dive = try #require(try DiveImport.parse(Data(ImportFixtures.shearwaterUDDF.utf8), fileName: "dive.uddf").dives.first)
        #expect(dive.notes.text == "")
    }

    @Test func cleanNotesKeepsWhatTheDiverWrote() {
        #expect(ImportParsing.cleanNotes("Summary:  \n\nGear: \nIssues:") == "")
        #expect(ImportParsing.cleanNotes("Summary: Great vis\n\nGear:  \nIssues:\n") == "Summary: Great vis")
        #expect(ImportParsing.cleanNotes("  Saw a turtle.\n\n\n\nCold at depth.  ") == "Saw a turtle.\n\nCold at depth.")
        // A sentence ending in a colon is kept when it doesn't look like a heading.
        #expect(ImportParsing.cleanNotes("Things to remember for next time, which was many:") == "Things to remember for next time, which was many:")
    }
}

struct ImportNumberingTests {
    @Test func importedDivesAreNumberedByDate() throws {
        // Two dives already logged, numbered 1 and 2 by date.
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let existing = [
            DiveLog(startTime: base.addingTimeInterval(86_400)),
            DiveLog(startTime: base.addingTimeInterval(2 * 86_400)),
        ]
        // An older dive from a computer that calls it #16.
        var imported = DiveLog(startTime: base, manualNumber: 16)
        imported.source = .file(FileImportInfo(format: .uddf, importedAt: base))
        let logged = DiveImport.forLogging([imported])
        #expect(logged[0].manualNumber == nil)
        #expect(logged[0].source.fileInfo?.sourceDiveNumber == 16)

        let numbers = DiveNumbering.numbers(for: (existing + logged).map(DiveNumbering.Entry.init))
        #expect(numbers[logged[0].id] == 1)
        #expect(numbers[existing[0].id] == 2)
        #expect(numbers[existing[1].id] == 3)
    }
}

struct SubsurfaceImportTests {
    @Test func readsSubsurfaceLog() throws {
        let result = try DiveImport.parse(Data(ImportFixtures.subsurface.utf8), fileName: "log.ssrf", importedAt: importedAt)
        let dive = try #require(result.dives.first)
        #expect(dive.startTime == utc("2024-06-02T07:15:00Z"))
        #expect(dive.manualNumber == 7)
        #expect(dive.details.durationSeconds == TimeInterval(28 * 60))
        #expect(dive.notes.rating == 4)
        #expect(dive.notes.tags == ["boat", "wreck"])
        #expect(dive.location.siteName == "Sample Wreck (placeholder)")
        #expect(dive.location.coordinate == Coordinate(latitude: 32.78011, longitude: -117.28542))
        #expect(dive.people.buddies == ["Alex", "Jo"])
        #expect(dive.people.guide == "Sam")
        #expect(dive.gear.weightKilograms == 4)
        #expect(dive.gas.primary?.mix == .nitrox(32))
        #expect(dive.gas.primary?.tank.presetID == "al80")
        #expect(dive.gas.primary?.startPressureBar == 200)
        #expect(dive.gas.primary?.endPressureBar == 70)
        #expect(close(dive.details.maxDepthMeters, 11.28))
        #expect(close(dive.details.averageDepthMeters, 7.1))
        #expect(dive.environment.bottomTemperatureCelsius == 18)
        #expect(dive.environment.water == .salt)
        #expect(dive.samples.count == 3)
        #expect(dive.samples[0].timeSeconds == 10)
        #expect(dive.samples[1].tankPressuresBar[0] == 200) // carried forward
        #expect(dive.source.computer?.fingerprint == "feed01")
    }
}

struct MacDiveXMLImportTests {
    @Test func readsImperialExport() throws {
        let result = try DiveImport.parse(Data(ImportFixtures.macDiveXML.utf8), fileName: "export.xml", importedAt: importedAt)
        let dive = try #require(result.dives.first)
        #expect(dive.startTime == utc("2024-01-12T09:16:00Z"))
        #expect(dive.manualNumber == 5)
        #expect(close(dive.details.maxDepthMeters, 6.096))
        #expect(close(dive.details.averageDepthMeters, 3.6576))
        #expect(dive.details.durationSeconds == 3180)
        #expect(close(dive.environment.bottomTemperatureCelsius, 25))
        #expect(close(dive.environment.airTemperatureCelsius, 26.67))
        #expect(close(dive.gear.weightKilograms, 4.536))
        #expect(dive.environment.water == .salt)
        #expect(dive.details.diveTypes == [.boat, .drift])
        #expect(dive.location.region == "Sample Bay")
        #expect(dive.location.country == "Placeholderland")
        #expect(dive.location.operatorName == "Sample Shop")
        #expect(dive.gas.primary?.tank.presetID == "al80")
        #expect(dive.gas.primary?.mix == .nitrox(32))
        #expect(close(dive.gas.primary?.startPressureBar, 206.84))
        #expect(dive.samples.count == 2)
        #expect(close(dive.samples[1].depthMeters, 6.096))
        #expect(dive.source.computer?.serialNumber == "ABC123")
    }
}

struct CSVImportTests {
    @Test func readsOneDivePerRowWithUnitsFromHeaders() throws {
        let result = try DiveImport.parse(Data(ImportFixtures.csv.utf8), fileName: "log.csv", importedAt: importedAt)
        #expect(result.dives.count == 2)
        #expect(result.warnings.count == 1) // the "not a date" row

        let first = result.dives[0]
        #expect(first.manualNumber == 12)
        #expect(first.startTime == utc("2024-03-02T09:30:00Z"))
        #expect(first.location.siteName == "Sample Reef (placeholder)")
        #expect(close(first.details.maxDepthMeters, 18.288))
        #expect(first.details.durationSeconds == TimeInterval(45 * 60))
        #expect(close(first.environment.bottomTemperatureCelsius, 26.11))
        #expect(close(first.gas.primary?.startPressureBar, 206.84))
        #expect(first.gas.primary?.mix == .nitrox(32))
        #expect(first.people.buddies == ["Alex", "Jo"])
        #expect(first.notes.text == "Turtle, \"big\" one")

        #expect(result.dives[1].details.durationSeconds == TimeInterval(52 * 60)) // "0:52" read as h:mm
    }

    @Test func semicolonAndTabDelimiters() {
        #expect(CSVDiveParser.rows("a;b;c\n1;2;3") == [["a", "b", "c"], ["1", "2", "3"]])
        #expect(CSVDiveParser.rows("a\tb\r\n1\t2") == [["a", "b"], ["1", "2"]])
    }

    @Test(arguments: [("45", "duration", 2700.0), ("45:30", "duration", 2730.0), ("1:05", "duration", 3900.0), ("1:05:00", "duration", 3900.0), ("2700", "duration (sec)", 2700.0)])
    func durations(text: String, header: String, seconds: Double) {
        #expect(CSVDiveParser.durationSeconds(text, header: header) == seconds)
    }
}

struct FITImportTests {
    @Test func readsGarminDive() throws {
        let result = try DiveImport.parse(ImportFixtures.fit, fileName: "dive.fit", importedAt: importedAt)
        let dive = try #require(result.dives.first)
        #expect(dive.startTime == utc("2021-09-08T01:46:40Z"))
        #expect(dive.details.durationSeconds == 2400)
        #expect(dive.details.maxDepthMeters == 18.25)
        #expect(dive.details.averageDepthMeters == 9.5)
        #expect(dive.details.bottomTimeSeconds == 2000)
        #expect(dive.manualNumber == 42)
        #expect(dive.gas.primary?.mix == .nitrox(32))
        #expect(close(dive.location.coordinate?.latitude, 10, 0.0001))
        #expect(close(dive.location.coordinate?.longitude, -20, 0.0001))
        #expect(dive.samples.map(\.timeSeconds) == [0, 10, 20])
        #expect(dive.samples.map(\.depthMeters) == [0, 18.25, 1])
        #expect(dive.samples.map(\.temperatureCelsius) == [24, 22, 23])
        #expect(dive.source.computer?.vendor == "Garmin")
        #expect(dive.source.computer?.serialNumber == "3456789")
    }

    @Test func invalidValuesAreSkipped() {
        #expect(FITParser.integer([0xFF], at: 0, size: 1, baseType: 0x02, bigEndian: false) == nil)
        #expect(FITParser.integer([0x7F], at: 0, size: 1, baseType: 0x01, bigEndian: false) == nil)
        #expect(FITParser.integer([0xFE], at: 0, size: 1, baseType: 0x01, bigEndian: false) == -2)
        #expect(FITParser.integer([0x00, 0x00, 0x00, 0x00], at: 0, size: 4, baseType: 0x8C, bigEndian: false) == nil)
        #expect(FITParser.integer([0x01, 0x02], at: 0, size: 2, baseType: 0x84, bigEndian: true) == 0x0102)
        #expect(FITParser.integer([0x01, 0x02], at: 0, size: 2, baseType: 0x84, bigEndian: false) == 0x0201)
    }

    @Test func nonDiveActivityHasNoDives() {
        var w = FITWriter()
        w.define(local: 0, global: 20, fields: [(253, 4, 0x86)])
        w.data(local: 0, values: [.u32(1)])
        #expect(throws: ImportError.noDives) { try DiveImport.parse(w.finish(), fileName: "run.fit") }
    }
}

struct ImportDeduplicationTests {
    @Test func sameDiveImportedTwiceIsADuplicate() throws {
        let first = try DiveImport.parse(Data(ImportFixtures.uddf.utf8), fileName: "a.uddf").dives
        let again = try DiveImport.parse(Data(ImportFixtures.uddf.utf8), fileName: "a.uddf").dives
        let split = ImportDeduplication.split(again, existing: first)
        #expect(split.new.isEmpty)
        #expect(split.duplicates.count == 2)
    }

    @Test func differentTimesOrDepthsAreNew() {
        var a = SampleDives.morningReef
        var b = SampleDives.morningReef
        b.id = UUID()
        b.startTime = a.startTime.addingTimeInterval(90)
        #expect(ImportDeduplication.isDuplicate(a, b))
        b.details.maxDepthMeters = 30
        #expect(!ImportDeduplication.isDuplicate(a, b))
        b.details.maxDepthMeters = a.details.maxDepthMeters
        b.startTime = a.startTime.addingTimeInterval(3600)
        #expect(!ImportDeduplication.isDuplicate(a, b))
        a.source = .diveComputer(DiveComputerInfo(vendor: "V", model: "M", fingerprint: "x"))
        b.source = .diveComputer(DiveComputerInfo(vendor: "V", model: "M", fingerprint: "x"))
        #expect(ImportDeduplication.isDuplicate(a, b))
    }

    @Test func duplicatesWithinOneFileAreCollapsed() {
        let dive = SampleDives.morningReef
        var copy = dive
        copy.id = UUID()
        let split = ImportDeduplication.split([dive, copy], existing: [])
        #expect(split.new.count == 1)
    }
}
