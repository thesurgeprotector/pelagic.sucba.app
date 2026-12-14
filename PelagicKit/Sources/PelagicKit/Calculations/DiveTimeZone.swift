import Foundation

/// Puts each dive in its place's own time zone (Serge, 2026-12-14: sunrise
/// times were wrong because dives logged at home kept the phone's zone).
///
/// A dive's times show in `timeZoneIdentifier`. Dives typed in by hand get
/// the phone's zone when logged, and most dive files carry local clock time
/// with no zone (kept as "UTC" clock time). Neither is the site's zone when
/// the diver logs a trip after coming home.
///
/// Rules (the spec other platforms follow):
/// - The place is the dive's pin, else its registry site's pin.
/// - No zone saved (a file whose times carried their own offset): the
///   moment is right, so only the zone is set.
/// - A different zone saved (the phone's, or "UTC" clock time): the clock
///   time the diver saw is kept and read in the place's zone, so the
///   moment moves.
/// - The same zone: nothing changes.
public enum DiveTimeZone {
    /// The dive in `zone`, or nil when nothing changes.
    public static func placed(_ dive: DiveLog, in zone: TimeZone) -> DiveLog? {
        guard dive.timeZoneIdentifier != zone.identifier else { return nil }
        var result = dive
        result.timeZoneIdentifier = zone.identifier
        if let saved = dive.timeZoneIdentifier, let old = TimeZone(identifier: saved) {
            result.startTime = sameClockTime(dive.startTime, from: old, to: zone)
        }
        return result
    }

    /// The moment that shows the same clock time in `to` as `date` shows in `from`.
    public static func sameClockTime(_ date: Date, from: TimeZone, to: TimeZone) -> Date {
        var source = Calendar(identifier: .gregorian)
        source.timeZone = from
        var target = Calendar(identifier: .gregorian)
        target.timeZone = to
        let parts = source.dateComponents([.year, .month, .day, .hour, .minute, .second, .nanosecond], from: date)
        return target.date(from: parts) ?? date
    }

    /// Places closer than this share a lookup (about 11 km at the equator).
    public static func cacheKey(_ c: Coordinate) -> String {
        String(format: "%.1f,%.1f", c.latitude, c.longitude)
    }
}

/// Finds the time zone at a place. The app uses Apple's geocoder; tests
/// pass a fixed answer. Throws when offline.
public protocol PlaceTimeZoneLookup: Sendable {
    func timeZone(at coordinate: Coordinate) async throws -> TimeZone?
}
