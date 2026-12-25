import Foundation
import Testing
@testable import PelagicKit

/// A page typed out as it looks: each line is a line on the page, and two or
/// more spaces separate pieces of text, placed by their column (100 wide).
/// "~" in front of a piece marks handwriting the reader wasn't sure of.
private func page(_ layout: String) -> PaperPage {
    var texts: [PaperText] = []
    for (row, line) in layout.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
        var column = 0
        var piece = ""
        var start = 0
        func flush() {
            let trimmed = piece.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty {
                let unsure = trimmed.hasPrefix("~")
                let text = unsure ? String(trimmed.dropFirst()) : trimmed
                texts.append(PaperText(text, x: Double(start) / 100, y: Double(row) * 0.03, width: Double(text.count) / 100, height: 0.02, confidence: unsure ? 0.3 : 1))
            }
            piece = ""
        }
        for character in line {
            if character != " ", piece.hasSuffix("  ") || piece.isEmpty || piece.allSatisfy({ $0 == " " }) {
                flush()
                start = column
            }
            piece.append(character)
            column += 1
        }
        flush()
    }
    return PaperPage(texts: texts)
}

private func utc(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }
private let now = utc("2026-12-24T12:00:00Z")

private func read(_ layouts: String..., units: UnitPreferences = .metric, dayFirst: Bool = true) -> [PaperLogDraft] {
    PaperLogParser.drafts(from: layouts.map(page), units: units, dayFirst: dayFirst, now: now)
}

private func close(_ a: Double?, _ b: Double, _ tolerance: Double = 0.02) -> Bool {
    a.map { abs($0 - b) <= tolerance } ?? false
}

/// What Apple's text recognition returned for a page: "x y w h | best | second | third".
private func recognised(_ lines: String, aspect: Double = 0.75) -> PaperPage {
    PaperPage(texts: lines.split(separator: "\n").map { line in
        let parts = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        let box = parts[0].split(separator: " ").compactMap { Double($0) }
        return PaperText(parts[1], x: box[0], y: box[1], width: box[2], height: box[3], alternatives: Array(parts.dropFirst(2)))
    }, aspect: aspect)
}

struct PaperLogValueTests {
    typealias V = PaperLogValues

    @Test func repairsLettersReadAsDigits() {
        #expect(V.repairDigits("l8.5 m") == "18.5 m")
        #expect(V.repairDigits("3OOO psi") == "3000 psi")
        #expect(V.repairDigits("1O:3O") == "10:30")
        #expect(V.repairDigits("2O/O5/2O19") == "20/05/2019")
        #expect(V.repairDigits("1Om") == "10m")
        #expect(V.repairDigits("Blue Hole 2") == "Blue Hole 2")
        #expect(V.repairDigits("12 Oct 2019") == "12 Oct 2019")
        #expect(V.repairDigits("SS Thistlegorm") == "SS Thistlegorm")
    }

    @Test func readsMeasures() {
        #expect(V.length("18,5 m") == .init(value: 18.5, unit: .meters))
        #expect(V.length("60'") == .init(value: 60, unit: .feet))
        #expect(V.length("60ft") == .init(value: 60, unit: .feet))
        #expect(V.length("18") == .init(value: 18, unit: nil))
        #expect(V.length("45 min") == nil)
        #expect(V.length("200 bar") == nil)
        #expect(V.length("10:30") == nil)
        #expect(V.length("12/05/2019") == nil)
        #expect(V.temperature("28°C") == .init(value: 28, unit: .celsius))
        #expect(V.temperature("82 F") == .init(value: 82, unit: .fahrenheit))
        #expect(V.temperature("28°") == .init(value: 28, unit: nil))
        #expect(V.temperature("28 m") == nil)
        #expect(V.weight("14 lbs") == .init(value: 14, unit: .pounds))
        #expect(V.pressure("3,000 psi") == .init(value: 3000, unit: .psi))
        #expect(V.pressure("200bar") == .init(value: 200, unit: .bar))
    }

    @Test func readsPressurePairs() {
        let bar = V.pressurePair("200-50 bar")
        #expect(bar?.start == 200 && bar?.end == 50 && bar?.unit == .bar)
        let psi = V.pressurePair("3,000 psi / 500 psi")
        #expect(psi?.start == 3000 && psi?.end == 500 && psi?.unit == .psi)
        let bare = V.pressurePair("210 → 60")
        #expect(bare?.start == 210 && bare?.end == 60 && bare?.unit == nil)
        #expect(V.pressurePair("12/05/2019") == nil)
        #expect(V.pressurePair("50-200") == nil)
    }

    @Test func readsClockTimes() {
        #expect(V.clock("10:30 am") == .init(hour: 10, minute: 30))
        #expect(V.clock("2.15pm") == .init(hour: 14, minute: 15))
        #expect(V.clock("14h05") == .init(hour: 14, minute: 5))
        #expect(V.clock("09:15") == .init(hour: 9, minute: 15))
        #expect(V.clock("10:30") == .init(hour: 10, minute: 30, halfOfDayUnknown: true))
        #expect(V.clock("12:10 am") == .init(hour: 0, minute: 10))
        #expect(V.clock("0930") == nil)
        #expect(V.clock("0930", bareDigits: true) == .init(hour: 9, minute: 30))
        #expect(V.clock("25:10") == nil)
    }

    @Test func readsDurations() {
        #expect(V.duration("45") == 2700)
        #expect(V.duration("45 min") == 2700)
        #expect(V.duration("45'") == 2700)
        #expect(V.duration("1:05") == 3900)
        #expect(V.duration("1h05") == 3900)
        #expect(V.duration("1 hr 5 min") == 3900)
        #expect(V.duration("52:30") == 3150)
        #expect(V.duration("200 bar") == nil)
        #expect(V.duration("18.5") == nil)
    }

    @Test func readsDates() {
        func date(_ text: String, labelled: Bool = true) -> V.PaperDate? { V.date(text, labelled: labelled, currentYear: 2026)?.date }
        #expect(date("12 May 2019") == .known(year: 2019, month: 5, day: 12))
        #expect(date("May 12th, '19") == .known(year: 2019, month: 5, day: 12))
        #expect(date("12-Sept-98") == .known(year: 1998, month: 9, day: 12))
        #expect(date("2019-05-12") == .known(year: 2019, month: 5, day: 12))
        #expect(date("12/5/19") == .numeric(first: 12, second: 5, year: 2019))
        #expect(date("12 05 2019") == .numeric(first: 12, second: 5, year: 2019))
        #expect(date("12.5") == .numeric(first: 12, second: 5, year: nil))
        #expect(date("12 May") == .known(year: nil, month: 5, day: 12))
        #expect(date("45/13/19") == nil)
        // Without a "Date" label only a full date counts.
        #expect(date("12.5", labelled: false) == nil)
        #expect(date("12 May", labelled: false) == nil)
        #expect(date("12 05 2019", labelled: false) == nil)
    }

    @Test func readsGas() {
        #expect(V.gas("EAN32", labelled: false) == .nitrox(32))
        #expect(V.gas("Nitrox 36%", labelled: false) == .nitrox(36))
        #expect(V.gas("32", labelled: true) == .nitrox(32))
        #expect(V.gas("32", labelled: false) == nil)
        #expect(V.gas("Air", labelled: true) == .air)
        #expect(V.gas("Air temp 28", labelled: true) == nil)
    }
}

struct PaperLogFormTests {
    /// Labels and values in one line each, as when the reader joins them.
    @Test func readsAFormWithValuesBesideLabels() throws {
        let drafts = read("""
        Dive No: 45                    Date: 25/03/2019
        Dive Site: Sample Reef (placeholder)
        Location: Sample Bay           Country: Placeholderland
        Time In: 10:30                 Time Out: 11:17
        Max. Depth: 18,5 m             Avg Depth: 11 m
        Start: 200 bar                 End: 60 bar
        Visibility: 20 m               Weight: 6 kg
        Air Temp: 31°C                 Water Temp: 28°C
        Gas: EAN32                     Surface Interval: 1:20
        Buddy: Alex Sample, Sam Placeholder
        Divemaster: Kim Example
        Notes: Two turtles on the wall
        and an eagle ray at depth 12 m.
        """)
        let draft = try #require(drafts.first)
        #expect(drafts.count == 1)
        let dive = draft.dive
        #expect(dive.manualNumber == 45)
        #expect(dive.startTime == utc("2019-03-25T10:30:00Z"))
        #expect(dive.timeZoneIdentifier == "UTC")
        #expect(dive.location.siteName == "Sample Reef (placeholder)")
        #expect(dive.location.region == "Sample Bay")
        #expect(dive.location.country == "Placeholderland")
        #expect(dive.details.durationSeconds == 2820)
        #expect(dive.details.maxDepthMeters == 18.5)
        #expect(dive.details.averageDepthMeters == 11)
        #expect(dive.details.surfaceIntervalOverrideSeconds == 4800)
        #expect(dive.gas.primary?.startPressureBar == 200)
        #expect(dive.gas.primary?.endPressureBar == 60)
        #expect(dive.gas.primary?.mix == .nitrox(32))
        #expect(dive.environment.visibilityMeters == 20)
        #expect(dive.environment.airTemperatureCelsius == 31)
        #expect(dive.environment.bottomTemperatureCelsius == 28)
        #expect(dive.gear.weightKilograms == 6)
        #expect(dive.people.buddies == ["Alex Sample", "Sam Placeholder"])
        #expect(dive.people.guide == "Kim Example")
        #expect(dive.notes.text == "Two turtles on the wall\nand an eagle ray at depth 12 m.")
        #expect(dive.source.fileInfo?.format == .paperLog)
        #expect(draft.doubts.isEmpty)
        #expect(draft.leftover.isEmpty)
    }

    /// Printed boxes with the handwriting under each label, imperial.
    @Test func readsAFormWithValuesBelowLabels() throws {
        let drafts = read("""
        DIVE NO.       DATE             DIVE SITE
        12             6/14/2015        Sample Wall
        TIME IN        TIME OUT         BOTTOM TIME        DEPTH (FT)
        2:05 pm        2:50 pm          41                 72
        PSI START      PSI END          VISIBILITY
        3000           700              60 ft
        CUMULATIVE TIME                 TIME TO DATE
        9:40                            10:21
        """, units: .imperial, dayFirst: false)
        let draft = try #require(drafts.first)
        #expect(drafts.count == 1)
        #expect(draft.dive.manualNumber == 12)
        #expect(draft.dive.startTime == utc("2015-06-14T14:05:00Z"))
        #expect(draft.dive.location.siteName == "Sample Wall")
        #expect(draft.dive.details.durationSeconds == 2700)
        #expect(draft.dive.details.bottomTimeSeconds == 2460)
        #expect(close(draft.dive.details.maxDepthMeters, 21.95))
        #expect(close(draft.dive.gas.primary?.startPressureBar, 206.84))
        #expect(close(draft.dive.gas.primary?.endPressureBar, 48.26))
        #expect(close(draft.dive.environment.visibilityMeters, 18.29))
        #expect(draft.doubts.isEmpty)
    }

    /// Values above their labels, on a ruled line.
    @Test func readsValuesAboveLabels() throws {
        let draft = try #require(read("""
        3 June 2018                Sample Pinnacle
        Date                       Dive Site

        22 m                       39 min
        Max Depth                  Dive Time
        """).first)
        #expect(draft.dive.startTime == utc("2018-06-03T12:00:00Z"))
        #expect(draft.dive.location.siteName == "Sample Pinnacle")
        #expect(draft.dive.details.maxDepthMeters == 22)
        #expect(draft.dive.details.durationSeconds == 2340)
        #expect(draft.doubts == [.time: .missing])
    }

    @Test func blankLinesAndPrintedUnitsAroundAValue() throws {
        let draft = try #require(read("""
        Date: ______ 9 May 2020
        Depth ________ ft     60
        Dive time: ____ 38 min
        """).first)
        #expect(close(draft.dive.details.maxDepthMeters, 18.29))
        #expect(draft.dive.details.durationSeconds == 2280)
    }

    @Test func splitsAPageWithSeveralForms() throws {
        let form = { (n: Int, date: String, site: String, depth: Int) in """
        Dive Site: \(site)
        Dive No. \(n)              Date: \(date)
        Depth: \(depth) m           Dive time: 40 min

        """ }
        let drafts = read(form(1, "13/2/2020", "Sample North", 12) + "\n" + form(2, "14/2/2020", "Sample South", 24) + "\n" + form(3, "15/2/2020", "Sample East", 30))
        #expect(drafts.map(\.dive.manualNumber) == [1, 2, 3])
        #expect(drafts.map(\.dive.location.siteName) == ["Sample North", "Sample South", "Sample East"])
        #expect(drafts.map(\.dive.details.maxDepthMeters) == [12, 24, 30])
    }

    @Test func splitsFacingPages() {
        let drafts = read("""
        Dive Site: Sample North                           Dive Site: Sample South
        Date: 13/2/2020                                   Date: 14/2/2020
        Depth: 12 m      Time in: 09:00                   Depth: 24 m      Time in: 14:00
        Notes: calm                                       Notes: some current
        """)
        #expect(drafts.map(\.dive.location.siteName) == ["Sample North", "Sample South"])
        #expect(drafts.map(\.dive.details.maxDepthMeters) == [12, 24])
        #expect(drafts.map(\.dive.notes.text) == ["calm", "some current"])
        #expect(drafts.map(\.dive.startTime) == [utc("2020-02-13T09:00:00Z"), utc("2020-02-14T14:00:00Z")])
    }

    @Test func readsATableWithOneDivePerRow() {
        let drafts = read("""
        No    Date          Site                    Depth (m)    Time    Start    End    Buddy
        101   20/7/2021     Sample North            18           45      200      50     Alex
        102   20/7/2021     Sample South            12.5         52      210      70     Sam
        103   21/7/2021     Sample East             31           38      200      60     Alex
        """)
        #expect(drafts.map(\.dive.manualNumber) == [101, 102, 103])
        #expect(drafts.map(\.dive.location.siteName) == ["Sample North", "Sample South", "Sample East"])
        #expect(drafts.map(\.dive.details.maxDepthMeters) == [18, 12.5, 31])
        #expect(drafts.map(\.dive.details.durationSeconds) == [2700, 3120, 2280])
        #expect(drafts.map(\.dive.gas.primary?.endPressureBar) == [50, 70, 60])
        #expect(drafts.map(\.dive.people.buddies) == [["Alex"], ["Sam"], ["Alex"]])
        // No times: noon, then an hour later on the same day.
        #expect(drafts.map(\.dive.startTime) == [utc("2021-07-20T12:00:00Z"), utc("2021-07-20T13:00:00Z"), utc("2021-07-21T12:00:00Z")])
        #expect(drafts.allSatisfy { $0.doubts == [.time: .missing] })
    }

    /// The dive must show up even when its date can't be read.
    @Test func aTableRowWithAnUnreadableDateIsKept() throws {
        let drafts = read("""
        No    Date          Site                    Depth (m)    Time    Start    End
        2620/7/2021         Sample North            18           45      200      50
        27    21/7/2021     Sample South            12           52      210      70
                            (placeholder)
        """)
        #expect(drafts.count == 2)
        let first = try #require(drafts.first)
        #expect(first.needsDate)
        #expect(first.dive.details.maxDepthMeters == 18)
        #expect(drafts.last?.dive.location.siteName == "Sample South (placeholder)")
    }

    /// iOS 27.2 on the drawn sample table: columns run together, in one row
    /// even across the site and the depth.
    @Test func readsATableWithColumnsRunTogether() {
        let page = recognised("""
        0.035 0.080 0.047 0.019 | No. | No | o.
        0.098 0.082 0.063 0.013 | Date | Dat | ate
        0.299 0.082 0.078 0.015 | Dive Site | Dive Ste | Dive Sit
        0.557 0.082 0.092 0.016 | Depth (m) | Depth (m | Depth m)
        0.695 0.082 0.057 0.013 | Time | Tim | Tie
        0.787 0.084 0.060 0.011 | Start | Stat | Star
        0.891 0.082 0.046 0.015 | End | En | Ed
        0.034 0.136 0.454 0.024 | 2620/7/2021 Sample North | 26 20/7/2021 Sample North | 26 20/7/2021 Sample Nort
        0.555 0.136 0.040 0.019 | 18 | 8 | 1
        0.701 0.138 0.236 0.015 | 45 200 50 | 45 20050 | 45200 50
        0.034 0.196 0.463 0.024 | 27 21/7/2021 Sample South | 2721/7/2021 Sample South | 27 21/7/2021 sample South
        0.526 0.198 0.072 0.015 | 12 | 2 | 1
        0.695 0.198 0.052 0.017 | 52 | 2 | 5
        0.793 0.195 0.147 0.023 | 210 70 | 21070 | 210 70
        0.034 0.256 0.560 0.024 | 28 22/7/2021 Sample East 31 | 2822/7/2021 Sample East 31 | 28 22/7/2021 Sample East31
        0.695 0.256 0.043 0.017 | 38 | 8 | 3
        0.796 0.257 0.141 0.016 | 200 60 | 20060 | 20 60
        """)
        let dives = PaperLogParser.drafts(from: [page], units: .imperial, dayFirst: false, now: now).map(\.dive)
        #expect(dives.map(\.manualNumber) == [26, 27, 28])
        #expect(dives.map(\.location.siteName) == ["Sample North", "Sample South", "Sample East"])
        #expect(dives.map(\.details.maxDepthMeters) == [18, 12, 31])
        #expect(dives.map(\.details.durationSeconds) == [2700, 3120, 2280])
        #expect(dives.map(\.gas.primary?.startPressureBar) == [200, 210, 200])
        #expect(dives.map(\.gas.primary?.endPressureBar) == [50, 70, 60])
    }

    /// A name that runs under the next heading is only taken back when it was
    /// read in one piece with the rest of the name.
    @Test func keepsWordsWrittenInANumberColumnApartFromTheSite() {
        let page = recognised("""
        0.035 0.080 0.047 0.019 | No.
        0.098 0.082 0.063 0.013 | Date
        0.299 0.082 0.078 0.015 | Dive Site
        0.557 0.082 0.092 0.016 | Depth (m)
        0.695 0.082 0.057 0.013 | Time
        0.034 0.136 0.454 0.024 | 26 20/7/2021 Sample North
        0.555 0.136 0.080 0.019 | shallow
        0.701 0.138 0.040 0.015 | 45
        0.034 0.196 0.463 0.024 | 27 21/7/2021 Sample South
        0.526 0.198 0.072 0.015 | 12
        0.695 0.198 0.052 0.017 | 52
        """)
        let drafts = PaperLogParser.drafts(from: [page], units: .metric, dayFirst: true, now: now)
        #expect(drafts.map(\.dive.location.siteName) == ["Sample North", "Sample South"])
        #expect(drafts.map(\.dive.details.maxDepthMeters) == [nil, 12])
        #expect(drafts.first?.leftover == ["shallow"])
    }

    /// iOS 27 on the drawn page: "Reef" has no better guess than "Reet".
    @Test func putsAMisreadSiteWordRightAndMarksIt() throws {
        let page = recognised("0.06 0.10 0.60 0.02 | Date: 25/03/2019 Dive Site: Sample Reet | Date: 25/03/2019 Dive Site: sample Reet")
        let draft = try #require(PaperLogParser.drafts(from: [page], units: .metric, dayFirst: true, now: now).first)
        #expect(draft.dive.location.siteName == "Sample Reef")
        #expect(draft.doubts[.site] == .corrected)
    }

    @Test func usesTheReadersSecondGuess() throws {
        var table = page("""
        No    Date          Site                    Depth (m)    Time    Start    End
        2620/7/2021 sample North                    18           45      200      50
        27    21/7/2021     Sample South            12           52      210      70
        """)
        let row = try #require(table.texts.firstIndex { $0.text.hasPrefix("2620") })
        table.texts[row].alternatives = ["26 20/7/2021 Sample North"]
        let first = try #require(PaperLogParser.drafts(from: [table], units: .metric, dayFirst: true, now: now).first)
        #expect(first.dive.manualNumber == 26)
        #expect(first.dive.startTime == utc("2021-07-20T12:00:00Z"))
        #expect(first.dive.location.siteName == "Sample North")

        typealias V = PaperLogValues
        #expect(V.bestReading("sample Reef", alternatives: ["sample Reel", "Sample Reef"], currentYear: 2026) == "Sample Reef")
        #expect(V.bestReading("Alex van Sample", alternatives: ["Alex van sample"], currentYear: 2026) == "Alex van Sample")
        #expect(V.bestReading("18 m", alternatives: ["16 m"], currentYear: 2026) == "18 m")
        #expect(V.weight("14 lOs") == .init(value: 14, unit: .pounds))
        #expect(V.weight("14 LOs") == .init(value: 14, unit: .pounds))
    }

    @Test func readsHandwritingWithoutLabels() throws {
        let drafts = read("""
        #7 Sample Cove 3 Aug 2016
        18m   45 min   200-50 bar   27°C
        saw an octopus

        #8 Sample Arch 4 Aug 2016
        60 ft   10:15-11:00   EAN32
        """)
        #expect(drafts.count == 2)
        let first = try #require(drafts.first)
        #expect(first.dive.manualNumber == 7)
        #expect(first.dive.location.siteName == "Sample Cove")
        #expect(first.dive.details.maxDepthMeters == 18)
        #expect(first.dive.details.durationSeconds == 2700)
        #expect(first.dive.gas.primary?.startPressureBar == 200)
        #expect(first.dive.environment.bottomTemperatureCelsius == 27)
        #expect(first.leftover == ["saw an octopus"])
        #expect(first.doubts[.maxDepth] == .inferred)
        let second = try #require(drafts.last)
        #expect(close(second.dive.details.maxDepthMeters, 18.29))
        #expect(second.dive.details.durationSeconds == 2700)
        #expect(second.dive.gas.primary?.mix == .nitrox(32))
    }

    @Test func wordsInSentencesAreNotLabels() throws {
        let draft = try #require(read("""
        Date: 1 July 2019     Depth: 15 m
        Depth was great and the guide showed us a seahorse
        """).first)
        #expect(draft.dive.details.maxDepthMeters == 15)
        #expect(draft.dive.people.guide.isEmpty)
        #expect(draft.leftover == ["Depth was great and the guide showed us a seahorse"])
    }

    /// A photo taken at an angle reads the same as a straight one.
    @Test func straightensASlantedPhoto() throws {
        let straight = page("""
        Date                Dive Site                 Depth
        3 June 2018         Sample Pinnacle           22 m
        Time In             Time Out                  Visibility
        09:15               09:58                     15 m
        """)
        let slant = 6 * Double.pi / 180, aspect = straight.aspect
        func turned(_ x: Double, _ y: Double) -> PaperPage.Point {
            let dx = (x - 0.5) * aspect, dy = y - 0.5
            return .init(x: (dx * cos(slant) - dy * sin(slant)) / aspect + 0.5, y: dx * sin(slant) + dy * cos(slant) + 0.5)
        }
        let lines = straight.texts.map { t in
            PaperPage.SlantedLine(text: t.text, confidence: 1, topLeft: turned(t.x, t.y), topRight: turned(t.x + t.width, t.y), bottomLeft: turned(t.x, t.y + t.height))
        }
        let draft = try #require(PaperLogParser.drafts(from: [PaperPage(lines: lines, aspect: aspect)], units: .metric, dayFirst: true, now: now).first)
        #expect(draft.dive.location.siteName == "Sample Pinnacle")
        #expect(draft.dive.details.maxDepthMeters == 22)
        #expect(draft.dive.details.durationSeconds == 2580)
        #expect(draft.dive.environment.visibilityMeters == 15)
    }

    @Test func pagesWithoutADiveGiveNothing() {
        #expect(read("My Logbook\nName: Alex Sample", "").isEmpty)
    }
}

struct PaperLogDoubtTests {
    @Test func dayAndMonthOrderComesFromTheScanThenTheDiver() {
        // 25/4 proves day first, whatever the diver's habit.
        let proved = read("Date: 3/4/2019  Depth: 10 m", "Date: 25/4/2019  Depth: 10 m", dayFirst: false)
        #expect(proved.map(\.dive.startTime) == [utc("2019-04-03T12:00:00Z"), utc("2019-04-25T12:00:00Z")])
        #expect(proved.allSatisfy { $0.doubts[.date] == nil })

        let printed = read("Date (mm/dd/yy): 3/4/19  Depth: 10 m")
        #expect(printed.first?.dive.startTime == utc("2019-03-04T12:00:00Z"))
        #expect(printed.first?.doubts[.date] == nil)

        let american = read("Date: 3/4/2019  Depth: 10 m", dayFirst: false)
        #expect(american.first?.dive.startTime == utc("2019-03-04T12:00:00Z"))
        #expect(american.first?.doubts[.date] == .dayOrMonth)
    }

    @Test func missingYearComesFromTheDiveBefore() {
        let drafts = read("Date: 30 May 2017  Depth: 10 m", "Date: 31 May  Depth: 12 m")
        #expect(drafts.last?.dive.startTime == utc("2017-05-31T12:00:00Z"))
        #expect(drafts.last?.doubts[.date] == .yearAssumed)
    }

    @Test func aDiveWithoutADateNeedsOne() throws {
        var draft = try #require(read("Depth: 18 m    Dive time: 40 min").first)
        #expect(draft.needsDate)
        var edited = draft.dive
        edited.startTime = utc("2018-01-05T12:00:00Z")
        draft.update(edited)
        #expect(!draft.needsDate)
        #expect(read("Date: 31/2/2019   Depth: 18 m").first?.needsDate == true)
    }

    @Test func unitsWithoutAWordOnThePage() throws {
        let metric = try #require(read("Date: 13/1/2019  Depth: 18").first)
        #expect(metric.dive.details.maxDepthMeters == 18)
        #expect(metric.doubts[.maxDepth] == .unitAssumed)

        let feet = try #require(read("Date: 13/1/2019  Depth: 85").first)
        #expect(close(feet.dive.details.maxDepthMeters, 25.91))
        #expect(feet.doubts[.maxDepth] == .unitAssumed)

        // Another page says feet, so this one is feet too, with no doubt.
        let shared = read("Date: 13/1/2019  Depth: 40", "Date: 14/1/2019  Depth: 55 ft")
        #expect(close(shared.first?.dive.details.maxDepthMeters, 12.19))
        #expect(shared.first?.doubts[.maxDepth] == nil)

        // "m/ft" printed on the form says nothing.
        #expect(read("Date: 13/1/2019  Depth (m/ft): 18").first?.doubts[.maxDepth] == .unitAssumed)
    }

    @Test func pressureUnitsFollowTheNumbers() throws {
        let psi = try #require(read("Date: 13/1/2019  Depth: 18 m  Start: 3000  End: 500").first)
        #expect(close(psi.dive.gas.primary?.endPressureBar, 34.47))
        #expect(psi.doubts[.startPressure] == nil)
        let bar = try #require(read("Date: 13/1/2019  Depth: 18 m  Start: 200  End: 50", units: .imperial).first)
        #expect(bar.dive.gas.primary?.startPressureBar == 200)
        #expect(bar.doubts[.startPressure] == nil)
    }

    @Test func temperaturesFollowTheNumbers() {
        #expect(close(read("Date: 13/1/2019  Depth: 60 ft  Water temp: 82").first?.dive.environment.bottomTemperatureCelsius, 27.78))
        #expect(read("Date: 13/1/2019  Depth: 60 ft  Water temp: 27", units: .imperial).first?.dive.environment.bottomTemperatureCelsius == 27)
    }

    @Test func timeOfDayAndDuration() throws {
        // 2:30 is the afternoon, but worth a look; 12:40 to 1:25 crosses noon.
        let afternoon = try #require(read("Date: 13/1/2019  Time in: 2:30  Dive time: 40 min  Depth: 9 m").first)
        #expect(afternoon.dive.startTime == utc("2019-01-13T14:30:00Z"))
        #expect(afternoon.doubts[.time] == .amOrPm)
        #expect(read("Date: 13/1/2019  Time in: 12:40  Time out: 1:25  Depth: 9 m").first?.dive.details.durationSeconds == 2700)

        let disagree = try #require(read("Date: 13/1/2019  Time in: 10:00  Time out: 11:00  Dive time: 40 min  Depth: 9 m").first)
        #expect(disagree.dive.details.durationSeconds == 2400)
        #expect(disagree.doubts[.duration] == .unlikely)

        let bottomOnly = try #require(read("Date: 13/1/2019  Time in: 10:00  Bottom time: 38  Depth: 9 m").first)
        #expect(bottomOnly.dive.details.durationSeconds == 2280)
        #expect(bottomOnly.doubts[.duration] == .inferred)
    }

    @Test func hardToReadAndUnlikelyValuesAreMarked() throws {
        let draft = try #require(read("Date:  ~13/1/2019    Depth:  185 m").first)
        #expect(draft.doubts[.date] == .unclear)
        #expect(draft.doubts[.maxDepth] == .unlikely)
        #expect(read("Date: 13/1/2027  Depth: 18 m").first?.doubts[.date] == .unlikely)
    }

    @Test func changingAFieldSettlesOnlyThatDoubt() throws {
        var draft = try #require(read("Date: 3/4/2019  Depth: 18").first)
        var edited = draft.dive
        edited.details.maxDepthMeters = 17
        draft.update(edited)
        #expect(draft.doubts[.maxDepth] == nil)
        #expect(draft.doubts[.date] == .dayOrMonth)
        edited.startTime = utc("2019-04-03T09:00:00Z")
        draft.update(edited)
        #expect(draft.doubts[.time] == nil)
        #expect(draft.doubts[.date] == .dayOrMonth)
        draft.confirmDate()
        #expect(draft.doubts[.date] == nil)
    }

    @Test func leftoverTextCanGoToTheNotes() throws {
        var draft = try #require(read("Date: 1 July 2019   Depth: 15 m\nsaw an octopus").first)
        draft.addLeftoverToNotes("saw an octopus")
        #expect(draft.leftover.isEmpty)
        #expect(draft.dive.notes.text == "saw an octopus")
    }
}

private struct FixedReader: PaperPageReader {
    var pages: [Data: PaperPage]
    func read(_ image: Data) async throws -> PaperPage {
        guard let page = pages[image] else { throw CocoaError(.fileReadCorruptFile) }
        return page
    }
}

@MainActor
struct PaperLogScanTests {
    private final class Log {
        var dives: [DiveLog] = []
        var error: (any Error)?
    }

    private func scan(_ layouts: [String], log: Log) -> (PaperLogScan, [Data]) {
        let images = layouts.indices.map { Data([UInt8($0)]) }
        let reader = FixedReader(pages: Dictionary(uniqueKeysWithValues: zip(images, layouts.map(page))))
        let scan = PaperLogScan(reader: reader, units: .metric, dayFirst: true, existingDives: { log.dives }, saveDives: {
            if let error = log.error { throw error }
            log.dives += $0
        }, now: { now })
        return (scan, images)
    }

    @Test func savesOnlyCheckedDives() async throws {
        let log = Log()
        let (scan, images) = scan(["Dive No: 7   Date: 13/1/2019   Depth: 18 m", "Date: 14/1/2019   Depth: 20 m", "A drawing"], log: log)
        scan.read(images + [Data("damaged".utf8)])
        await scan.waitUntilIdle()
        #expect(scan.phase == .review)
        #expect(scan.drafts.count == 2)
        #expect(scan.emptyPages == [2, 3])

        scan.save()
        #expect(log.dives.isEmpty)

        let first = try #require(scan.nextToCheck())
        scan.markChecked(first)
        let second = try #require(scan.nextToCheck(after: first))
        scan.skip(second)
        #expect(scan.nextToCheck(after: second) == nil)
        scan.save()
        #expect(scan.phase == .saved(1))
        // Numbered by date like every import; the paper number is kept aside.
        #expect(log.dives.first?.manualNumber == nil)
        #expect(log.dives.first?.source.fileInfo?.sourceDiveNumber == 7)
        #expect(scan.pages.isEmpty)
    }

    @Test func aDiveWithoutADateCannotBeChecked() async throws {
        let (scan, images) = scan(["Depth: 18 m   Dive time: 40 min"], log: Log())
        scan.read(images)
        await scan.waitUntilIdle()
        let id = try #require(scan.nextToCheck())
        scan.markChecked(id)
        #expect(scan.checked.isEmpty)
        scan.change(id) { $0.confirmDate() }
        scan.markChecked(id)
        #expect(scan.checked.count == 1)
    }

    @Test func aFailedSaveKeepsTheReview() async throws {
        let log = Log()
        log.error = CocoaError(.fileWriteOutOfSpace)
        let (scan, images) = scan(["Date: 13/1/2019   Depth: 18 m"], log: log)
        scan.read(images)
        await scan.waitUntilIdle()
        scan.markChecked(try #require(scan.nextToCheck()))
        scan.save()
        guard case .saveFailed = scan.phase else { Issue.record("Expected saveFailed"); return }
        scan.backToReview()
        #expect(scan.checked.count == 1)
    }

    @Test func nothingFound() async {
        let (scan, images) = scan(["A drawing"], log: Log())
        scan.read(images)
        await scan.waitUntilIdle()
        #expect(scan.phase == .nothingFound)
    }

    @Test func marksDivesAlreadyLoggedAndFillsKnownSites() async throws {
        let log = Log()
        var logged = DiveLog(startTime: utc("2019-01-13T02:30:00Z"), timeZoneIdentifier: "Asia/Manila") // 10:30 there
        logged.details.maxDepthMeters = 18.3
        logged.location = DiveLocation(siteName: "Sample North", coordinate: Coordinate(latitude: 10, longitude: 120), country: "Placeholderland")
        log.dives = [logged]
        let (scan, images) = scan([
            "Date: 13/1/2019   Depth: 18 m   Site: sample north",
            "Date: 13/1/2019   Depth: 25 m",
            "Date: 13/1/2019   Depth: 18 m   Time in: 15:00",
        ], log: log)
        scan.read(images)
        await scan.waitUntilIdle()
        #expect(scan.drafts.map(\.mayBeLogged) == [true, false, false])
        #expect(scan.drafts.first?.dive.location.coordinate == Coordinate(latitude: 10, longitude: 120))
    }

    @Test func knowsALoggedSiteWithOneLetterMisread() async throws {
        let log = Log()
        let pin = Coordinate(latitude: 10, longitude: 120)
        func logged(_ name: String, _ pin: Coordinate? = nil) -> DiveLog {
            var dive = DiveLog(startTime: utc("2018-01-13T02:30:00Z"))
            dive.location = DiveLocation(siteName: name, coordinate: pin)
            return dive
        }
        // "Sample Reet" is this diver's own spelling and wins over the fix.
        log.dives = [logged("Sample Kelpie", pin), logged("Sample Reet"), logged("Placeholder 1")]
        let (scan, images) = scan([
            "Date: 13/1/2019   Depth: 18 m   Site: Sample Kelpic",
            "Date: 14/1/2019   Depth: 18 m   Site: Sample Reet",
            "Date: 15/1/2019   Depth: 18 m   Site: Placeholder 2",
        ], log: log)
        scan.read(images)
        await scan.waitUntilIdle()
        #expect(scan.drafts.map(\.dive.location.siteName) == ["Sample Kelpie", "Sample Reet", "Placeholder 2"])
        #expect(scan.drafts.map { $0.doubts[.site] } == [.corrected, .corrected, nil])
        #expect(scan.drafts.first?.dive.location.coordinate == pin)
    }

    @Test func dateOrderFollowsTheLocale() {
        #expect(!PaperLogScan.dayFirst(in: Locale(identifier: "en_US")))
        #expect(PaperLogScan.dayFirst(in: Locale(identifier: "en_GB")))
        #expect(PaperLogScan.dayFirst(in: Locale(identifier: "de_DE")))
        #expect(!PaperLogScan.dayFirst(DateTimePreferences(dateOrder: .monthDayYear), locale: Locale(identifier: "en_GB")))
    }
}

struct PaperLogNamesTests {
    @Test(arguments: [("Sample Reet", "Sample Reef"), ("SAMPLE REET", "SAMPLE REEF"), ("Wa1l", nil), ("Sample Waii", nil), ("North Wail", "North Wall"),
                      ("Sample Reef", nil), ("Sample Cove", nil), ("Sample Cave", nil), ("Hale", nil), ("Sample", nil), ("", nil)] as [(String, String?)])
    func fixesOneLookalikeLetterInASiteWord(_ read: String, _ expected: String?) {
        #expect(PaperLogNames.fixingSiteWords(read) == expected)
    }

    @Test func matchesNamesOneLetterApart() {
        #expect(PaperLogNames.isOneLetterApart("Sample Kelpic", "sample kelpie"))
        #expect(PaperLogNames.isOneLetterApart("Sample Kelpe", "Sample Kelppe"))
        #expect(PaperLogNames.isOneLetterApart("Sample Kelpi", "Sample Kelpie"))
        #expect(!PaperLogNames.isOneLetterApart("Sample East", "Sample West"))
        #expect(!PaperLogNames.isOneLetterApart("Wreck 1", "Wreck 2"))
        #expect(!PaperLogNames.isOneLetterApart("Site2021", "Site2022"))
        #expect(!PaperLogNames.isOneLetterApart("Bay A", "Bay B"))
        #expect(!PaperLogNames.isOneLetterApart("Sample Kelpie", "Sample Kelpie"))
    }

    @Test func staysOutOfItWhenTwoLoggedSitesAreClose() {
        #expect(PaperLogNames.misread("Sample Karn", among: ["Sample Barn", "Sample Kern"]) == nil)
        #expect(PaperLogNames.misread("Sample Karn", among: ["Sample Barn", "Other"]) == "Sample Barn")
    }
}
