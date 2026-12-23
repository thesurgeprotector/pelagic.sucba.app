import Foundation

/// One dive as a dive computer handed it over, before it becomes a
/// `DiveLog`. Independent of the library or protocol that read it, so every
/// platform can fill it in and share `DownloadedDiveConversion`.
/// All values are metric.
public struct DownloadedDive: Sendable, Equatable {
    /// When the dive began, as the computer recorded it.
    public enum Start: Sendable, Equatable {
        /// The computer's own clock, with no time zone (most computers).
        case clockTime(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int)
        /// An exact moment, from a computer that knows its UTC offset.
        case moment(Date)
    }

    /// A gas mix set on the computer, as fractions.
    public typealias Gas = GasMix

    public struct Tank: Sendable, Equatable {
        /// Index into `gases`; nil when the computer doesn't say.
        public var gasIndex: Int?
        public var startPressureBar: Double?
        public var endPressureBar: Double?
        public var waterCapacityLiters: Double?
        public var workingPressureBar: Double?

        public init(gasIndex: Int? = nil, startPressureBar: Double? = nil, endPressureBar: Double? = nil, waterCapacityLiters: Double? = nil, workingPressureBar: Double? = nil) {
            self.gasIndex = gasIndex
            self.startPressureBar = startPressureBar
            self.endPressureBar = endPressureBar
            self.waterCapacityLiters = waterCapacityLiters
            self.workingPressureBar = workingPressureBar
        }
    }

    public struct Sample: Sendable, Equatable {
        public var timeSeconds: TimeInterval
        public var depthMeters: Double?
        public var temperatureCelsius: Double?
        /// Keyed by index into `tanks`.
        public var tankPressuresBar: [Int: Double]
        /// Set on the sample where the diver switched to this gas (index into `gases`).
        public var gasIndex: Int?
        public var heartRateBPM: Double?
        public var ppo2Bar: Double?
        public var ndlSeconds: TimeInterval?
        public var decoStopDepthMeters: Double?
        public var decoStopSeconds: TimeInterval?
        public var events: [SampleEvent]

        public init(timeSeconds: TimeInterval, depthMeters: Double? = nil, temperatureCelsius: Double? = nil, tankPressuresBar: [Int: Double] = [:], gasIndex: Int? = nil, heartRateBPM: Double? = nil, ppo2Bar: Double? = nil, ndlSeconds: TimeInterval? = nil, decoStopDepthMeters: Double? = nil, decoStopSeconds: TimeInterval? = nil, events: [SampleEvent] = []) {
            self.timeSeconds = timeSeconds
            self.depthMeters = depthMeters
            self.temperatureCelsius = temperatureCelsius
            self.tankPressuresBar = tankPressuresBar
            self.gasIndex = gasIndex
            self.heartRateBPM = heartRateBPM
            self.ppo2Bar = ppo2Bar
            self.ndlSeconds = ndlSeconds
            self.decoStopDepthMeters = decoStopDepthMeters
            self.decoStopSeconds = decoStopSeconds
            self.events = events
        }
    }

    /// The computer's id for this dive, as lowercase hex. The computer uses
    /// it to stop at the last dive it already sent.
    public var fingerprint: String
    public var start: Start
    public var durationSeconds: TimeInterval?
    public var maxDepthMeters: Double?
    public var averageDepthMeters: Double?
    public var minTemperatureCelsius: Double?
    public var surfaceTemperatureCelsius: Double?
    public var water: WaterType?
    public var gases: [Gas]
    public var tanks: [Tank]
    public var gradientFactorLow: Int?
    public var gradientFactorHigh: Int?
    /// e.g. "Bühlmann GF 30/70".
    public var decoModel: String?
    public var isFreedive: Bool
    public var coordinate: Coordinate?
    public var samples: [Sample]

    public init(fingerprint: String, start: Start, durationSeconds: TimeInterval? = nil, maxDepthMeters: Double? = nil, averageDepthMeters: Double? = nil, minTemperatureCelsius: Double? = nil, surfaceTemperatureCelsius: Double? = nil, water: WaterType? = nil, gases: [Gas] = [], tanks: [Tank] = [], gradientFactorLow: Int? = nil, gradientFactorHigh: Int? = nil, decoModel: String? = nil, isFreedive: Bool = false, coordinate: Coordinate? = nil, samples: [Sample] = []) {
        self.fingerprint = fingerprint
        self.start = start
        self.durationSeconds = durationSeconds
        self.maxDepthMeters = maxDepthMeters
        self.averageDepthMeters = averageDepthMeters
        self.minTemperatureCelsius = minTemperatureCelsius
        self.surfaceTemperatureCelsius = surfaceTemperatureCelsius
        self.water = water
        self.gases = gases
        self.tanks = tanks
        self.gradientFactorLow = gradientFactorLow
        self.gradientFactorHigh = gradientFactorHigh
        self.decoModel = decoModel
        self.isFreedive = isFreedive
        self.coordinate = coordinate
        self.samples = samples
    }
}
