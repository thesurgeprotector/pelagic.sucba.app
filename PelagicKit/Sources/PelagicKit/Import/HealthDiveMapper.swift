import Foundation

/// Turns what a health store holds about diving into log entries. Knows
/// nothing about HealthKit: the app reads the store and fills these types,
/// so another platform's health store can use the same rules.
///
/// Rules (the spec other platforms follow):
/// - A dive is a run of depth readings at `submergedMeters` or deeper. A
///   break of more than `surfaceBreakSeconds` starts another dive, which is
///   how Apple's Depth app splits dives too.
/// - Inside a diving workout every such run is a dive. A diving workout
///   with no depth readings is one dive with the workout's times.
/// - Runs outside every workout count too (the Depth app can record without
///   a workout), but readings during another sport, such as a swim, do not.
/// - A run outside a workout that is shallower than `suggestedDepthMeters`
///   or shorter than `suggestedDurationSeconds` may be a snorkel or a dip.
///   It is offered but not suggested.
/// - The profile keeps the deepest reading of every `profileStepSeconds`.
public enum HealthDiveMapper {
    public static let submergedMeters = 1.0
    public static let surfaceBreakSeconds: TimeInterval = 10 * 60
    public static let suggestedDepthMeters = 4.0
    public static let suggestedDurationSeconds: TimeInterval = 5 * 60
    public static let profileStepSeconds: TimeInterval = 5
    /// How old a temperature or heart rate reading may be to go with a depth.
    static let temperatureAgeSeconds: TimeInterval = 5 * 60
    static let heartRateAgeSeconds: TimeInterval = 60

    /// One measurement: meters, °C or beats per minute.
    public struct Reading: Sendable, Equatable {
        public var date: Date
        public var value: Double
        public init(date: Date, value: Double) {
            self.date = date
            self.value = value
        }
    }

    /// An underwater diving workout.
    public struct Workout: Sendable, Equatable {
        public var id: UUID
        public var start: Date
        public var end: Date
        /// The zone it was recorded in, when the store knows.
        public var timeZoneIdentifier: String?
        /// The app that recorded it, e.g. a dive computer app on the watch.
        public var sourceName: String?
        /// Where it began, when the store has a route.
        public var coordinate: Coordinate?

        public init(id: UUID, start: Date, end: Date, timeZoneIdentifier: String? = nil, sourceName: String? = nil, coordinate: Coordinate? = nil) {
            self.id = id
            self.start = start
            self.end = end
            self.timeZoneIdentifier = timeZoneIdentifier
            self.sourceName = sourceName
            self.coordinate = coordinate
        }
    }

    /// A dive found in the store, before its other readings are fetched.
    public struct Session: Sendable, Equatable, Identifiable {
        /// Stays the same each time the store is read, to skip dives
        /// already imported.
        public var id: String
        public var start: Date
        public var end: Date
        public var workout: Workout?
        /// Readings from `start` to `end`, in order. Empty when unknown.
        public var depths: [Reading]

        public init(id: String, start: Date, end: Date, workout: Workout? = nil, depths: [Reading] = []) {
            self.id = id
            self.start = start
            self.end = end
            self.workout = workout
            self.depths = depths
        }

        public var maxDepthMeters: Double? { depths.map(\.value).max() }

        /// False for what may be a snorkel or a dip rather than a dive.
        public var isSuggested: Bool {
            workout != nil || ((maxDepthMeters ?? 0) >= suggestedDepthMeters && end.timeIntervalSince(start) >= suggestedDurationSeconds)
        }
    }

    // MARK: Finding dives

    /// `otherActivities`: when other sports were recorded.
    public static func sessions(workouts: [Workout], depths: [Reading], otherActivities: [ClosedRange<Date>] = []) -> [Session] {
        let depths = depths.filter { $0.value.isFinite }.sorted { $0.date < $1.date }
        var sessions: [Session] = []
        var taken: [ClosedRange<Date>] = []

        for workout in workouts.sorted(by: { $0.start < $1.start }) where workout.end > workout.start {
            // Two apps can record the same dive; the first workout keeps it.
            guard !taken.contains(where: { $0.contains(midpoint(workout)) }) else { continue }
            let span = workout.start...workout.end
            taken.append(span)
            let runs = runs(in: slice(depths, span))
            if runs.isEmpty {
                sessions.append(Session(id: workout.id.uuidString, start: workout.start, end: workout.end, workout: workout))
            }
            for (index, run) in runs.enumerated() {
                let id = index == 0 ? workout.id.uuidString : "\(workout.id.uuidString)-\(index + 1)"
                sessions.append(Session(id: id, start: run[0].date, end: run[run.count - 1].date, workout: workout, depths: run))
            }
        }

        let busy = taken + otherActivities
        let loose = depths.filter { reading in !busy.contains { $0.contains(reading.date) } }
        for run in runs(in: loose) {
            let start = run[0].date
            sessions.append(Session(id: "depth-\(Int(start.timeIntervalSince1970))", start: start, end: run[run.count - 1].date, depths: run))
        }
        return sessions.sorted { $0.start < $1.start }
    }

    private static func midpoint(_ workout: Workout) -> Date {
        workout.start.addingTimeInterval(workout.end.timeIntervalSince(workout.start) / 2)
    }

    /// The readings in `span`, found by halving: a store can hold a million.
    static func slice(_ sorted: [Reading], _ span: ClosedRange<Date>) -> ArraySlice<Reading> {
        func firstIndex(where past: (Reading) -> Bool) -> Int {
            var low = 0, high = sorted.count
            while low < high {
                let middle = (low + high) / 2
                if past(sorted[middle]) { high = middle } else { low = middle + 1 }
            }
            return low
        }
        let from = firstIndex { $0.date >= span.lowerBound }
        let to = firstIndex { $0.date > span.upperBound }
        return sorted[from..<max(from, to)]
    }

    /// Each run from its first submerged reading to its last. A single
    /// reading is a splash, not a dive.
    private static func runs(in sorted: some Collection<Reading>) -> [[Reading]] {
        var runs: [[Reading]] = []
        var current: [Reading] = []
        var lastSubmerged: Int = 0
        func close() {
            if lastSubmerged > 0 { runs.append(Array(current[0...lastSubmerged])) }
            current = []
            lastSubmerged = 0
        }
        for reading in sorted {
            let submerged = reading.value >= submergedMeters
            if !current.isEmpty, reading.date.timeIntervalSince(current[lastSubmerged].date) > surfaceBreakSeconds { close() }
            if current.isEmpty, !submerged { continue }
            current.append(reading)
            if submerged { lastSubmerged = current.count - 1 }
        }
        close()
        return runs
    }

    // MARK: Log entries

    public static func diveLog(from session: Session, waterTemperatures: [Reading] = [], heartRates: [Reading] = [], importedAt: Date) -> DiveLog {
        var dive = DiveLog(startTime: session.start, timeZoneIdentifier: session.workout?.timeZoneIdentifier)
        dive.details.durationSeconds = session.end.timeIntervalSince(session.start)
        dive.location.coordinate = session.workout?.coordinate

        let temperatures = waterTemperatures.sorted { $0.date < $1.date }
        let beats = heartRates.sorted { $0.date < $1.date }
        dive.samples = thinned(session.depths, from: session.start).map { reading in
            DiveSample(
                timeSeconds: reading.date.timeIntervalSince(session.start),
                depthMeters: max(0, reading.value),
                temperatureCelsius: latest(temperatures, at: reading.date, within: temperatureAgeSeconds),
                heartRateBPM: latest(beats, at: reading.date, within: heartRateAgeSeconds)
            )
        }
        if dive.samples.isEmpty {
            dive.environment.bottomTemperatureCelsius = slice(temperatures, session.start...session.end).map(\.value).min()
        }

        let computer = DiveComputerInfo(vendor: "Apple", model: "Apple Watch", fingerprint: session.id)
        dive.source = .file(FileImportInfo(format: .appleHealth, sourceDiveID: session.id, importedAt: importedAt, computer: computer))
        dive.gear.computer = computer.displayName
        ImportParsing.completeFromSamples(&dive)
        return dive
    }

    /// The deepest reading of each step, so short peaks and the maximum stay.
    static func thinned(_ readings: [Reading], from start: Date) -> [Reading] {
        var kept: [Reading] = []
        var step = -1
        for reading in readings {
            let index = Int(reading.date.timeIntervalSince(start) / profileStepSeconds)
            if index == step {
                if reading.value > kept[kept.count - 1].value { kept[kept.count - 1] = reading }
            } else {
                kept.append(reading)
                step = index
            }
        }
        return kept
    }

    /// The last reading at or before `date`, unless it is too old.
    private static func latest(_ sorted: [Reading], at date: Date, within age: TimeInterval) -> Double? {
        slice(sorted, date.addingTimeInterval(-age)...date).last?.value
    }
}
