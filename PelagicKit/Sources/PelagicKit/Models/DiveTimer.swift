import Foundation

/// The stopwatch someone on the surface runs: dive time while diving, then
/// the surface interval. A plain value, so every platform counts alike.
///
/// It is a convenience for logging, never dive guidance: it knows nothing
/// about depth or gas.
public struct DiveTimer: Codable, Sendable, Equatable {
    public enum Phase: Codable, Sendable, Equatable, Hashable {
        case idle
        case diving(since: Date)
        case surface(since: Date)
    }

    /// A timed dive that hasn't been logged yet.
    public struct TimedDive: Codable, Sendable, Equatable, Identifiable {
        public var id: UUID
        public var start: Date
        public var end: Date
        public var timeZoneIdentifier: String

        public init(id: UUID = UUID(), start: Date, end: Date, timeZoneIdentifier: String) {
            self.id = id
            self.start = start
            self.end = end
            self.timeZoneIdentifier = timeZoneIdentifier
        }

        public var durationSeconds: TimeInterval { end.timeIntervalSince(start) }
    }

    public private(set) var phase: Phase
    /// Timed dives waiting to be logged, oldest first.
    public private(set) var unlogged: [TimedDive]

    public init(phase: Phase = .idle, unlogged: [TimedDive] = []) {
        self.phase = phase
        self.unlogged = unlogged
    }

    public var isDiving: Bool {
        if case .diving = phase { true } else { false }
    }

    /// Starts a dive, ending any surface interval. Does nothing mid-dive, so
    /// a second tap never restarts the clock.
    public mutating func startDive(at date: Date) {
        guard !isDiving else { return }
        phase = .diving(since: date)
    }

    /// Ends the dive, keeps it to be logged and starts the surface interval.
    public mutating func endDive(at date: Date, timeZone: TimeZone) {
        guard case .diving(let start) = phase else { return }
        // The clock can be set back mid-dive; a dive never ends before it began.
        let end = max(start, date)
        unlogged.append(TimedDive(start: start, end: end, timeZoneIdentifier: timeZone.identifier))
        phase = .surface(since: end)
    }

    /// The dive `resumeDive` would go back to: the one just ended, while it
    /// is still unlogged.
    public var resumableDive: TimedDive? {
        guard case .surface(let since) = phase, let last = unlogged.last, last.end == since else { return nil }
        return last
    }

    /// Takes back an "end dive" tapped by mistake: the clock runs on.
    public mutating func resumeDive() {
        guard let dive = resumableDive else { return }
        unlogged.removeLast()
        phase = .diving(since: dive.start)
    }

    /// Stops the clock. A dive in progress is thrown away; dives already
    /// ended stay to be logged.
    public mutating func stop() { phase = .idle }

    /// Forgets a timed dive, once it is logged or the diver doesn't want it.
    public mutating func remove(id: UUID) { unlogged.removeAll { $0.id == id } }

    /// A new log entry for a timed dive, with the diver's usual defaults.
    /// It has the timed dive's id, so logging it twice updates one dive.
    public static func draft(for timed: TimedDive, history: [DiveLog], defaults: LoggingDefaults = .init(), units: UnitPreferences = .metric) -> DiveLog {
        let zone = TimeZone(identifier: timed.timeZoneIdentifier) ?? .current
        var dive = DiveAutofill.newDive(id: timed.id, startTime: timed.start, timeZone: zone, history: history, defaults: defaults, units: units)
        dive.details.durationSeconds = timed.durationSeconds
        return dive
    }
}
