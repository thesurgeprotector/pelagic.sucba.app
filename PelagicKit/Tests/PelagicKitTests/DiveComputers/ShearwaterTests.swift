import Foundation
import Testing
@testable import PelagicKit

private func hex(_ text: String) -> [UInt8] {
    text.split(separator: " ").map { UInt8($0, radix: 16)! }
}

struct ShearwaterFramingTests {
    // Worked examples from the specification; the first two were seen on real computers.
    @Test func framesCommands() {
        #expect(ShearwaterFrame.packets(for: hex("22 80 10")) == [hex("01 00 FF 01 04 00 22 80 10 C0")])
        #expect(ShearwaterFrame.packets(for: hex("2E 90 20 00")) == [hex("01 00 FF 01 05 00 2E 90 20 00 C0")])
        #expect(ShearwaterFrame.packets(for: hex("35 10 34 80 00 C0 DB FF FF FF"))
            == [hex("01 00 FF 01 0B 00 35 10 34 80 00 DB DC DB DD FF FF FF C0")])
    }

    @Test func splitsLongCommands() {
        let packets = ShearwaterFrame.packets(for: Array(repeating: 1, count: 20)) // 25 bytes framed
        #expect(packets.map(\.count) == [20, 9])
        #expect(packets.map { Array($0.prefix(2)) } == [[2, 0], [2, 1]])
    }

    @Test func unframesAnswersAcrossPackets() throws {
        var decoder = SLIP.Decoder()
        #expect(try decoder.feed(hex("C0 01 FF 05 00 62 DB")) == nil)
        let message = try #require(try decoder.feed(hex("DC DB DD 07 C0")))
        #expect(try ShearwaterFrame.payload(of: message) == hex("62 C0 DB 07"))
    }

    @Test func rejectsBrokenAnswers() {
        #expect(throws: DiveComputerError.protocolProblem) { try ShearwaterFrame.payload(of: hex("01 FF 09 00 62 80")) }
        #expect(throws: DiveComputerError.protocolProblem) { try ShearwaterFrame.payload(of: hex("01 FF")) }
        #expect(throws: DiveComputerError.protocolProblem) {
            var decoder = SLIP.Decoder()
            _ = try decoder.feed(hex("01 DB 05"))
        }
    }

    @Test func unpacksCompressedData() throws {
        // The specification's worked example.
        var unpacker = ShearwaterUnpacker()
        try unpacker.add(hex("D2 87 E0 20 30 00 00 00 00"))
        #expect(unpacker.isComplete)
        let zeros = [UInt8](repeating: 0, count: 31)
        #expect(unpacker.finish() == [0xA5] + zeros + [0xA4, 0, 0, 0])
        #expect(throws: DiveComputerError.protocolProblem) {
            var broken = ShearwaterUnpacker()
            try broken.add(hex("D2 87"))
        }
    }

    @Test func recognizesComputersByName() {
        #expect(ShearwaterModel.matching(advertisedName: "Peregrine TX") == "Peregrine TX")
        #expect(ShearwaterModel.matching(advertisedName: "Peregrine 1A2B") == "Peregrine")
        #expect(ShearwaterModel.matching(advertisedName: "Perdix 2 1A2B") == "Perdix 2")
        #expect(ShearwaterModel.matching(advertisedName: "Perdix 3") == nil)
        #expect(ShearwaterModel.matching(advertisedName: "Headphones") == nil)
        #expect(ShearwaterModel.matching(advertisedName: "") == nil)
    }
}

/// Builds dives in the computer's own format.
private struct LogBuilder {
    var openings: [[UInt8]] = (0..<10).map { [UInt8(0x10 + $0)] + [UInt8](repeating: 0, count: 31) }
    var closings: [[UInt8]] = (0..<5).map { [UInt8(0x20 + $0)] + [UInt8](repeating: 0, count: 31) }
    var body: [[UInt8]] = []

    /// 2026-05-04 09:30:15 on the computer's clock.
    static let start = 1_777_887_015

    init(version: UInt8 = 13, start: Int = LogBuilder.start) {
        put(&openings[0], 4, [40, 85])
        put(&openings[0], 12, ShearwaterDownload.bytes(UInt32(start)))
        put(&openings[1], 16, [0x03, 0xF5]) // 1013 mbar
        put(&openings[3], 3, [0x04, 0x01]) // 1025 kg/m³
        put(&openings[4], 1, [6])
        put(&openings[4], 16, [version])
        put(&openings[5], 23, [0x27, 0x10]) // 10 s
        put(&closings[0], 4, [0x00, 0xB6]) // 18.2 m
        put(&closings[0], 6, [0x00, 0x0A, 0x8C]) // 2700 s
    }

    func put(_ record: inout [UInt8], _ offset: Int, _ bytes: [UInt8]) {
        record.replaceSubrange(offset..<offset + bytes.count, with: bytes)
    }

    mutating func sample(depthTenths: Int, oxygen: UInt8 = 32, ndl: UInt8 = 50, stop: UInt8 = 0, temperature: UInt8 = 24, status: UInt8 = 0x12, ppo2: UInt8 = 0, tank1: Int = 0, tank2: Int = 0) {
        var record = [UInt8](repeating: 0, count: 32)
        record[0] = 0x01
        put(&record, 1, [UInt8(depthTenths >> 8), UInt8(depthTenths & 0xFF)])
        record[4] = stop
        record[7] = ppo2
        record[8] = oxygen
        record[10] = ndl
        record[12] = status
        record[14] = temperature
        put(&record, 20, [UInt8(tank2 >> 8), UInt8(tank2 & 0xFF)])
        put(&record, 28, [UInt8(tank1 >> 8), UInt8(tank1 & 0xFF)])
        body.append(record)
    }

    var bytes: [UInt8] {
        (openings + body + closings + [[0xFF, 0xFD] + [UInt8](repeating: 0, count: 30)]).flatMap { $0 }
    }
}

struct ShearwaterLogTests {
    @Test func readsAMetricDive() throws {
        var log = LogBuilder()
        log.sample(depthTenths: 20)
        log.sample(depthTenths: 182, ndl: 35, temperature: 22)
        log.sample(depthTenths: 10)
        let dive = try ShearwaterLog.parse(log.bytes)
        #expect(dive.start == .clockTime(year: 2026, month: 5, day: 4, hour: 9, minute: 30, second: 15))
        #expect(dive.fingerprint == String(format: "%08x", LogBuilder.start))
        #expect(dive.durationSeconds == 2700)
        #expect(dive.maxDepthMeters == 18.2)
        #expect(dive.water == .salt)
        #expect(dive.gradientFactorLow == 40)
        #expect(dive.gradientFactorHigh == 85)
        #expect(dive.decoModel == "Bühlmann GF 40/85")
        #expect(dive.gases == [GasMix(oxygen: 0.32)])
        #expect(dive.tanks.isEmpty)
        #expect(dive.samples.map(\.timeSeconds) == [10, 20, 30])
        #expect(dive.samples.map(\.depthMeters) == [2, 18.2, 1])
        #expect(dive.samples[1].ndlSeconds == 2100)
        #expect(dive.samples[1].temperatureCelsius == 22)
        #expect(dive.samples.map(\.gasIndex) == [0, nil, nil])
    }

    /// The published excerpt of a real Perdix 2 dive: imperial, fresh water.
    @Test func readsTheSpecificationsRealDive() throws {
        func record(_ start: String, _ more: [(Int, String)] = []) -> [UInt8] {
            var bytes = hex(start)
            bytes += [UInt8](repeating: 0, count: 32 - bytes.count)
            for (offset, text) in more { bytes.replaceSubrange(offset..<offset + hex(text).count, with: hex(text)) }
            return bytes
        }
        let records = [
            record("10 FF 00 02 28 55 0B 88 01 0F 00 00 6A 47 A0 8D 00 46 82 A2 15"),
            record("11", [(16, "03 31")]), record("12"), record("13 0B 03 03 E8"),
            record("14 06", [(16, "11 00 01")]), record("15", [(23, "27 10")]),
            record("01 00 37 00 00 00 01 14 15 00 00 58 12 00 41"),
            record("20 FE 00 02 00 42 00 00 1C 0F 00 00 6A 47 A0 A4"),
            record("21"), record("22"), record("23"), record("24"), record("FF FD"),
        ]
        let dive = try ShearwaterLog.parse(records.flatMap { $0 })
        #expect(dive.fingerprint == "6a47a08d")
        #expect(dive.durationSeconds == 28)
        #expect(abs(dive.maxDepthMeters! - 6.6 * 0.3048) < 0.0001)
        #expect(dive.water == .fresh)
        #expect(dive.gases == [.air])
        let sample = try #require(dive.samples.first)
        #expect(abs(sample.depthMeters! - 5.5 * 0.3048) < 0.0001)
        #expect(abs(sample.temperatureCelsius! - 18.333) < 0.001)
        #expect(sample.ndlSeconds == nil) // no value yet on the first sample
        #expect(sample.ppo2Bar == nil) // marked as coming from outside
        #expect(dive.coordinate == nil)
    }

    @Test func readsTankPressure() throws {
        var log = LogBuilder(version: 9)
        log.put(&log.openings[4], 28, [1]) // transmitter 1
        log.sample(depthTenths: 20, tank1: 1450, tank2: 1000)
        log.sample(depthTenths: 100, tank1: 0xFFFE) // no signal
        log.sample(depthTenths: 20, tank1: 0x2000 | 500) // low transmitter battery
        let dive = try ShearwaterLog.parse(log.bytes)
        #expect(dive.tanks.count == 1)
        #expect(dive.samples.map { $0.tankPressuresBar[0].map { $0.rounded() } } == [200, nil, 69])
    }

    @Test func aTransmitterNeverHeardIsNotATank() throws {
        var log = LogBuilder()
        log.put(&log.openings[4], 28, [5])
        log.put(&log.openings[6], 19, [1])
        log.put(&log.openings[6], 22, [1])
        log.sample(depthTenths: 20, tank1: 0xFFFC, tank2: 1450)
        let dive = try ShearwaterLog.parse(log.bytes)
        #expect(dive.tanks.count == 1)
        #expect(dive.samples[0].tankPressuresBar.keys.sorted() == [0])
    }

    @Test func readsDecoAndGasSwitches() throws {
        var log = LogBuilder()
        log.sample(depthTenths: 400, oxygen: 21, ndl: 5, status: 0x10, ppo2: 105)
        log.sample(depthTenths: 210, oxygen: 50, ndl: 2, stop: 6)
        let dive = try ShearwaterLog.parse(log.bytes)
        #expect(dive.gases.map(\.oxygen) == [0.21, 0.5])
        #expect(dive.samples[0].ppo2Bar == 1.05)
        #expect(dive.samples[1].gasIndex == 1)
        #expect(dive.samples[1].decoStopDepthMeters == 6)
        #expect(dive.samples[1].decoStopSeconds == 120)
        #expect(dive.samples[1].ndlSeconds == nil)
    }

    @Test func marksTags() throws {
        var log = LogBuilder()
        log.sample(depthTenths: 100)
        log.sample(depthTenths: 110)
        var event = [UInt8](repeating: 0, count: 32)
        event[0] = 0x30
        event[1] = 38
        log.put(&event, 4, ShearwaterDownload.bytes(UInt32(LogBuilder.start + 19)))
        log.body.append(event)
        #expect(try ShearwaterLog.parse(log.bytes).samples.map(\.events) == [[], [.bookmark]])
    }

    @Test func readsFreedives() throws {
        var log = LogBuilder()
        log.put(&log.openings[4], 1, [7])
        log.put(&log.openings[5], 23, [0x03, 0xE8]) // 1 s
        var record = [UInt8](repeating: 0, count: 32)
        record[0] = 0x02
        log.put(&record, 1, [0x07, 0xE2, 0x00, 0xFA]) // 2018 mbar, 25.0 °C
        log.body.append(record)
        let dive = try ShearwaterLog.parse(log.bytes)
        #expect(dive.isFreedive)
        #expect(dive.decoModel == nil)
        #expect(dive.samples.count == 1)
        #expect(dive.samples[0].timeSeconds == 1)
        #expect(abs(dive.samples[0].depthMeters! - 9.998) < 0.01)
        #expect(dive.samples[0].temperatureCelsius == 25)
    }

    @Test func readsPositionOnlyWithAFix() throws {
        var log = LogBuilder(version: 17)
        log.sample(depthTenths: 20)
        let west = UInt32(bitPattern: -11_842_000)
        log.put(&log.openings[9], 21, ShearwaterDownload.bytes(3_339_000) + ShearwaterDownload.bytes(west))
        #expect(try ShearwaterLog.parse(log.bytes).coordinate == nil)
        log.openings[9][16] = 3
        #expect(try ShearwaterLog.parse(log.bytes).coordinate == Coordinate(latitude: 33.39, longitude: -118.42))
    }

    @Test func correctsTemperaturesBelowZero() {
        #expect(ShearwaterLog.temperature(24, fahrenheit: false) == 24)
        #expect(ShearwaterLog.temperature(UInt8(bitPattern: -103), fahrenheit: false) == -1)
        #expect(ShearwaterLog.temperature(UInt8(bitPattern: -102), fahrenheit: false) == 0)
    }

    @Test func rejectsAnIncompleteDive() {
        #expect(throws: ImportError.self) { try ShearwaterLog.parse([]) }
        #expect(throws: ImportError.self) { try ShearwaterLog.parse(Array(LogBuilder().bytes.prefix(160))) }
    }
}

// MARK: - A pretend computer

/// Answers like a Peregrine TX, over the same packets a real one uses.
private actor FakeShearwater: DiveComputerLink {
    var dives: [(start: UInt32, bytes: [UInt8], deleted: Bool)] = []
    var logAddress: UInt32 = 0x8000_0000
    /// Goes silent after this many answers.
    var answersLeft = Int.max
    private(set) var ended = false
    private var decoder = SLIP.Decoder()
    private var outbox: [[UInt8]] = []
    private var transfer: [[UInt8]] = []
    private var pagesSent = 0

    init(dives: [(start: UInt32, bytes: [UInt8], deleted: Bool)], logAddress: UInt32 = 0x8000_0000, answers: Int = .max) {
        self.dives = dives
        self.logAddress = logAddress
        answersLeft = answers
    }

    func send(_ packet: [UInt8]) async throws {
        guard let message = try decoder.feed(packet.dropFirst(2)) else { return }
        guard let answer = answer(to: Array(message[4...])) else { return }
        guard answersLeft > 0 else { return }
        answersLeft -= 1
        let stream = SLIP.encode([0x01, 0xFF, UInt8(answer.count + 1), 0x00] + answer)
        for start in stride(from: 0, to: stream.count, by: 18) {
            outbox.append([0, 0] + stream[start..<min(start + 18, stream.count)])
        }
    }

    func receive(timeoutSeconds: Double) async throws -> [UInt8] {
        guard !outbox.isEmpty else { throw DiveComputerError.connectionLost }
        return outbox.removeFirst()
    }

    private func answer(to command: [UInt8]) -> [UInt8]? {
        switch command[0] {
        case 0x22:
            let value: [UInt8] = switch command[2] {
            case 0x10: Array("0A1B2C3D".utf8)
            case 0x11: Array("V93".utf8)
            case 0x21: [0] + ShearwaterDownload.bytes(logAddress) + [0, 0, 0, 0]
            default: [13]
            }
            return [0x62, command[1], command[2]] + value
        case 0x2E:
            ended = true
            return nil
        case 0x35:
            let address = ShearwaterDownload.u32(command, 3)
            if address == 0xE000_0000 {
                transfer = chunks(listPage(), 128)
                pagesSent += 1
            } else {
                transfer = pack(dives[Int(address - logAddress) / 0x1000].bytes)
            }
            return [0x75, 0x10, 0x92]
        case 0x36:
            guard !transfer.isEmpty else { return [0x7F, 0x36, 0x24] }
            return [0x76, command[1]] + transfer.removeFirst()
        case 0x37: return [0x77, 0]
        default: return [0x7F, command[0], 0x11]
        }
    }

    private func listPage() -> [UInt8] {
        var page = [UInt8](repeating: 0xFF, count: 0x600)
        for (slot, index) in (pagesSent * 48..<dives.count).prefix(48).enumerated() {
            var entry: [UInt8] = dives[index].deleted ? [0x5A, 0x23, 0, 0] : [0xA5, 0xC4, 0, 0]
            entry += ShearwaterDownload.bytes(dives[index].start) + [UInt8](repeating: 0, count: 12)
            entry += ShearwaterDownload.bytes(UInt32(index * 0x1000)) + [UInt8](repeating: 0, count: 8)
            page.replaceSubrange(slot * 32..<slot * 32 + 32, with: entry)
        }
        return page
    }

    /// The reverse of `ShearwaterUnpacker`: difference, then 9-bit codes in 144-byte blocks.
    private func pack(_ bytes: [UInt8]) -> [[UInt8]] {
        var codes: [Int] = []
        var zeros = 0
        func flush() { if zeros > 0 { codes.append(zeros); zeros = 0 } }
        for i in bytes.indices {
            let byte = i < 32 ? bytes[i] : bytes[i] ^ bytes[i - 32]
            if byte == 0 {
                zeros += 1
                if zeros == 255 { flush() }
            } else {
                flush()
                codes.append(0x100 | Int(byte))
            }
        }
        flush()
        codes.append(0)
        while codes.count % 8 != 0 { codes.append(0) }
        let bits = codes.flatMap { code in (0..<9).map { code >> (8 - $0) & 1 } }
        return chunks(chunks(bits, 8).map { UInt8($0.reduce(0) { $0 << 1 | $1 }) }, 144)
    }

    private func chunks<T>(_ values: [T], _ size: Int) -> [[T]] {
        stride(from: 0, to: values.count, by: size).map { Array(values[$0..<min($0 + size, values.count)]) }
    }
}

struct ShearwaterDownloadTests {
    private let computer = NearbyDiveComputer(id: "p", vendor: "Shearwater", model: "Peregrine TX")

    /// Newest first, one an hour.
    private func dives(_ count: Int, samples: Int = 40, deleted: Set<Int> = []) -> [(start: UInt32, bytes: [UInt8], deleted: Bool)] {
        (0..<count).map { index in
            let start = LogBuilder.start - index * 3600
            var log = LogBuilder(start: start)
            for i in 0..<samples { log.sample(depthTenths: 20 + i, temperature: UInt8(20 + i % 5)) }
            return (UInt32(start), log.bytes, deleted.contains(index))
        }
    }

    private func fingerprint(_ index: Int) -> String { String(format: "%08x", LogBuilder.start - index * 3600) }

    private func run(_ link: FakeShearwater, after known: String? = nil) async throws -> [DiveComputerEvent] {
        var events: [DiveComputerEvent] = []
        try await ShearwaterDownload(link: link).run(computer: computer, after: known) { events.append($0) }
        return events
    }

    private func received(_ events: [DiveComputerEvent]) -> [String] {
        events.compactMap { if case .dive(let dive) = $0 { dive.fingerprint } else { nil } }
    }

    @Test func downloadsEveryDiveNewestFirst() async throws {
        let link = FakeShearwater(dives: dives(3))
        let events = try await run(link)
        #expect(events.first == .identified(DiveComputerInfo(vendor: "Shearwater", model: "Peregrine TX", serialNumber: "0A1B2C3D", firmware: "V93")))
        #expect(received(events) == [fingerprint(0), fingerprint(1), fingerprint(2)])
        #expect(events.last == .progress(1))
        guard case .dive(let dive)? = events.first(where: { if case .dive = $0 { true } else { false } }) else { return }
        #expect(dive.samples.count == 40)
        #expect(dive.samples[39].depthMeters == 5.9)
        #expect(await link.ended)
    }

    /// Past 255 blocks the block number starts again from 0.
    @Test func downloadsALongDive() async throws {
        let link = FakeShearwater(dives: dives(1, samples: 9000))
        let events = try await run(link)
        guard case .dive(let dive)? = events.first(where: { if case .dive = $0 { true } else { false } }) else {
            Issue.record("No dive")
            return
        }
        #expect(dive.samples.count == 9000)
        #expect(dive.samples.last?.depthMeters == 901.9)
    }

    @Test func stopsAtTheLastKnownDive() async throws {
        #expect(received(try await run(FakeShearwater(dives: dives(4)), after: fingerprint(2))) == [fingerprint(0), fingerprint(1)])
        let upToDate = try await run(FakeShearwater(dives: dives(2)), after: fingerprint(0))
        #expect(received(upToDate).isEmpty)
        #expect(upToDate.last == .progress(1))
    }

    @Test func skipsDivesDeletedOnTheComputer() async throws {
        #expect(received(try await run(FakeShearwater(dives: dives(3, deleted: [1])))) == [fingerprint(0), fingerprint(2)])
    }

    @Test func readsTheListPageByPage() async throws {
        #expect(received(try await run(FakeShearwater(dives: dives(48, samples: 1)))).count == 48)
        #expect(received(try await run(FakeShearwater(dives: dives(100, samples: 1)))) == (0..<100).map(fingerprint))
    }

    @Test func reportsADiveItCannotRead() async throws {
        var list = dives(2)
        list[0].bytes = [UInt8](repeating: 7, count: 64)
        let events = try await run(FakeShearwater(dives: list))
        #expect(events.contains(.unreadableDive))
        #expect(received(events) == [fingerprint(1)])
    }

    @Test func throwsWhenTheComputerGoesQuiet() async {
        let link = FakeShearwater(dives: dives(2), answers: 12)
        await #expect(throws: DiveComputerError.connectionLost) { try await run(link) }
    }

    @Test func refusesOldFirmware() async {
        let link = FakeShearwater(dives: dives(1), logAddress: 0xC000_0000)
        await #expect(throws: DiveComputerError.firmwareTooOld) { try await run(link) }
        #expect(await link.ended)
    }
}
