import Foundation

/// The hour-by-hour weather and sea forecast for one place: from yesterday
/// (for recent rain) to about a week ahead. Metric and UTC like everything
/// stored; `timeZoneIdentifier` says which day an hour belongs to at the
/// place. Model estimates on a grid, like `MeasuredConditions`.
public struct SiteForecast: Codable, Sendable, Equatable {
    public var coordinate: Coordinate
    public var fetchedAt: Date
    /// The place's own zone (IANA id). Nil when the source didn't say.
    public var timeZoneIdentifier: String?
    /// False for fresh water, where no sea readings were asked for.
    public var includesSea: Bool
    /// One entry per hour, oldest first.
    public var hours: [MeasuredConditions]

    public init(coordinate: Coordinate, fetchedAt: Date = .now, timeZoneIdentifier: String? = nil, includesSea: Bool = true, hours: [MeasuredConditions]) {
        self.coordinate = coordinate
        self.fetchedAt = fetchedAt
        self.timeZoneIdentifier = timeZoneIdentifier
        self.includesSea = includesSea
        self.hours = hours.sorted { $0.time < $1.time }
    }

    /// The place's zone, else whole hours from the longitude (as at sea).
    public var timeZone: TimeZone {
        timeZoneIdentifier.flatMap(TimeZone.init(identifier:))
            ?? TimeZone(secondsFromGMT: Int((coordinate.longitude / 15).rounded()) * 3_600)
            ?? .gmt
    }

    /// The forecast for the hour nearest `date`, or nil outside the forecast.
    public func hour(nearest date: Date) -> MeasuredConditions? {
        guard let best = hours.min(by: { abs($0.time.timeIntervalSince(date)) < abs($1.time.timeIntervalSince(date)) }),
              abs(best.time.timeIntervalSince(date)) <= 1_800 else { return nil }
        return best
    }

    /// Rain in the 24 hours up to and including `date`, millimeters. Nil
    /// when fewer than 12 of those hours are known.
    public func rainMillimeters(in24HoursBefore date: Date) -> Double? {
        let known = hours.filter { $0.time <= date && $0.time > date.addingTimeInterval(-86_400) }.compactMap(\.precipitationMillimeters)
        return known.count >= 12 ? known.reduce(0, +) : nil
    }

    /// Sea levels by hour, for the tide.
    public var seaLevels: [TideStage.Sample] {
        hours.compactMap { hour in hour.seaLevelMeters.map { TideStage.Sample(time: hour.time, meters: $0) } }
    }
}

/// An official weather or marine warning in force at a place.
public struct MarineAlert: Codable, Sendable, Equatable, Identifiable {
    public enum Level: String, Codable, Sendable {
        /// Dangerous conditions are happening or about to.
        case warning
        /// Hazardous for smaller boats or less experienced people.
        case advisory
        /// Possible later, or for information.
        case watch
    }

    public var id: String
    /// The issuer's name for it, e.g. "Small Craft Advisory".
    public var event: String
    public var headline: String?
    public var level: Level
    public var starts: Date?
    public var ends: Date?

    public init(id: String, event: String, headline: String? = nil, level: Level, starts: Date? = nil, ends: Date? = nil) {
        self.id = id
        self.event = event
        self.headline = headline
        self.level = level
        self.starts = starts
        self.ends = ends
    }

    /// In force at any point between two moments. An unknown start or end
    /// counts as open.
    public func isActive(from start: Date, to end: Date) -> Bool {
        (starts ?? .distantPast) <= end && (ends ?? .distantFuture) >= start
    }
}
