import Foundation

/// A two-way connection to a dive computer that carries whole Bluetooth
/// packets. The app supplies the real one; tests play back a fake.
public protocol DiveComputerLink: Sendable {
    /// Returns once the computer has the packet.
    func send(_ packet: [UInt8]) async throws
    /// The next packet from the computer. Throws when none comes in time.
    func receive(timeoutSeconds: Double) async throws -> [UInt8]
}

/// Downloads dives from a Shearwater computer: say hello, read the list of
/// dives, then fetch each new one, newest first.
public struct ShearwaterDownload: Sendable {
    let link: any DiveComputerLink
    /// Gets every dive exactly as the computer sent it, readable or not, so
    /// a dive can be read again after a fix.
    let keepRaw: @Sendable (_ fingerprint: String, _ bytes: [UInt8]) -> Void

    public init(link: any DiveComputerLink, keepRaw: @escaping @Sendable (_ fingerprint: String, _ bytes: [UInt8]) -> Void = { _, _ in }) {
        self.link = link
        self.keepRaw = keepRaw
    }

    private enum Item {
        static let serial: UInt16 = 0x8010, firmware: UInt16 = 0x8011, logFormat: UInt16 = 0x8021, model: UInt16 = 0x8060
    }

    private static let answerTimeout = 10.0
    private static let listAddress: UInt32 = 0xE000_0000
    private static let nativeLogAddress: UInt32 = 0x8000_0000
    static let listPageEntries = 48
    /// Far more than any dive; stops a computer that never says "done".
    private static let maxBlocks = 100_000

    public func run(computer: NearbyDiveComputer, after knownFingerprint: String?, report: (DiveComputerEvent) -> Void) async throws {
        do {
            try await download(computer: computer, after: knownFingerprint, report: report)
        } catch {
            await endSession()
            throw error
        }
        await endSession()
    }

    private func download(computer: NearbyDiveComputer, after knownFingerprint: String?, report: (DiveComputerEvent) -> Void) async throws {
        report(.identified(try await identify(computer)))
        // Byte 1...4: where dives live, which also says how they are written.
        let format = try await read(Item.logFormat)
        guard format.count >= 5 else { throw DiveComputerError.protocolProblem }
        guard Self.u32(format, 1) == Self.nativeLogAddress else { throw DiveComputerError.firmwareTooOld }

        let entries = try await diveList(after: knownFingerprint)
        report(.progress(0))
        for (index, entry) in entries.enumerated() {
            try Task.checkCancellation()
            let bytes = try await fetchDive(at: Self.nativeLogAddress &+ entry.offset)
            keepRaw(entry.fingerprint, bytes)
            if let dive = try? ShearwaterLog.parse(bytes) {
                report(.dive(dive))
            } else {
                report(.unreadableDive)
            }
            report(.progress(Double(index + 1) / Double(entries.count)))
        }
        if entries.isEmpty { report(.progress(1)) }
    }

    // MARK: Steps

    private func identify(_ computer: NearbyDiveComputer) async throws -> DiveComputerInfo {
        let serial = Self.text(try await read(Item.serial))
        let firmware = Self.text(try await read(Item.firmware))
        let code = try await read(Item.model).first ?? 0
        guard var model = ShearwaterModel.names[code] else { throw DiveComputerError.protocolProblem }
        // "Tern TX" shares the Tern's code, so the longer advertised name wins.
        if computer.model.lowercased().hasPrefix(model.lowercased()) { model = computer.model }
        return DiveComputerInfo(vendor: ShearwaterModel.vendor, model: model, serialNumber: serial, firmware: firmware)
    }

    struct Entry: Equatable {
        var fingerprint: String
        var offset: UInt32
    }

    /// The dives newer than `knownFingerprint`, newest first. The list comes
    /// in pages of 48; reading the same address again returns the next page.
    private func diveList(after knownFingerprint: String?) async throws -> [Entry] {
        var result: [Entry] = []
        var seen: Set<String> = []
        while true {
            let page = try await upload(address: Self.listAddress, size: UInt32(Self.listPageEntries * 32), compressed: false)
            var isFull = true
            var foundNew = false
            for start in stride(from: 0, to: page.count - 31, by: 32) {
                let entry = Array(page[start..<start + 32])
                let marker = UInt16(entry[0]) << 8 | UInt16(entry[1])
                guard marker == 0xA5C4 || marker == 0x5A23 else { isFull = false; break }
                let fingerprint = Self.hex(entry[4..<8])
                if fingerprint == knownFingerprint { return result }
                // If the computer repeats a page instead of moving on, stop.
                guard seen.insert(fingerprint).inserted else { continue }
                foundNew = true
                if marker == 0xA5C4 { result.append(Entry(fingerprint: fingerprint, offset: Self.u32(entry, 20))) }
            }
            if !isFull || !foundNew { return result }
        }
    }

    private func fetchDive(at address: UInt32) async throws -> [UInt8] {
        try await upload(address: address, size: 0xFF_FFFF, compressed: true)
    }

    private func upload(address: UInt32, size: UInt32, compressed: Bool) async throws -> [UInt8] {
        let request: [UInt8] = [0x35, compressed ? 0x10 : 0x00, 0x34] + Self.bytes(address) + Self.bytes(size).dropFirst()
        _ = try await ask(request)

        var unpacker = ShearwaterUnpacker()
        var raw: [UInt8] = []
        var number: UInt8 = 1
        for _ in 0..<Self.maxBlocks {
            try Task.checkCancellation()
            let answer = try await ask([0x36, number])
            guard answer.count > 2, answer[1] == number else { throw DiveComputerError.protocolProblem }
            if compressed { try unpacker.add(answer[2...]) } else { raw += answer[2...] }
            if compressed ? unpacker.isComplete : raw.count >= Int(size) {
                _ = try await ask([0x37])
                return compressed ? unpacker.finish() : Array(raw.prefix(Int(size)))
            }
            number &+= 1
        }
        throw DiveComputerError.protocolProblem
    }

    /// Closes the computer's Bluetooth screen. It doesn't answer, and a
    /// dropped connection has nothing left to close.
    private func endSession() async {
        for packet in ShearwaterFrame.packets(for: [0x2E, 0x90, 0x20, 0x00]) { try? await link.send(packet) }
    }

    // MARK: Messages

    private func read(_ item: UInt16) async throws -> [UInt8] {
        let id = [UInt8(item >> 8), UInt8(item & 0xFF)]
        let answer = try await ask([0x22] + id)
        guard answer.count > 3, Array(answer[1...2]) == id else { throw DiveComputerError.protocolProblem }
        return Array(answer[3...])
    }

    /// Sends a command and returns the answer, which starts with the
    /// command's code plus 0x40. A refusal starts with 0x7F.
    private func ask(_ command: [UInt8]) async throws -> [UInt8] {
        for packet in ShearwaterFrame.packets(for: command) { try await link.send(packet) }
        var decoder = SLIP.Decoder()
        while true {
            let packet = try await link.receive(timeoutSeconds: Self.answerTimeout)
            guard packet.count > ShearwaterFrame.packetPrefix else { throw DiveComputerError.protocolProblem }
            guard let message = try decoder.feed(packet.dropFirst(ShearwaterFrame.packetPrefix)) else { continue }
            let answer = try ShearwaterFrame.payload(of: message)
            guard answer[0] == command[0] + 0x40 else { throw DiveComputerError.protocolProblem }
            return answer
        }
    }

    // MARK: Bytes

    static func u32(_ bytes: [UInt8], _ at: Int) -> UInt32 {
        bytes[at..<at + 4].reduce(0) { $0 << 8 | UInt32($1) }
    }

    static func bytes(_ value: UInt32) -> [UInt8] {
        [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: value >> $0) }
    }

    static func hex(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func text(_ bytes: [UInt8]) -> String? {
        let text = String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
