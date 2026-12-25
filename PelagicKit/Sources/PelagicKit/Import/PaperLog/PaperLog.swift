import Foundation

/// One piece of text found on a photo of a logbook page: a word or a line.
/// Positions are fractions of the page, from its top left corner.
public struct PaperText: Codable, Sendable, Equatable {
    public var text: String
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    /// How sure the reader is, 0 to 1.
    public var confidence: Double
    /// The reader's next best guesses, best first.
    public var alternatives: [String]

    public init(_ text: String, x: Double, y: Double, width: Double, height: Double, confidence: Double = 1, alternatives: [String] = []) {
        self.text = text
        self.alternatives = alternatives
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.confidence = confidence
    }

    var right: Double { x + width }
    var bottom: Double { y + height }
    var midX: Double { x + width / 2 }
    var midY: Double { y + height / 2 }
}

/// Everything read from one page.
public struct PaperPage: Codable, Sendable, Equatable {
    public var texts: [PaperText]
    /// Page width divided by its height, to compare sideways and downward gaps.
    public var aspect: Double

    public init(texts: [PaperText], aspect: Double = 0.75) {
        self.texts = texts
        self.aspect = aspect
    }
}

public extension PaperPage {
    /// A line as the reader found it, possibly on a slant. Corners are
    /// fractions of the photo from its top left.
    struct SlantedLine: Sendable, Equatable {
        public var text: String
        public var confidence: Double
        public var topLeft: Point
        public var topRight: Point
        public var bottomLeft: Point
        /// The reader's next best guesses, best first.
        public var alternatives: [String]

        public init(text: String, confidence: Double, topLeft: Point, topRight: Point, bottomLeft: Point, alternatives: [String] = []) {
            self.text = text
            self.alternatives = alternatives
            self.confidence = confidence
            self.topLeft = topLeft
            self.topRight = topRight
            self.bottomLeft = bottomLeft
        }
    }

    struct Point: Sendable, Equatable {
        public var x: Double
        public var y: Double
        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// Turns the page upright by the slant most lines share, so values line
    /// up with their labels on a photo taken at an angle.
    init(lines: [SlantedLine], aspect: Double) {
        // Same scale both ways before measuring angles.
        func scaled(_ p: Point) -> Point { Point(x: (p.x - 0.5) * aspect, y: p.y - 0.5) }
        let slants = lines.filter { $0.text.count >= 4 }.map { line in
            let a = scaled(line.topLeft), b = scaled(line.topRight)
            return atan2(b.y - a.y, b.x - a.x)
        }.sorted()
        let slant = slants.isEmpty ? 0 : slants[slants.count / 2]
        func upright(_ p: Point) -> Point {
            let q = scaled(p)
            return Point(x: (q.x * cos(slant) + q.y * sin(slant)) / aspect + 0.5, y: q.y * cos(slant) - q.x * sin(slant) + 0.5)
        }
        self.init(texts: lines.map { line in
            let a = upright(line.topLeft), b = upright(line.topRight), c = upright(line.bottomLeft)
            let top = (a.y + b.y) / 2
            return PaperText(line.text, x: min(a.x, c.x), y: top, width: max(0, b.x - a.x), height: max(0, c.y - a.y), confidence: line.confidence, alternatives: line.alternatives)
        }, aspect: aspect)
    }
}

/// A dive read from paper, waiting for the diver to check it.
public struct PaperLogDraft: Sendable, Equatable, Identifiable {
    /// What a page can say about a dive, in the order the review shows it.
    public enum Field: String, Sendable, CaseIterable, Hashable {
        case site, date, time, maxDepth, averageDepth, duration, startPressure, endPressure, gas, surfaceInterval,
             waterTemperature, surfaceTemperature, airTemperature, visibility, weight, buddies, guide, notes
    }

    /// Why a field needs a second look.
    public enum Doubt: String, Sendable, Hashable, CaseIterable {
        /// The page doesn't say, or it couldn't be read, and it matters.
        case missing
        /// The handwriting was hard to read.
        case unclear
        /// 03/04 could be March 4 or April 3.
        case dayOrMonth
        /// The page doesn't give the year; it was taken from the dive before.
        case yearAssumed
        /// Morning or afternoon isn't on the page.
        case amOrPm
        /// The page doesn't give the unit.
        case unitAssumed
        /// Worked out from another value (a bottom time standing in for the
        /// dive time) or picked by its unit, with no label next to it.
        case inferred
        /// A letter in the site's name looked misread and was put right.
        case corrected
        /// Unusual for a dive, or it disagrees with another value.
        case unlikely
    }

    public enum Status: Sendable, Equatable {
        case toCheck
        case checked
        /// The diver doesn't want this one.
        case skipped
    }

    public var dive: DiveLog
    /// Which scanned page it came from, counted from 0.
    public var page: Int
    public var doubts: [Field: Doubt]
    /// Text on the page that didn't fit any field, so nothing is lost.
    public var leftover: [String]
    /// A dive that looks the same is already in the log.
    public var mayBeLogged: Bool
    public var status: Status

    public var id: UUID { dive.id }
    /// A dive can't go in the log without its date.
    public var needsDate: Bool { doubts[.date] == .missing }

    public init(dive: DiveLog, page: Int = 0, doubts: [Field: Doubt] = [:], leftover: [String] = [], mayBeLogged: Bool = false, status: Status = .toCheck) {
        self.dive = dive
        self.page = page
        self.doubts = doubts
        self.leftover = leftover
        self.mayBeLogged = mayBeLogged
        self.status = status
    }

    /// Takes the diver's version, and drops the doubt on every field they changed.
    public mutating func update(_ edited: DiveLog) {
        let calendar = Self.calendar(for: dive)
        for field in Field.allCases where doubts[field] != nil {
            let changed = switch field {
            case .site: dive.location != edited.location || dive.title != edited.title
            case .date: !calendar.isDate(dive.startTime, inSameDayAs: edited.startTime)
            case .time: calendar.dateComponents([.hour, .minute], from: dive.startTime) != calendar.dateComponents([.hour, .minute], from: edited.startTime)
            case .maxDepth: dive.details.maxDepthMeters != edited.details.maxDepthMeters
            case .averageDepth: dive.details.averageDepthMeters != edited.details.averageDepthMeters
            case .duration: dive.details.durationSeconds != edited.details.durationSeconds
            case .startPressure: dive.gas.primary?.startPressureBar != edited.gas.primary?.startPressureBar
            case .endPressure: dive.gas.primary?.endPressureBar != edited.gas.primary?.endPressureBar
            case .gas: dive.gas.primary?.mix != edited.gas.primary?.mix
            case .surfaceInterval: dive.details.surfaceIntervalOverrideSeconds != edited.details.surfaceIntervalOverrideSeconds
            case .waterTemperature: dive.environment.bottomTemperatureCelsius != edited.environment.bottomTemperatureCelsius
            case .surfaceTemperature: dive.environment.surfaceTemperatureCelsius != edited.environment.surfaceTemperatureCelsius
            case .airTemperature: dive.environment.airTemperatureCelsius != edited.environment.airTemperatureCelsius
            case .visibility: dive.environment.visibilityMeters != edited.environment.visibilityMeters
            case .weight: dive.gear.weightKilograms != edited.gear.weightKilograms
            case .buddies: dive.people.buddies != edited.people.buddies
            case .guide: dive.people.guide != edited.people.guide
            case .notes: dive.notes != edited.notes
            }
            if changed { doubts[field] = nil }
        }
        dive = edited
    }

    /// The diver says the date shown is right (or has just picked it).
    public mutating func confirmDate() { doubts[.date] = nil }

    /// Moves a leftover line into the notes.
    public mutating func addLeftoverToNotes(_ line: String) {
        guard let index = leftover.firstIndex(of: line) else { return }
        leftover.remove(at: index)
        dive.notes.text = [dive.notes.text, line].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    static func calendar(for dive: DiveLog) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = dive.timeZone
        return calendar
    }
}

/// Finds a scanned dive that is already in the log. Paper often leaves out
/// the time, so this compares the calendar day and whatever else both know,
/// more loosely than `ImportDeduplication`. It only warns: the diver decides.
public enum PaperLogMatching {
    static let timeTolerance: TimeInterval = 30 * 60
    static let depthTolerance = 1.0
    static let durationTolerance: TimeInterval = 3 * 60

    /// - Parameter timeKnown: false when the draft's time of day is made up.
    public static func looksTheSame(_ draft: DiveLog, timeKnown: Bool, _ logged: DiveLog) -> Bool {
        let a = clock(draft), b = clock(logged)
        guard a.year == b.year, a.month == b.month, a.day == b.day else { return false }
        if timeKnown {
            let minutes = abs((a.hour! * 60 + a.minute!) - (b.hour! * 60 + b.minute!))
            return Double(minutes) * 60 <= timeTolerance
        }
        var compared = false
        if let da = draft.details.maxDepthMeters, let db = logged.details.maxDepthMeters {
            guard abs(da - db) <= depthTolerance else { return false }
            compared = true
        }
        if let ta = draft.details.durationSeconds, let tb = logged.details.durationSeconds {
            guard abs(ta - tb) <= durationTolerance else { return false }
            compared = true
        }
        if compared { return true }
        let site = DiveSites.key(draft.location.siteName)
        return !site.isEmpty && site == DiveSites.key(logged.location.siteName)
    }

    private static func clock(_ dive: DiveLog) -> DateComponents {
        PaperLogDraft.calendar(for: dive).dateComponents([.year, .month, .day, .hour, .minute], from: dive.startTime)
    }
}
