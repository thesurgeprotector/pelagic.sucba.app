import Foundation

/// Garmin FIT activity files (Descent dive computers). One file is one dive.
///
/// A minimal FIT decoder: reads definition and data messages (including
/// compressed-timestamp headers and developer fields, which are skipped)
/// and keeps only the dive messages. Message and field numbers come from
/// the FIT SDK profile.
enum FITParser: DiveFileParser {
    static let format = ImportFormat.garminFIT

    static func canParse(_ data: Data, fileExtension: String) -> Bool {
        guard data.count >= 12 else { return false }
        let bytes = [UInt8](data.prefix(12))
        return bytes[8] == 0x2E && bytes[9] == 0x46 && bytes[10] == 0x49 && bytes[11] == 0x54 // ".FIT"
    }

    /// Seconds between the Unix epoch and the FIT epoch (1989-12-31 00:00 UTC).
    static let fitEpochOffset: TimeInterval = 631_065_600

    enum Message: UInt16 {
        case fileID = 0, session = 18, record = 20, diveSettings = 258, diveGas = 259, diveSummary = 268, tankUpdate = 319, tankSummary = 323
    }

    static func parse(_ data: Data, importedAt: Date) throws -> ImportResult {
        let messages = try decode([UInt8](data))
        let records = messages.filter { $0.global == Message.record.rawValue }
        let depthRecords = records.filter { $0.fields[92] != nil }
        guard !depthRecords.isEmpty else { throw ImportError.noDives }

        let session = messages.first { $0.global == Message.session.rawValue }
        let firstTimestamp = records.compactMap { $0.fields[253] }.min()
        guard let startRaw = session?.fields[2] ?? firstTimestamp else { throw ImportError.unreadable("No start time") }
        let start = Date(timeIntervalSince1970: Double(startRaw) + fitEpochOffset)

        var dive = DiveLog(startTime: start)
        let summary = messages.last { $0.global == Message.diveSummary.rawValue && $0.fields[0] == Int64(Message.session.rawValue) }
            ?? messages.last { $0.global == Message.diveSummary.rawValue }
        if let summary {
            dive.details.averageDepthMeters = summary.fields[2].map { Double($0) / 1000 }
            dive.details.maxDepthMeters = summary.fields[3].map { Double($0) / 1000 }
            dive.details.bottomTimeSeconds = summary.fields[11].map { Double($0) / 1000 }
            dive.manualNumber = summary.fields[10].map { Int($0) }
        }
        dive.details.durationSeconds = session?.fields[7].map { Double($0) / 1000 }
        if let lat = session?.fields[3], let lon = session?.fields[4] {
            dive.location.coordinate = Coordinate(latitude: semicircles(lat), longitude: semicircles(lon))
        }

        if let settings = messages.first(where: { $0.global == Message.diveSettings.rawValue }) {
            dive.tech.gradientFactorLow = settings.fields[2].map { Int($0) }
            dive.tech.gradientFactorHigh = settings.fields[3].map { Int($0) }
            switch settings.fields[4] {
            case 0: dive.environment.water = .fresh
            case 1: dive.environment.water = .salt
            default: break
            }
        }

        // Enabled gases become tanks, in file order.
        let gases = messages.filter { $0.global == Message.diveGas.rawValue && ($0.fields[2] ?? 1) != 0 }
        dive.gas.tanks = gases.map { gas in
            TankUse(mix: GasMix(oxygen: Double(gas.fields[1] ?? 21) / 100, helium: Double(gas.fields[0] ?? 0) / 100))
        }
        let tankSummaries = messages.filter { $0.global == Message.tankSummary.rawValue }
        for (index, tank) in tankSummaries.enumerated() {
            if dive.gas.tanks.count <= index { dive.gas.tanks.append(TankUse()) }
            dive.gas.tanks[index].startPressureBar = tank.fields[1].map { Double($0) / 100 }
            dive.gas.tanks[index].endPressureBar = tank.fields[2].map { Double($0) / 100 }
        }

        // Profile: records, with tank pressure from the latest tank update.
        let startSeconds = Int64(startRaw)
        let tankUpdates = messages.filter { $0.global == Message.tankUpdate.rawValue }.compactMap { m -> (Int64, Double)? in
            guard let t = m.fields[253], let p = m.fields[1] else { return nil }
            return (t, Double(p) / 100)
        }
        var updateIndex = 0
        var latestPressure: Double?
        dive.samples = depthRecords.compactMap { record in
            guard let t = record.fields[253], let depth = record.fields[92] else { return nil }
            while updateIndex < tankUpdates.count, tankUpdates[updateIndex].0 <= t {
                latestPressure = tankUpdates[updateIndex].1
                updateIndex += 1
            }
            var sample = DiveSample(timeSeconds: Double(t - startSeconds), depthMeters: Double(depth) / 1000)
            sample.temperatureCelsius = record.fields[13].map(Double.init)
            if let latestPressure { sample.tankPressuresBar[0] = latestPressure }
            // Record fields 3 heart_rate (bpm), 93 next_stop_depth (mm),
            // 94 next_stop_time (s), 96 ndl_time (s).
            if let bpm = record.fields[3], bpm > 0, bpm < 255 { sample.heartRateBPM = Double(bpm) }
            if let ndl = record.fields[96], ndl >= 0, ndl < 100_000 { sample.ndlSeconds = Double(ndl) }
            if let stop = record.fields[93], stop > 0 {
                sample.decoStopDepthMeters = Double(stop) / 1000
                sample.decoStopSeconds = record.fields[94].map(Double.init)
            }
            return sample
        }
        if dive.location.coordinate == nil, let fix = records.first(where: { $0.fields[0] != nil && $0.fields[1] != nil }) {
            dive.location.coordinate = Coordinate(latitude: semicircles(fix.fields[0]!), longitude: semicircles(fix.fields[1]!))
        }

        let fileID = messages.first { $0.global == Message.fileID.rawValue }
        let computer = DiveComputerInfo(
            vendor: fileID?.fields[1] == 1 ? "Garmin" : "",
            model: fileID?.fields[2].map { "Product \($0)" } ?? "",
            serialNumber: fileID?.fields[3].map(String.init),
            fingerprint: fileID.flatMap { id in id.fields[3].map { "\($0)-\(startRaw)" } }
        )
        dive.source = .file(FileImportInfo(format: format, importedAt: importedAt, computer: computer))
        ImportParsing.completeFromSamples(&dive)
        return ImportResult(format: format, dives: [dive])
    }

    static func semicircles(_ value: Int64) -> Double { Double(value) * 180 / 2_147_483_648 }

    // MARK: Decoder

    struct DecodedMessage {
        var global: UInt16
        /// Field number -> integer value (invalid values left out).
        var fields: [UInt8: Int64]
    }

    private struct Definition {
        var global: UInt16
        var bigEndian: Bool
        var fields: [(number: UInt8, size: Int, baseType: UInt8)]
        var developerBytes: Int
    }

    static func decode(_ bytes: [UInt8]) throws -> [DecodedMessage] {
        guard bytes.count >= 12 else { throw ImportError.unreadable("File too short") }
        let headerSize = Int(bytes[0])
        let dataSize = Int(UInt32(bytes[4]) | UInt32(bytes[5]) << 8 | UInt32(bytes[6]) << 16 | UInt32(bytes[7]) << 24)
        var position = headerSize
        let end = min(bytes.count, headerSize + dataSize)
        var definitions: [UInt8: Definition] = [:]
        var messages: [DecodedMessage] = []
        var lastTimestamp: Int64 = 0

        func need(_ count: Int) throws {
            guard position + count <= end else { throw ImportError.unreadable("FIT file ends early") }
        }

        while position < end {
            let header = bytes[position]
            position += 1
            if header & 0x80 != 0 {
                // Compressed timestamp data message.
                let local = (header >> 5) & 0x03
                let offset = Int64(header & 0x1F)
                var timestamp = (lastTimestamp & ~0x1F) + offset
                if offset < (lastTimestamp & 0x1F) { timestamp += 0x20 }
                lastTimestamp = timestamp
                guard let definition = definitions[local] else { throw ImportError.unreadable("Undefined FIT message") }
                var message = try readData(definition, bytes, &position, end)
                message.fields[253] = timestamp
                messages.append(message)
            } else if header & 0x40 != 0 {
                // Definition message.
                let local = header & 0x0F
                let hasDeveloperData = header & 0x20 != 0
                try need(5)
                let bigEndian = bytes[position + 1] == 1
                let global = bigEndian
                    ? UInt16(bytes[position + 2]) << 8 | UInt16(bytes[position + 3])
                    : UInt16(bytes[position + 3]) << 8 | UInt16(bytes[position + 2])
                let count = Int(bytes[position + 4])
                position += 5
                try need(count * 3)
                var fields: [(number: UInt8, size: Int, baseType: UInt8)] = []
                for _ in 0..<count {
                    fields.append((bytes[position], Int(bytes[position + 1]), bytes[position + 2]))
                    position += 3
                }
                var developerBytes = 0
                if hasDeveloperData {
                    try need(1)
                    let devCount = Int(bytes[position])
                    position += 1
                    try need(devCount * 3)
                    for _ in 0..<devCount {
                        developerBytes += Int(bytes[position + 1])
                        position += 3
                    }
                }
                definitions[local] = Definition(global: global, bigEndian: bigEndian, fields: fields, developerBytes: developerBytes)
            } else {
                let local = header & 0x0F
                guard let definition = definitions[local] else { throw ImportError.unreadable("Undefined FIT message") }
                let message = try readData(definition, bytes, &position, end)
                if let timestamp = message.fields[253] { lastTimestamp = timestamp }
                messages.append(message)
            }
        }
        return messages
    }

    private static func readData(_ definition: Definition, _ bytes: [UInt8], _ position: inout Int, _ end: Int) throws -> DecodedMessage {
        var message = DecodedMessage(global: definition.global, fields: [:])
        for field in definition.fields {
            guard position + field.size <= end else { throw ImportError.unreadable("FIT file ends early") }
            if let value = integer(bytes, at: position, size: field.size, baseType: field.baseType, bigEndian: definition.bigEndian) {
                message.fields[field.number] = value
            }
            position += field.size
        }
        guard position + definition.developerBytes <= end else { throw ImportError.unreadable("FIT file ends early") }
        position += definition.developerBytes
        return message
    }

    /// Reads the first element of an integer field; nil for strings, floats
    /// and FIT "invalid" values.
    static func integer(_ bytes: [UInt8], at position: Int, size fieldSize: Int, baseType: UInt8, bigEndian: Bool) -> Int64? {
        let type = baseType & 0x1F
        let (width, signed, zeroInvalid): (Int, Bool, Bool) = switch type {
        case 0, 2, 13: (1, false, false)
        case 1: (1, true, false)
        case 10: (1, false, true)
        case 3: (2, true, false)
        case 4: (2, false, false)
        case 11: (2, false, true)
        case 5: (4, true, false)
        case 6: (4, false, false)
        case 12: (4, false, true)
        case 14: (8, true, false)
        case 15: (8, false, false)
        case 16: (8, false, true)
        default: (0, false, false) // string, float
        }
        guard width > 0, fieldSize >= width else { return nil }
        var raw: UInt64 = 0
        for i in 0..<width {
            let byte = UInt64(bytes[position + (bigEndian ? i : width - 1 - i)])
            raw = raw << 8 | byte
        }
        let bits = UInt64(width * 8)
        let allOnes: UInt64 = bits == 64 ? .max : (1 << bits) - 1
        if zeroInvalid { return raw == 0 ? nil : Int64(bitPattern: raw) }
        if signed {
            let invalid = allOnes >> 1 // 0x7F, 0x7FFF, ...
            if raw == invalid { return nil }
            let signBit: UInt64 = 1 << (bits - 1)
            return raw & signBit != 0 ? Int64(bitPattern: raw | ~allOnes) : Int64(raw)
        }
        if raw == allOnes { return nil }
        return raw > UInt64(Int64.max) ? nil : Int64(raw)
    }
}
