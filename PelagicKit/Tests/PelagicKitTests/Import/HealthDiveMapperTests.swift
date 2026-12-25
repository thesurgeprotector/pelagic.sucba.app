import Foundation
import Testing
@testable import PelagicKit

private let nine = Date(timeIntervalSince1970: 1_780_000_000)
private func at(_ minutes: Double) -> Date { nine.addingTimeInterval(minutes * 60) }
private func reading(_ minutes: Double, _ value: Double) -> HealthDiveMapper.Reading { .init(date: at(minutes), value: value) }

/// A reading a minute: down to `depth`, along the bottom and up.
private func dive(from start: Double, minutes: Int, depth: Double) -> [HealthDiveMapper.Reading] {
    (0...minutes).map { reading(start + Double($0), $0 == 0 || $0 == minutes ? 1.2 : depth) }
}

private func workout(_ start: Double, _ end: Double, zone: String? = nil) -> HealthDiveMapper.Workout {
    .init(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!, start: at(start), end: at(end), timeZoneIdentifier: zone, coordinate: Coordinate(latitude: 1, longitude: 2))
}

struct HealthDiveMapperTests {
    @Test func aWorkoutBecomesADiveTimedFromTheWater() throws {
        let sessions = HealthDiveMapper.sessions(workouts: [workout(0, 60)], depths: [reading(1, 0.3)] + dive(from: 5, minutes: 40, depth: 18) + [reading(46, 0.2)])
        let session = try #require(sessions.first)
        #expect(sessions.count == 1)
        #expect(session.start == at(5))
        #expect(session.end == at(45))
        #expect(session.maxDepthMeters == 18)
        #expect(session.isSuggested)
    }

    @Test func aLongSurfaceBreakSplitsAWorkout() {
        let depths = dive(from: 0, minutes: 30, depth: 20) + dive(from: 41, minutes: 25, depth: 12)
        let sessions = HealthDiveMapper.sessions(workouts: [workout(0, 90)], depths: depths)
        #expect(sessions.map(\.id) == ["00000000-0000-0000-0000-0000000000AA", "00000000-0000-0000-0000-0000000000AA-2"])
        #expect(sessions.map(\.start) == [at(0), at(41)])
    }

    @Test func aBreakOfExactlyTenMinutesIsStillOneDive() {
        let depths = dive(from: 0, minutes: 30, depth: 20) + [reading(35, 0)] + dive(from: 40, minutes: 25, depth: 12)
        #expect(HealthDiveMapper.sessions(workouts: [workout(0, 90)], depths: depths).count == 1)
    }

    @Test func aWorkoutWithNoDepthKeepsItsOwnTimes() throws {
        let session = try #require(HealthDiveMapper.sessions(workouts: [workout(3, 48)], depths: []).first)
        #expect(session.start == at(3) && session.end == at(48))
        let dive = HealthDiveMapper.diveLog(from: session, waterTemperatures: [reading(10, 22), reading(20, 19), reading(70, 4)], importedAt: nine)
        #expect(dive.samples.isEmpty)
        #expect(dive.details.durationSeconds == TimeInterval(45 * 60))
        #expect(dive.details.maxDepthMeters == nil)
        #expect(dive.environment.bottomTemperatureCelsius == 19)
    }

    @Test func depthOutsideAWorkoutCountsButNotDuringASwim() {
        let loose = dive(from: 0, minutes: 30, depth: 15)
        let swim = dive(from: 100, minutes: 30, depth: 2)
        let sessions = HealthDiveMapper.sessions(workouts: [], depths: loose + swim, otherActivities: [at(95)...at(140)])
        #expect(sessions.count == 1)
        #expect(sessions[0].id == "depth-\(Int(nine.timeIntervalSince1970))")
        #expect(sessions[0].isSuggested)
    }

    @Test func aShallowOrShortDipIsOfferedButNotSuggested() {
        let snorkel = HealthDiveMapper.sessions(workouts: [], depths: dive(from: 0, minutes: 30, depth: 3))
        let dip = HealthDiveMapper.sessions(workouts: [], depths: dive(from: 0, minutes: 3, depth: 10))
        #expect(snorkel.map(\.isSuggested) == [false])
        #expect(dip.map(\.isSuggested) == [false])
    }

    @Test func aSingleReadingIsNoDive() {
        #expect(HealthDiveMapper.sessions(workouts: [], depths: [reading(0, 9)]).isEmpty)
    }

    @Test func twoAppsRecordingOneDiveGiveOneDive() {
        var other = workout(1, 44)
        other.id = UUID()
        #expect(HealthDiveMapper.sessions(workouts: [workout(0, 45), other], depths: dive(from: 2, minutes: 40, depth: 18)).count == 1)
    }

    @Test func theLogEntryHasProfileTemperatureHeartRateAndPlace() throws {
        let session = try #require(HealthDiveMapper.sessions(workouts: [workout(0, 60, zone: "Asia/Manila")], depths: dive(from: 5, minutes: 40, depth: 18)).first)
        let dive = HealthDiveMapper.diveLog(from: session, waterTemperatures: [reading(5, 28), reading(20, 26)], heartRates: [reading(6, 80)], importedAt: nine)
        #expect(dive.startTime == at(5))
        #expect(dive.timeZoneIdentifier == "Asia/Manila")
        #expect(dive.details.maxDepthMeters == 18)
        #expect(dive.details.durationSeconds == TimeInterval(40 * 60))
        #expect(dive.environment.bottomTemperatureCelsius == 26)
        #expect(dive.location.coordinate == Coordinate(latitude: 1, longitude: 2))
        #expect(dive.gear.computer == "Apple Watch")
        #expect(dive.source.fileInfo?.format == .appleHealth)
        #expect(dive.samples.count == 41)
        #expect(dive.samples[1].temperatureCelsius == 28)
        #expect(dive.samples[1].heartRateBPM == 80)
        #expect(dive.samples[3].heartRateBPM == nil) // two minutes old
        #expect(dive.samples[11].temperatureCelsius == nil) // eleven minutes old
    }

    @Test func theProfileKeepsTheDeepestOfEachStep() {
        let readings = [0.0, 1, 2, 3, 4, 5, 6].map { HealthDiveMapper.Reading(date: nine.addingTimeInterval($0), value: $0 == 2 ? 9 : 5) }
        #expect(HealthDiveMapper.thinned(readings, from: nine).map(\.value) == [9, 5])
        #expect(HealthDiveMapper.thinned(readings, from: nine)[0].date == nine.addingTimeInterval(2))
    }

    @Test func readingHealthTwiceFindsTheSameDives() throws {
        let sessions = HealthDiveMapper.sessions(workouts: [workout(0, 60)], depths: dive(from: 5, minutes: 40, depth: 18))
        let first = HealthDiveMapper.diveLog(from: sessions[0], importedAt: nine)
        var edited = first
        edited.startTime = at(500) // the diver changed the time after importing
        edited.details.maxDepthMeters = 25
        let again = HealthDiveMapper.diveLog(from: sessions[0], importedAt: at(1))
        #expect(ImportDeduplication.split([again], existing: [edited]).new.isEmpty)
        // It survives storage, so this holds after a restart too.
        let stored = try JSONDecoder().decode(DiveLog.self, from: JSONEncoder().encode(first))
        #expect(stored.source == first.source)
    }

    @Test func aDiveAlreadyLoggedFromAnotherComputerIsSkipped() {
        let session = HealthDiveMapper.sessions(workouts: [workout(0, 60)], depths: dive(from: 5, minutes: 40, depth: 18))[0]
        var logged = DiveLog(startTime: at(6))
        logged.details.maxDepthMeters = 18.4
        logged.source = .diveComputer(DiveComputerInfo(vendor: "Shearwater", model: "Peregrine TX", fingerprint: "ab"))
        #expect(ImportDeduplication.split([HealthDiveMapper.diveLog(from: session, importedAt: nine)], existing: [logged]).duplicates.count == 1)
    }
}
