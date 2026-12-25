import Foundation

/// Where a dive's data came from. Imports keep enough to detect duplicates
/// when the same file or computer is imported twice.
public enum DiveSource: Codable, Sendable, Equatable {
    case manual
    case file(FileImportInfo)
    case diveComputer(DiveComputerInfo)

    /// Computer info from either a direct download or an imported file.
    public var computer: DiveComputerInfo? {
        switch self {
        case .manual: nil
        case .file(let info): info.computer
        case .diveComputer(let info): info
        }
    }

    /// The import record, for dives that came from a file.
    public var fileInfo: FileImportInfo? {
        if case .file(let info) = self { return info }
        return nil
    }
}

public struct FileImportInfo: Codable, Sendable, Equatable {
    public var format: ImportFormat
    /// The dive's id inside the source file, when it has one.
    public var sourceDiveID: String?
    public var importedAt: Date
    /// The dive computer that recorded the dive, when the file says.
    public var computer: DiveComputerInfo?
    /// The dive's number in the file (the computer's count). Shown for
    /// reference; the log numbers dives by date.
    public var sourceDiveNumber: Int?

    public init(format: ImportFormat, sourceDiveID: String? = nil, importedAt: Date, computer: DiveComputerInfo? = nil, sourceDiveNumber: Int? = nil) {
        self.format = format
        self.sourceDiveID = sourceDiveID
        self.importedAt = importedAt
        self.computer = computer
        self.sourceDiveNumber = sourceDiveNumber
    }
}

public enum ImportFormat: String, Codable, Sendable, CaseIterable {
    case uddf
    case subsurface
    case shearwater
    case garminFIT
    case macDive
    case csv
    /// Read from photos of a paper logbook.
    case paperLog
    /// Read from Apple Health on the iPhone (Apple Watch dives), not a file.
    case appleHealth
}

/// The dive computer that recorded a dive. Bluetooth download (v2) and
/// file imports that carry computer info both fill this in.
public struct DiveComputerInfo: Codable, Sendable, Equatable {
    public var vendor: String
    public var model: String
    public var serialNumber: String?
    public var firmware: String?
    /// The computer's own dive number, kept separately from the log number.
    public var computerDiveNumber: Int?
    /// Fingerprint the computer gives each dive, used to skip dives
    /// already downloaded.
    public var fingerprint: String?
    /// Decompression model and settings, e.g. "Bühlmann ZHL-16C GF 30/70".
    public var decoModel: String?

    public init(vendor: String, model: String, serialNumber: String? = nil, firmware: String? = nil, computerDiveNumber: Int? = nil, fingerprint: String? = nil, decoModel: String? = nil) {
        self.vendor = vendor
        self.model = model
        self.serialNumber = serialNumber
        self.firmware = firmware
        self.computerDiveNumber = computerDiveNumber
        self.fingerprint = fingerprint
        self.decoModel = decoModel
    }
}

/// One point of the dive profile. Time is seconds since entry.
public struct DiveSample: Codable, Sendable, Equatable {
    public var timeSeconds: TimeInterval
    public var depthMeters: Double
    public var temperatureCelsius: Double?
    /// Tank pressure keyed by index into `DiveGas.tanks`.
    public var tankPressuresBar: [Int: Double]
    public var events: [SampleEvent]
    /// Heart rate from a strap or wrist sensor, beats per minute.
    public var heartRateBPM: Double?
    /// Partial pressure of oxygen breathed, bar (calculated or measured).
    public var ppo2Bar: Double?
    /// No-decompression time left, seconds. Nil when not recorded or in deco.
    public var ndlSeconds: TimeInterval?
    /// Depth of the next required decompression stop, meters. Nil or 0 when
    /// not in deco.
    public var decoStopDepthMeters: Double?
    /// Time required at that stop, seconds.
    public var decoStopSeconds: TimeInterval?

    public init(
        timeSeconds: TimeInterval,
        depthMeters: Double,
        temperatureCelsius: Double? = nil,
        tankPressuresBar: [Int: Double] = [:],
        events: [SampleEvent] = [],
        heartRateBPM: Double? = nil,
        ppo2Bar: Double? = nil,
        ndlSeconds: TimeInterval? = nil,
        decoStopDepthMeters: Double? = nil,
        decoStopSeconds: TimeInterval? = nil
    ) {
        self.timeSeconds = timeSeconds
        self.depthMeters = depthMeters
        self.temperatureCelsius = temperatureCelsius
        self.tankPressuresBar = tankPressuresBar
        self.events = events
        self.heartRateBPM = heartRateBPM
        self.ppo2Bar = ppo2Bar
        self.ndlSeconds = ndlSeconds
        self.decoStopDepthMeters = decoStopDepthMeters
        self.decoStopSeconds = decoStopSeconds
    }
}

public enum SampleEvent: Codable, Sendable, Equatable {
    case gasSwitch(tankIndex: Int)
    case ascentRateWarning
    case decoStopViolation
    case safetyStopStart
    case bookmark
    case other(String)
}
