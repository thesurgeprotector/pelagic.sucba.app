import Foundation
import Testing
@testable import PelagicKit

/// Dives are shown in their place's time zone (Serge, 2026-12-14: sunrise
/// times were off for dives logged with the phone in another zone).
struct TimeZoneTests {
    static let bimini = Coordinate(latitude: 25.73, longitude: -79.30)
    static let nassau = TimeZone(identifier: "America/Nassau")!
    static func utc(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    static func dive(_ start: String, zone: String?) -> DiveLog {
        var dive = DiveLog(startTime: utc(start), timeZoneIdentifier: zone)
        dive.location.coordinate = bimini
        return dive
    }

    @Test func aDiveLoggedOnPacificTimeKeepsItsClockTime() throws {
        // Typed as 10:00 with the phone on Pacific time (18:00 UTC).
        let logged = Self.dive("2024-12-14T18:00:00Z", zone: "America/Los_Angeles")
        let placed = try #require(DiveTimeZone.placed(logged, in: Self.nassau))
        #expect(placed.timeZoneIdentifier == "America/Nassau")
        // 10:00 in the Bahamas is 15:00 UTC.
        #expect(placed.startTime == Self.utc("2024-12-14T15:00:00Z"))
    }

    @Test func fileClockTimeKeptAsUTCMoves() throws {
        let imported = Self.dive("2024-07-01T10:00:00Z", zone: "UTC")
        let placed = try #require(DiveTimeZone.placed(imported, in: Self.nassau))
        // 10:00 in July (daylight time, UTC-4) is 14:00 UTC.
        #expect(placed.startTime == Self.utc("2024-07-01T14:00:00Z"))
    }

    @Test func aFileTimeWithItsOwnOffsetOnlyGetsTheZone() throws {
        let exact = Self.dive("2024-12-14T15:00:00Z", zone: nil)
        let placed = try #require(DiveTimeZone.placed(exact, in: Self.nassau))
        #expect(placed.startTime == exact.startTime)
        #expect(placed.timeZoneIdentifier == "America/Nassau")
    }

    @Test func theRightZoneChangesNothing() {
        #expect(DiveTimeZone.placed(Self.dive("2024-12-14T15:00:00Z", zone: "America/Nassau"), in: Self.nassau) == nil)
    }

    @Test func sunriseAtBiminiInItsOwnZone() throws {
        // Mid-December at Bimini: sunrise about 6:55 am, sunset about 5:28 pm Eastern.
        let placed = try #require(DiveTimeZone.placed(Self.dive("2024-12-14T18:00:00Z", zone: "America/Los_Angeles"), in: Self.nassau))
        let sun = SunTimes.day(containing: placed.startTime, at: Self.bimini)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = placed.timeZone
        let rise = try #require(sun.sunrise), set = try #require(sun.sunset)
        #expect(calendar.component(.hour, from: rise) == 6)
        #expect(calendar.component(.hour, from: set) == 17)
    }

    @Test func cacheKeyGroupsNearbyPlaces() {
        #expect(DiveTimeZone.cacheKey(Self.bimini) == "25.7,-79.3")
        #expect(DiveTimeZone.cacheKey(Coordinate(latitude: 25.74, longitude: -79.28)) == "25.7,-79.3")
    }

    struct FixedLookup: PlaceTimeZoneLookup {
        var zone: TimeZone?
        func timeZone(at coordinate: Coordinate) async throws -> TimeZone? { zone }
    }

    @MainActor @Test func serviceMovesDivesAndRemembersThePlace() async throws {
        let logged = Self.dive("2024-12-14T18:00:00Z", zone: "America/Los_Angeles")
        let store = DiveStore.inMemory(seed: [logged])
        let defaults = UserDefaults(suiteName: "tz-\(UUID())")!
        let service = PlaceTimeZoneService(lookup: FixedLookup(zone: Self.nassau), store: store, defaults: defaults)
        #expect(service.needsCheck(logged))
        service.checkAll()
        await service.waitUntilIdle()
        let moved = try #require(try store.dive(id: logged.id))
        #expect(moved.timeZoneIdentifier == "America/Nassau")
        #expect(moved.startTime == Self.utc("2024-12-14T15:00:00Z"))
        #expect(!service.needsCheck(moved))
        // Remembered for the next launch.
        let again = PlaceTimeZoneService(lookup: FixedLookup(zone: nil), store: store, defaults: defaults)
        #expect(!again.needsCheck(moved))
    }

    @MainActor @Test func openSeaUsesTheNauticalZone() async throws {
        let logged = Self.dive("2024-12-14T18:00:00Z", zone: "UTC")
        let store = DiveStore.inMemory(seed: [logged])
        let service = PlaceTimeZoneService(lookup: FixedLookup(zone: nil), store: store, defaults: UserDefaults(suiteName: "tz-\(UUID())")!)
        service.checkAll()
        await service.waitUntilIdle()
        // -79.3° / 15 ≈ -5 h: 18:00 clock time is 23:00 UTC.
        #expect(try store.dive(id: logged.id)?.startTime == Self.utc("2024-12-14T23:00:00Z"))
    }
}
