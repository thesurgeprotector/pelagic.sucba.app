import Foundation

/// Spreadsheet-style logs: one dive per row, with a header row naming the
/// columns (Diving Log, MacDive and Shearwater CSV exports, or a diver's own
/// spreadsheet). Columns are recognised by name; units are read from the
/// header, e.g. "Max Depth (ft)", "Water Temp [°F]", "Start Pressure psi".
enum CSVDiveParser: DiveFileParser {
    static let format = ImportFormat.csv

    static func canParse(_ data: Data, fileExtension: String) -> Bool {
        guard fileExtension == "csv" || fileExtension == "txt" else { return false }
        guard let header = rows(String(decoding: data.prefix(4096), as: UTF8.self)).first else { return false }
        let columns = header.map(normalize)
        return columns.contains { Column.date.matches($0) }
    }

    enum Column: CaseIterable {
        case number, date, time, maxDepth, averageDepth, duration, site, region, country, buddy, guide, notes,
             waterTemperature, airTemperature, visibility, weight, startPressure, endPressure, oxygen, tankSize, latitude, longitude, rating

        /// Normalised header names (lowercase, units stripped).
        var names: [String] {
            switch self {
            case .number: ["dive #", "dive number", "dive no", "dive no.", "number", "#", "dive"]
            case .date: ["date", "dive date", "start date", "date/time", "datetime", "start", "entry date"]
            case .time: ["time", "start time", "entry time", "time in"]
            case .maxDepth: ["max depth", "maximum depth", "max. depth", "depth", "maxdepth"]
            case .averageDepth: ["avg depth", "average depth", "avg. depth", "mean depth"]
            case .duration: ["duration", "dive time", "total time", "divetime", "dive duration", "time underwater"]
            case .site: ["site", "dive site", "site name", "location name"]
            case .region: ["location", "region", "area"]
            case .country: ["country"]
            case .buddy: ["buddy", "buddies", "dive buddy"]
            case .guide: ["divemaster", "dive master", "guide", "instructor"]
            case .notes: ["notes", "comments", "comment", "description"]
            case .waterTemperature: ["water temp", "water temperature", "bottom temp", "min temp", "temperature", "temp"]
            case .airTemperature: ["air temp", "air temperature"]
            case .visibility: ["visibility", "vis"]
            case .weight: ["weight", "weights", "lead"]
            case .startPressure: ["start pressure", "pressure start", "starting pressure", "pressure in", "start psi", "start bar"]
            case .endPressure: ["end pressure", "pressure end", "ending pressure", "pressure out", "end psi", "end bar"]
            case .oxygen: ["o2", "o2 %", "oxygen", "fo2", "o2%", "nitrox"]
            case .tankSize: ["tank size", "cylinder size", "tank volume", "cylinder volume"]
            case .latitude: ["latitude", "lat"]
            case .longitude: ["longitude", "lon", "long"]
            case .rating: ["rating", "stars"]
            }
        }

        func matches(_ header: String) -> Bool { names.contains(CSVDiveParser.stripUnits(header)) }
    }

    static func parse(_ data: Data, importedAt: Date) throws -> ImportResult {
        let text = String(decoding: data, as: UTF8.self)
        let table = rows(text)
        guard let header = table.first else { throw ImportError.noDives }
        let normalized = header.map(normalize)
        var index: [Column: Int] = [:]
        for column in Column.allCases {
            if let position = normalized.firstIndex(where: column.matches) { index[column] = position }
        }
        guard index[.date] != nil else { throw ImportError.unreadable("No date column") }
        func unit(_ column: Column) -> String { index[column].map { normalized[$0] } ?? "" }

        var warnings: [String] = []
        var dives: [DiveLog] = []
        for (rowNumber, row) in table.dropFirst().enumerated() where row.contains(where: { !$0.isEmpty }) {
            func field(_ column: Column) -> String? {
                guard let i = index[column], i < row.count else { return nil }
                return ImportParsing.nonEmpty(row[i])
            }
            func number(_ column: Column) -> Double? { field(column).flatMap { XElement.parseNumber($0.filter { "0123456789.,-".contains($0) }) } }

            let dateText = [field(.date), field(.time)].compactMap { $0 }.joined(separator: " ")
            guard let when = ImportParsing.localDate(dateText) ?? field(.date).flatMap(ImportParsing.localDate) else {
                warnings.append("Row \(rowNumber + 2): couldn't read the date \"\(dateText)\".")
                continue
            }
            var dive = DiveLog(startTime: when.date, timeZoneIdentifier: when.timeZoneIdentifier)
            dive.manualNumber = number(.number).map { Int($0) }
            let feet = isImperialLength(unit(.maxDepth))
            dive.details.maxDepthMeters = number(.maxDepth).map { feet ? UnitConversion.meters(fromFeet: $0) : $0 }
            dive.details.averageDepthMeters = number(.averageDepth).map { isImperialLength(unit(.averageDepth)) || feet ? UnitConversion.meters(fromFeet: $0) : $0 }
            dive.details.durationSeconds = field(.duration).flatMap { durationSeconds($0, header: unit(.duration)) }
            dive.location.siteName = field(.site) ?? ""
            dive.location.region = [field(.region), field(.country)].compactMap { $0 }.joined(separator: ", ")
            if let lat = number(.latitude), let lon = number(.longitude) { dive.location.coordinate = Coordinate(latitude: lat, longitude: lon) }
            dive.people.buddies = field(.buddy).map { $0.split(whereSeparator: { ",;/".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) } } ?? []
            dive.people.guide = field(.guide) ?? ""
            dive.notes = DiveNotes(text: field(.notes) ?? "", rating: number(.rating).map { Int($0) }.flatMap { $0 > 0 ? $0 : nil })
            dive.environment.bottomTemperatureCelsius = number(.waterTemperature).map { ImportParsing.celsius($0, unit: temperatureUnit(unit(.waterTemperature))) }
            dive.environment.airTemperatureCelsius = number(.airTemperature).map { ImportParsing.celsius($0, unit: temperatureUnit(unit(.airTemperature))) }
            dive.environment.visibilityMeters = number(.visibility).map { isImperialLength(unit(.visibility)) || feet ? UnitConversion.meters(fromFeet: $0) : $0 }
            dive.gear.weightKilograms = number(.weight).map { unit(.weight).contains("lb") || feet ? UnitConversion.kilograms(fromPounds: $0) : $0 }

            let psi = unit(.startPressure).contains("psi") || unit(.endPressure).contains("psi") || (feet && !unit(.startPressure).contains("bar"))
            let start = number(.startPressure).map { psi ? UnitConversion.bar(fromPSI: $0) : $0 }
            let end = number(.endPressure).map { psi ? UnitConversion.bar(fromPSI: $0) : $0 }
            let o2 = number(.oxygen).map(ImportParsing.fraction)
            var spec = TankSpec()
            if let size = number(.tankSize), !unit(.tankSize).contains("cu") { spec.waterCapacityLiters = size }
            if let preset = TankPreset.matching(spec) { spec = preset.spec }
            if start != nil || end != nil || o2 != nil || spec.waterCapacityLiters != nil {
                dive.gas.tanks = [TankUse(tank: spec, mix: GasMix(oxygen: o2 ?? 0.21), startPressureBar: start, endPressureBar: end)]
            }
            dive.source = .file(FileImportInfo(format: format, sourceDiveID: field(.number), importedAt: importedAt))
            dives.append(dive)
        }
        return ImportResult(format: format, dives: dives, warnings: warnings)
    }

    // MARK: Helpers

    static func normalize(_ header: String) -> String {
        header.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"\u{FEFF}"))).lowercased()
    }

    /// "max depth (ft)" -> "max depth"; "start pressure psi" -> "start pressure".
    static func stripUnits(_ header: String) -> String {
        var result = header
        if let paren = result.firstIndex(where: { "([".contains($0) }) { result = String(result[..<paren]) }
        for unit in [" psi", " bar", " ft", " m", " min", " sec", " kg", " lbs", " lb", " °c", " °f", " c", " f", " %"] where result.hasSuffix(unit) {
            result = String(result.dropLast(unit.count))
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    static func isImperialLength(_ header: String) -> Bool {
        header.contains("(ft") || header.contains("[ft") || header.hasSuffix(" ft") || header.contains("feet")
    }

    static func temperatureUnit(_ header: String) -> String {
        header.contains("°f") || header.contains("(f)") || header.contains("[f]") || header.hasSuffix(" f") ? "f" : "c"
    }

    /// Minutes by default; "h:mm:ss", "mm:ss" (or "h:mm" when the first part
    /// is 5 or less); seconds when the header says so.
    static func durationSeconds(_ text: String, header: String) -> Double? {
        let parts = text.split(separator: ":").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        switch parts.count {
        case 3: return parts[0] * 3600 + parts[1] * 60 + parts[2]
        case 2: return parts[0] <= 5 ? parts[0] * 3600 + parts[1] * 60 : parts[0] * 60 + parts[1]
        default:
            guard let value = XElement.parseNumber(text.filter { "0123456789.,".contains($0) }) else { return nil }
            return header.contains("sec") || header.contains("(s)") ? value : value * 60
        }
    }

    /// RFC 4180-style rows. Detects comma, semicolon or tab from the header.
    static func rows(_ text: String) -> [[String]] {
        let firstLine = text.prefix { $0 != "\n" && $0 != "\r" }
        let delimiter: Character = ([";", "\t", ","] as [Character]).max { a, b in
            firstLine.filter { $0 == a }.count < firstLine.filter { $0 == b }.count
        } ?? ","
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var iterator = Array(text).makeIterator()
        var pending: Character? = nil
        while let char = pending ?? iterator.next() {
            pending = nil
            if inQuotes {
                if char == "\"" {
                    if let next = iterator.next() {
                        if next == "\"" { field.append("\"") } else { inQuotes = false; pending = next }
                    } else { inQuotes = false }
                } else {
                    field.append(char)
                }
            } else if char == "\"" {
                inQuotes = true
            } else if char == delimiter {
                row.append(field); field = ""
            } else if char == "\n" || char == "\r" || char == "\r\n" {
                row.append(field); field = ""
                rows.append(row); row = []
            } else {
                field.append(char)
            }
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows.filter { !($0.count == 1 && $0[0].isEmpty) }
    }
}
