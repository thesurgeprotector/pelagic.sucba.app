import Foundation

// Shearwater computers wrap every message three times: a small header, SLIP
// framing (RFC 1055), and over Bluetooth LE a two-byte "packet n of m" prefix.
//
// Written from the Dive Computer Protocols specification (MIT/Apache-2.0),
// https://github.com/michidk/divecomputer-rs, docs/spec/families/shearwater.md
// at commit 867ad00. Not derived from libdivecomputer: keep its code out.

/// SLIP framing: one end byte closes each message.
enum SLIP {
    static let end: UInt8 = 0xC0
    static let escape: UInt8 = 0xDB
    static let escapedEnd: UInt8 = 0xDC
    static let escapedEscape: UInt8 = 0xDD

    static func encode(_ message: [UInt8]) -> [UInt8] {
        message.flatMap { byte -> [UInt8] in
            switch byte {
            case end: [escape, escapedEnd]
            case escape: [escape, escapedEscape]
            default: [byte]
            }
        } + [end]
    }

    /// Collects bytes as they arrive and returns a message once its end byte is in.
    struct Decoder {
        private var message: [UInt8] = []
        private var afterEscape = false

        mutating func feed(_ bytes: some Sequence<UInt8>) throws(DiveComputerError) -> [UInt8]? {
            for byte in bytes {
                if afterEscape {
                    afterEscape = false
                    switch byte {
                    case escapedEnd: message.append(end)
                    case escapedEscape: message.append(escape)
                    default: throw .protocolProblem
                    }
                } else if byte == escape {
                    afterEscape = true
                } else if byte == end {
                    // Back-to-back end bytes are empty messages: skip them.
                    if !message.isEmpty {
                        defer { message = [] }
                        return message
                    }
                } else {
                    message.append(byte)
                }
            }
            return nil
        }
    }
}

enum ShearwaterFrame {
    static let packetSize = 20
    static let packetPrefix = 2
    static let maxPayload = 254

    /// A command as the Bluetooth packets to write, in order.
    static func packets(for payload: [UInt8]) -> [[UInt8]] {
        precondition(payload.count <= maxPayload)
        let stream = SLIP.encode([0xFF, 0x01, UInt8(payload.count + 1), 0x00] + payload)
        let room = packetSize - packetPrefix
        let slices = stride(from: 0, to: stream.count, by: room).map { Array(stream[$0..<min($0 + room, stream.count)]) }
        return slices.enumerated().map { [UInt8(slices.count), UInt8($0.offset)] + $0.element }
    }

    /// The payload inside an unframed answer, once its header checks out.
    static func payload(of message: [UInt8]) throws(DiveComputerError) -> [UInt8] {
        guard message.count > 4, message[0] == 0x01, message[1] == 0xFF, message[3] == 0x00,
              Int(message[2]) == message.count - 4 + 1 else { throw .protocolProblem }
        return Array(message[4...])
    }
}

/// Dives travel compressed: runs of zeros are packed into 9-bit codes, and
/// each 32-byte record is sent as its difference from the one before.
struct ShearwaterUnpacker {
    private(set) var output: [UInt8] = []
    /// The end-of-data code has been read.
    private(set) var isComplete = false

    /// Adds one block. Codes never span two blocks.
    mutating func add(_ block: some Collection<UInt8>) throws(DiveComputerError) {
        guard block.count * 8 % 9 == 0 else { throw .protocolProblem }
        var bits = 0
        var bitCount = 0
        for byte in block where !isComplete {
            bits = bits << 8 | Int(byte)
            bitCount += 8
            guard bitCount >= 9 else { continue }
            bitCount -= 9
            let code = bits >> bitCount & 0x1FF
            bits &= (1 << bitCount) - 1
            if code == 0 {
                isComplete = true
            } else if code & 0x100 != 0 {
                output.append(UInt8(code & 0xFF))
            } else {
                output.append(contentsOf: repeatElement(0, count: code))
            }
        }
    }

    /// The finished dive, with each record's difference undone.
    func finish() -> [UInt8] {
        var bytes = output
        for i in bytes.indices.dropFirst(32) { bytes[i] ^= bytes[i - 32] }
        return bytes
    }
}
