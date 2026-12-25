import Foundation

/// Reads one dive as a Shearwater computer stores it: 32-byte records, each
/// starting with its type. Opening records describe the dive, samples follow
/// every ten seconds or so, closing records sum it up.
///
/// Written from the Dive Computer Protocols specification (MIT/Apache-2.0),
/// https://github.com/michidk/divecomputer-rs,
/// docs/spec/families/shearwater-log-format.md at commit 867ad00. Not derived
/// from libdivecomputer: keep its code out.
public enum ShearwaterLog {
    public static func parse(_ bytes: [UInt8]) throws(ImportError) -> DownloadedDive {
        let log = try Records(bytes)
        let feet = log.opening(0, 8) == 1
        let version = max(6, log.opening(4, 16))
        let mode: Int? = version >= 8 ? log.opening(4, 1) : nil
        let start = log.openingValue(0, 12, 4)

        var dive = DownloadedDive(
            fingerprint: ShearwaterDownload.hex(log.openings[0]![12..<16]),
            start: clockTime(start)
        )
        dive.durationSeconds = Double(log.closingValue(0, 6, 3))
        dive.maxDepthMeters = meters(Double(log.closingValue(0, 4, 2)) / 10, feet: feet)
        dive.isFreedive = mode == 7 || log.body.contains { $0[0] == RecordType.freedive }
        switch log.openingValue(3, 3, 2) {
        case 0: break
        case 1000: dive.water = .fresh
        default: dive.water = .salt
        }
        // Gradient factors mean nothing in gauge, ppO2 display and freedive modes.
        let isGauge = mode == 2 || mode == 3
        if !isGauge, !dive.isFreedive { readDecoModel(log, into: &dive) }
        if version >= 17 { dive.coordinate = coordinate(log.openings[9]) }

        readBody(log, version: version, feet: feet, isGauge: isGauge, diveStart: start, into: &dive)
        return dive
    }

    // MARK: Records

    enum RecordType {
        static let sample: UInt8 = 0x01, freedive: UInt8 = 0x02, aveloSample: UInt8 = 0x03
        static let event: UInt8 = 0x30, extendedSample: UInt8 = 0xE1, final: UInt8 = 0xFF
    }

    struct Records {
        var openings: [Int: [UInt8]] = [:]
        var closings: [Int: [UInt8]] = [:]
        var body: [[UInt8]] = []

        init(_ bytes: [UInt8]) throws(ImportError) {
            for start in stride(from: 0, to: bytes.count - 31, by: 32) {
                let record = Array(bytes[start..<start + 32])
                switch record[0] {
                case 0x10...0x19: openings[Int(record[0] - 0x10)] = record
                case 0x20...0x29: closings[Int(record[0] - 0x20)] = record
                case RecordType.final: break
                default: body.append(record)
                }
                if record[0] == RecordType.final { break }
            }
            guard (0...4).allSatisfy({ openings[$0] != nil && closings[$0] != nil }) else {
                throw ImportError.unreadable("The dive is incomplete")
            }
        }

        func opening(_ record: Int, _ offset: Int) -> Int { Int(openings[record]?[offset] ?? 0) }
        func openingValue(_ record: Int, _ offset: Int, _ size: Int) -> Int { openings[record].map { value($0, offset, size) } ?? 0 }
        func closingValue(_ record: Int, _ offset: Int, _ size: Int) -> Int { closings[record].map { value($0, offset, size) } ?? 0 }
    }

    /// Big-endian whole number.
    private static func value(_ bytes: [UInt8], _ offset: Int, _ size: Int) -> Int {
        bytes[offset..<offset + size].reduce(0) { $0 << 8 | Int($1) }
    }

    // MARK: Header

    /// The start is counted on the computer's own clock, with no time zone.
    private static func clockTime(_ seconds: Int) -> DownloadedDive.Start {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date(timeIntervalSince1970: Double(seconds)))
        return .clockTime(year: parts.year!, month: parts.month!, day: parts.day!, hour: parts.hour!, minute: parts.minute!, second: parts.second!)
    }

    private static func readDecoModel(_ log: Records, into dive: inout DownloadedDive) {
        switch log.opening(2, 18) {
        case 0:
            let low = log.opening(0, 4), high = log.opening(0, 5)
            guard low > 0, high > 0 else { return }
            dive.gradientFactorLow = low
            dive.gradientFactorHigh = high
            dive.decoModel = "Bühlmann GF \(low)/\(high)"
        case 1: dive.decoModel = "VPM-B +\(log.opening(2, 19))"
        case 2: dive.decoModel = "VPM-B/GFS +\(log.opening(2, 19)) \(log.opening(3, 5))%"
        case 3: dive.decoModel = "DCIEM"
        default: break
        }
    }

    private static func coordinate(_ record: [UInt8]?) -> Coordinate? {
        guard let record, record[16] == 2 || record[16] == 3 else { return nil }
        func degrees(_ offset: Int) -> Double { Double(Int32(truncatingIfNeeded: value(record, offset, 4))) / 100_000 }
        let place = Coordinate(latitude: degrees(21), longitude: degrees(25))
        guard abs(place.latitude) <= 90, abs(place.longitude) <= 180 else { return nil }
        return place
    }

    // MARK: Samples

    private static func readBody(_ log: Records, version: Int, feet: Bool, isGauge: Bool, diveStart: Int, into dive: inout DownloadedDive) {
        let milliseconds = version >= 9 ? log.openingValue(5, 23, 2) : 0
        let interval = milliseconds > 0 ? Double(milliseconds) / 1000 : 10
        let transmitters = activeTransmitters(log, version: version)

        var time = 0.0
        var samples: [DownloadedDive.Sample] = []
        var currentGas: GasMix?
        // Until a tank is known to have a reading, pressures are keyed by transmitter (0...3).
        for record in log.body {
            switch record[0] {
            case RecordType.sample, RecordType.aveloSample:
                time += interval
                let isAvelo = record[0] == RecordType.aveloSample
                var sample = readSample(record, at: time, feet: feet, isAvelo: isAvelo)
                if isGauge || (samples.isEmpty && sample.ndlSeconds == 0) { sample.ndlSeconds = nil }
                if transmitters.contains(0) { sample.tankPressuresBar[0] = pressure(value(record, 28, 2)) }
                if transmitters.contains(1), !isAvelo { sample.tankPressuresBar[1] = pressure(value(record, 20, 2)) }
                let oxygen = record[8], helium = record[9]
                if oxygen > 0 || helium > 0, !isGauge {
                    let mix = GasMix(oxygen: Double(oxygen) / 100, helium: Double(helium) / 100)
                    if mix != currentGas {
                        if !dive.gases.contains(mix) { dive.gases.append(mix) }
                        sample.gasIndex = dive.gases.firstIndex(of: mix)
                        currentGas = mix
                    }
                }
                samples.append(sample)
            case RecordType.extendedSample where !samples.isEmpty:
                if transmitters.contains(2) { samples[samples.count - 1].tankPressuresBar[2] = pressure(value(record, 1, 2)) }
                if transmitters.contains(3) { samples[samples.count - 1].tankPressuresBar[3] = pressure(value(record, 3, 2)) }
            case RecordType.freedive:
                for part in stride(from: 0, to: 32, by: 8) {
                    guard record[part..<part + 8].contains(where: { $0 != 0 }) else { break }
                    time += interval
                    samples.append(readFreediveSample(record, part, at: time, log: log))
                }
            case RecordType.event where record[1] == 38 && !samples.isEmpty:
                // The diver pressed the tag button.
                let elapsed = Double(value(record, 4, 4) - diveStart)
                let nearest = samples.indices.min { abs(samples[$0].timeSeconds - elapsed) < abs(samples[$1].timeSeconds - elapsed) }
                if elapsed >= 0, let nearest { samples[nearest].events.append(.bookmark) }
            default:
                break
            }
        }

        // Only transmitters that were heard become tanks.
        let heard = Set(samples.flatMap(\.tankPressuresBar.keys)).sorted()
        dive.tanks = heard.map { _ in DownloadedDive.Tank() }
        for index in samples.indices {
            samples[index].tankPressuresBar = Dictionary(uniqueKeysWithValues: samples[index].tankPressuresBar.map { (heard.firstIndex(of: $0.key)!, $0.value) })
        }
        dive.samples = samples
    }

    /// One sample. Fields start after the record's type byte.
    private static func readSample(_ record: [UInt8], at time: Double, feet: Bool, isAvelo: Bool) -> DownloadedDive.Sample {
        var sample = DownloadedDive.Sample(timeSeconds: time)
        sample.depthMeters = meters(Double(value(record, 1, 2)) / 10, feet: feet)
        let stop = value(record, 3, 2)
        let minutes = Double(record[10])
        if stop > 0 {
            sample.decoStopDepthMeters = meters(Double(stop), feet: feet)
            sample.decoStopSeconds = minutes * 60
        } else {
            sample.ndlSeconds = minutes * 60
        }
        // Skipped when the value comes from outside the computer or during bail-out.
        let status = record[12]
        if !isAvelo, status & 0x22 == 0, record[7] > 0 { sample.ppo2Bar = Double(record[7]) / 100 }
        sample.temperatureCelsius = temperature(record[14], fahrenheit: feet)
        return sample
    }

    private static func readFreediveSample(_ record: [UInt8], _ part: Int, at time: Double, log: Records) -> DownloadedDive.Sample {
        let millibar = Double(value(record, part + 1, 2) - log.openingValue(1, 16, 2))
        let density = Double(log.openingValue(3, 3, 2))
        let depth = max(0, millibar * 100 / ((density > 0 ? density : 1025) * 9.80665))
        let tenths = Int16(truncatingIfNeeded: value(record, part + 3, 2))
        return DownloadedDive.Sample(timeSeconds: time, depthMeters: depth, temperatureCelsius: Double(tenths) / 10)
    }

    /// Below zero the computer's byte runs 102 too low.
    static func temperature(_ byte: UInt8, fahrenheit: Bool) -> Double {
        var degrees = Int(Int8(bitPattern: byte))
        if degrees < 0 { degrees = min(degrees + 102, 0) }
        return fahrenheit ? UnitConversion.celsius(fromFahrenheit: Double(degrees)) : Double(degrees)
    }

    private static func meters(_ depth: Double, feet: Bool) -> Double {
        feet ? UnitConversion.meters(fromFeet: depth) : depth
    }

    // MARK: Tank pressure

    /// Which tank transmitters (0...3) the diver had switched on.
    private static func activeTransmitters(_ log: Records, version: Int) -> Set<Int> {
        guard version >= 7 else { return [] }
        switch log.opening(4, 28) {
        case 1: return [0]
        case 2: return [1]
        case 3, 4: return [0, 1]
        case 5, 6:
            // Newer computers list each transmitter.
            let switches = [(6, 19), (6, 22), (7, 1), (7, 11)]
            return Set(switches.indices.filter { log.opening(switches[$0].0, switches[$0].1) != 0 })
        default: return []
        }
    }

    /// Nil for "no signal" codes. The low 12 bits count in steps of 2 psi;
    /// the rest is the transmitter's battery state.
    static func pressure(_ raw: Int) -> Double? {
        guard raw < 0xFFF0, raw & 0xFFF > 0 else { return nil }
        return UnitConversion.bar(fromPSI: Double(raw & 0xFFF) * 2)
    }
}
