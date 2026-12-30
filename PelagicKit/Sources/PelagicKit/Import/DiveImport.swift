import Foundation

public enum ImportError: Error, Equatable, Sendable {
    /// The file isn't one of the supported formats.
    case unknownFormat
    /// The file looks like a supported format but couldn't be read.
    case unreadable(String)
    /// The file was read but held no dives.
    case noDives
}

/// What an import produced, before anything is saved.
public struct ImportResult: Sendable, Equatable {
    public var format: ImportFormat
    public var dives: [DiveLog]
    /// Things the user may want to know (skipped entries, guessed units).
    public var warnings: [String]

    public init(format: ImportFormat, dives: [DiveLog], warnings: [String] = []) {
        self.format = format
        self.dives = dives
        self.warnings = warnings
    }
}

/// One file format.
protocol DiveFileParser {
    static var format: ImportFormat { get }
    /// Cheap check on the first bytes / file name.
    static func canParse(_ data: Data, fileExtension: String) -> Bool
    static func parse(_ data: Data, importedAt: Date) throws -> ImportResult
}

/// Entry point for file import: detects the format and parses.
public enum DiveImport {
    static var parsers: [any DiveFileParser.Type] { [
        FITParser.self,
        UDDFParser.self,
        SubsurfaceParser.self,
        MacDiveParser.self,
        CSVDiveParser.self,
    ] }

    /// File extensions the import picker should accept.
    public static let fileExtensions = ["uddf", "udcf", "xml", "ssrf", "fit", "csv", "txt"]

    public static func detectFormat(_ data: Data, fileName: String) -> ImportFormat? {
        let ext = (fileName as NSString).pathExtension.lowercased()
        return parsers.first { $0.canParse(data, fileExtension: ext) }?.format
    }

    public static func parse(_ data: Data, fileName: String, importedAt: Date = .now) throws -> ImportResult {
        let ext = (fileName as NSString).pathExtension.lowercased()
        guard let parser = parsers.first(where: { $0.canParse(data, fileExtension: ext) }) else {
            throw ImportError.unknownFormat
        }
        var result = try parser.parse(data, importedAt: importedAt)
        result.dives.sort { $0.startTime < $1.startTime }
        guard !result.dives.isEmpty else { throw ImportError.noDives }
        return result
    }

    /// Imported dives as they go into the log: numbered by date like every
    /// other dive, so a dive older than the rest takes its place in the
    /// order and later dives shift up by one. The number the dive computer
    /// gave it is kept on the import record (`FileImportInfo.sourceDiveNumber`)
    /// rather than pinned as the log number.
    public static func forLogging(_ dives: [DiveLog]) -> [DiveLog] {
        dives.map { dive in
            var dive = dive
            if case .file(var info) = dive.source {
                info.sourceDiveNumber = info.sourceDiveNumber ?? dive.manualNumber
                dive.source = .file(info)
            }
            dive.manualNumber = nil
            return dive
        }
    }

    /// First bytes as text, for sniffing XML root elements.
    static func head(_ data: Data, bytes: Int = 4096) -> String {
        String(decoding: data.prefix(bytes), as: UTF8.self).lowercased()
    }
}

/// Finds imported dives that are already in the log, so importing the same
/// file twice doesn't double up.
///
/// Two dives match when their dive computer fingerprints match, or when they
/// start within 2 minutes of each other and (when both are known) their max
/// depths are within 1 m.
///
/// Different fingerprints rule a match out only between two downloads from
/// the same computer: each file format writes its own kind of fingerprint,
/// so the same dive can carry two.
///
/// Starts are compared as moments and, when either dive only has clock time
/// (zone "UTC"), also by the clock. A dive already moved to its place's time
/// zone (`DiveTimeZone`) must still match its copy fresh from the computer.
public enum ImportDeduplication {
    public static let startTolerance: TimeInterval = 120
    public static let depthTolerance = 1.0

    public static func isDuplicate(_ a: DiveLog, _ b: DiveLog) -> Bool {
        if let fa = a.source.computer?.fingerprint, let fb = b.source.computer?.fingerprint, !fa.isEmpty {
            if fa == fb { return true }
            if case .diveComputer(let ca) = a.source, case .diveComputer(let cb) = b.source,
               let serial = ca.serialNumber, serial == cb.serialNumber { return false }
        }
        guard startTogether(a, b) else { return false }
        if let da = a.details.maxDepthMeters, let db = b.details.maxDepthMeters {
            return abs(da - db) <= depthTolerance
        }
        return true
    }

    static func startTogether(_ a: DiveLog, _ b: DiveLog) -> Bool {
        if abs(a.startTime.timeIntervalSince(b.startTime)) <= startTolerance { return true }
        guard let za = a.timeZoneIdentifier, let zb = b.timeZoneIdentifier, za == "UTC" || zb == "UTC",
              let from = TimeZone(identifier: za), let to = TimeZone(identifier: zb) else { return false }
        let clock = DiveTimeZone.sameClockTime(a.startTime, from: from, to: to)
        return abs(clock.timeIntervalSince(b.startTime)) <= startTolerance
    }

    /// Splits imported dives into new ones and ones already logged.
    public static func split(_ imported: [DiveLog], existing: [DiveLog]) -> (new: [DiveLog], duplicates: [DiveLog]) {
        var new: [DiveLog] = []
        var duplicates: [DiveLog] = []
        for dive in imported {
            if existing.contains(where: { isDuplicate($0, dive) }) || new.contains(where: { isDuplicate($0, dive) }) {
                duplicates.append(dive)
            } else {
                new.append(dive)
            }
        }
        return (new, duplicates)
    }
}

// MARK: - Shared parsing helpers

enum ImportParsing {
    /// Parses the date formats dive apps use (ISO 8601 with or without zone,
    /// "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm"). Times without a zone are
    /// read in `zone` (local dive time).
    static func date(_ string: String, zone: TimeZone = TimeZone(identifier: "UTC")!) -> Date? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let iso = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime, .withFractionalSeconds], [.withInternetDateTime]] {
            iso.formatOptions = options
            if let date = iso.date(from: trimmed) { return date }
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        for pattern in ["yyyy-MM-dd'T'HH:mm:ss.SSS", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy/MM/dd HH:mm:ss", "yyyy/MM/dd HH:mm", "dd/MM/yyyy HH:mm", "MM/dd/yyyy HH:mm", "MM/dd/yyyy h:mm a", "yyyy-MM-dd"] {
            formatter.dateFormat = pattern
            if let date = formatter.date(from: trimmed) { return date }
        }
        return nil
    }

    /// Splits "24.3 m" / "207.0 bar" / "45:30 min" into number and unit.
    static func valueAndUnit(_ string: String) -> (Double, String)? {
        let trimmed = string.trimmingCharacters(in: .whitespaces)
        let parts = trimmed.split(separator: " ", maxSplits: 1).map(String.init)
        guard let first = parts.first else { return nil }
        let unit = parts.count > 1 ? parts[1].lowercased() : ""
        if first.contains(":") {
            // mm:ss
            let pieces = first.split(separator: ":").compactMap { Double($0) }
            guard pieces.count == 2 else { return nil }
            return (pieces[0] * 60 + pieces[1], "s")
        }
        guard let number = XElement.parseNumber(first.replacingOccurrences(of: "%", with: "")) else { return nil }
        return (number, first.hasSuffix("%") ? "%" : unit)
    }

    static func meters(_ value: Double, unit: String) -> Double {
        unit.hasPrefix("ft") || unit == "feet" ? UnitConversion.meters(fromFeet: value) : value
    }

    static func celsius(_ value: Double, unit: String) -> Double {
        switch unit {
        case "f", "°f": UnitConversion.celsius(fromFahrenheit: value)
        case "k": value - 273.15
        default: value
        }
    }

    static func bar(_ value: Double, unit: String) -> Double {
        switch unit {
        case "psi": UnitConversion.bar(fromPSI: value)
        case "pa": value / 100_000
        case "mbar": value / 1000
        default: value
        }
    }

    /// A dive's start time and the zone to show it in. Most dive files store
    /// local wall-clock time with no zone; those are kept as UTC wall-clock
    /// time with zone "UTC", so the dive shows the time the diver saw.
    static func localDate(_ string: String) -> (date: Date, timeZoneIdentifier: String?)? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasZone = trimmed.hasSuffix("Z") || trimmed.range(of: #"[+-]\d{2}:?\d{2}$"#, options: .regularExpression) != nil
        guard let date = date(trimmed) else { return nil }
        return (date, hasZone ? nil : "UTC")
    }

    /// Fills summary fields the file left out from the profile samples:
    /// max and average depth, duration, bottom time, bottom temperature, and the first
    /// tank's start and end pressure.
    static func completeFromSamples(_ dive: inout DiveLog) {
        let samples = dive.samples.sorted { $0.timeSeconds < $1.timeSeconds }
        guard samples.count > 1 else { return }
        dive.samples = samples
        if dive.details.maxDepthMeters == nil {
            dive.details.maxDepthMeters = samples.map(\.depthMeters).max()
        }
        if dive.details.durationSeconds == nil, let last = samples.last {
            dive.details.durationSeconds = last.timeSeconds - samples[0].timeSeconds
        }
        if dive.details.averageDepthMeters == nil {
            var area = 0.0
            for (a, b) in zip(samples, samples.dropFirst()) {
                area += (a.depthMeters + b.depthMeters) / 2 * (b.timeSeconds - a.timeSeconds)
            }
            let total = samples.last!.timeSeconds - samples[0].timeSeconds
            if total > 0 { dive.details.averageDepthMeters = area / total }
        }
        if dive.details.bottomTimeSeconds == nil {
            dive.details.bottomTimeSeconds = BottomTime.fromSamples(samples)
        }
        if dive.environment.bottomTemperatureCelsius == nil {
            dive.environment.bottomTemperatureCelsius = samples.compactMap(\.temperatureCelsius).min()
        }
        let firstTank = samples.compactMap { $0.tankPressuresBar[0] }
        if let start = firstTank.first, let end = firstTank.last {
            if dive.gas.tanks.isEmpty { dive.gas.tanks = [TankUse()] }
            if dive.gas.tanks[0].startPressureBar == nil { dive.gas.tanks[0].startPressureBar = start }
            if dive.gas.tanks[0].endPressureBar == nil { dive.gas.tanks[0].endPressureBar = end }
        }
    }

    /// Notes as the diver wrote them: trims each line, drops empty template
    /// headings such as Shearwater's "Summary:" or "Gear:" with nothing
    /// after them, and keeps at most one blank line between paragraphs.
    static func cleanNotes(_ text: String) -> String {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.range(of: #"^[\p{L} /&-]{1,30}:$"#, options: .regularExpression) == nil }
        return lines.joined(separator: "\n")
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Accepts fractions (0.32) or percentages (32).
    static func fraction(_ value: Double) -> Double { value > 1 ? value / 100 : value }

    static func nonEmpty(_ string: String?) -> String? {
        guard let trimmed = string?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
