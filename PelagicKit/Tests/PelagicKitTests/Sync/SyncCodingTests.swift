import Foundation
import Testing
@testable import PelagicKit

/// The wire format every client must read and write.
struct SyncCodingTests {
    @Test func formatsUTCWithMilliseconds() {
        let date = Date(timeIntervalSince1970: 1_773_452_467.2509) // 2026-03-14T01:41:07.2509Z
        #expect(SyncCoding.format(date) == "2026-03-14T01:41:07.250Z")
        #expect(SyncCoding.format(Date(timeIntervalSince1970: 0)) == "1970-01-01T00:00:00.000Z")
    }

    @Test(arguments: [
        ("2026-03-14T01:41:07Z", 1_773_452_467.0),
        ("2026-03-14T01:41:07.25Z", 1_773_452_467.25),
        ("2026-03-14T01:41:07.250Z", 1_773_452_467.25),
        ("2026-03-14T01:41:07.123456+00:00", 1_773_452_467.123),
        ("2026-03-14 01:41:07.123456+00", 1_773_452_467.123),
        ("2026-03-14T09:41:07+08:00", 1_773_452_467.0),
        ("2026-03-13T20:11:07.5-05:30", 1_773_452_467.5),
    ])
    func parsesPostgresAndISOTimestamps(text: String, seconds: Double) throws {
        let date = try #require(SyncCoding.parse(text))
        #expect(abs(date.timeIntervalSince1970 - seconds) < 0.0005)
    }

    @Test(arguments: ["", "yesterday", "2026-03-14", "2026-03-14T01:41:07.Z", "2026-03-14T01:41:07+8:0:0"])
    func rejectsNonTimestamps(text: String) {
        #expect(SyncCoding.parse(text) == nil)
    }

    @Test func formatAndParseRoundTrip() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000.987)
        let parsed = try #require(SyncCoding.parse(SyncCoding.format(date)))
        #expect(SyncCoding.sameInstant(parsed, date))
    }

    @Test func payloadDatesAreISOStrings() throws {
        let data = try SyncCoding.encoder.encode(SampleDives.morningReef)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let start = try #require(object["startTime"] as? String)
        #expect(start.hasSuffix("Z"))
        #expect(SyncCoding.parse(start) == SampleDives.morningReef.startTime)
    }

    @Test func diveRoundTripsThroughSyncJSON() throws {
        for dive in SampleDives.all + [SampleDives.computerLogged, SampleDives.blank] {
            let data = try SyncCoding.encoder.encode(dive)
            #expect(try SyncCoding.decoder.decode(DiveLog.self, from: data) == dive)
        }
    }

    @Test func decoderStillReadsLocalReferenceDates() throws {
        let local = try JSONEncoder().encode(SampleDives.morningReef) // Apple reference-date numbers
        #expect(try SyncCoding.decoder.decode(DiveLog.self, from: local) == SampleDives.morningReef)
    }

    @Test func truncatesToMilliseconds() {
        let date = Date(timeIntervalSince1970: 100.123_9)
        // Date counts from 2001, so allow for floating-point error.
        #expect(abs(SyncCoding.truncated(date).timeIntervalSince1970 - 100.123) < 1e-6)
        #expect(SyncCoding.sameInstant(date, SyncCoding.truncated(date)))
        #expect(!SyncCoding.sameInstant(date, date.addingTimeInterval(0.002)))
    }
}

struct SupabaseCursorTests {
    @Test(arguments: [
        ("2026-12-07T05:00:00.123456+00:00", "2026-12-07T05:00:00.123456Z"),
        ("2026-12-07T05:00:00.123456+00", "2026-12-07T05:00:00.123456Z"),
        ("2026-12-07T05:00:00.123Z", "2026-12-07T05:00:00.123Z"),
    ])
    func cursorsAreSafeInAQueryString(raw: String, sent: String) {
        #expect(SupabaseSyncRemote.urlSafe(raw) == sent)
    }
}
