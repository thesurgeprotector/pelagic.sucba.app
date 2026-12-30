import Foundation
import Testing
@testable import PelagicKit

private let peregrine = DiveComputerInfo(vendor: "Shearwater", model: "Peregrine TX", serialNumber: "SAMPLE01")
private let nineAM = DownloadedDive.Start.clockTime(year: 2026, month: 5, day: 4, hour: 9, minute: 30, second: 15)

private func convert(_ dive: DownloadedDive) throws -> DiveLog {
    try #require(DownloadedDiveConversion.diveLog(from: dive, computer: peregrine))
}

struct DownloadedDiveConversionTests {
    @Test func keepsTheComputersClockTime() throws {
        let dive = try convert(DownloadedDive(fingerprint: "aa", start: nineAM))
        #expect(dive.startTime == ISO8601DateFormatter().date(from: "2026-05-04T09:30:15Z"))
        #expect(dive.timeZoneIdentifier == "UTC") // clock time, moved once the dive has a place
    }

    @Test func anExactMomentHasNoZoneYet() throws {
        let moment = Date(timeIntervalSince1970: 1_780_000_000)
        let dive = try convert(DownloadedDive(fingerprint: "aa", start: .moment(moment)))
        #expect(dive.startTime == moment)
        #expect(dive.timeZoneIdentifier == nil)
    }

    @Test func rejectsAnImpossibleDate() {
        let start = DownloadedDive.Start.clockTime(year: 2026, month: 0, day: 0, hour: 0, minute: 0, second: 0)
        #expect(DownloadedDiveConversion.diveLog(from: DownloadedDive(fingerprint: "aa", start: start), computer: peregrine) == nil)
    }

    @Test func carriesSummaryAndComputer() throws {
        let dive = try convert(DownloadedDive(
            fingerprint: "0a0b0c0d", start: nineAM, durationSeconds: 2700, maxDepthMeters: 18.2, averageDepthMeters: 11,
            minTemperatureCelsius: 24, surfaceTemperatureCelsius: 27, water: .salt,
            gradientFactorLow: 40, gradientFactorHigh: 85, decoModel: "Bühlmann GF 40/85", isFreedive: false
        ))
        #expect(dive.details.durationSeconds == 2700)
        #expect(dive.details.maxDepthMeters == 18.2)
        #expect(dive.details.averageDepthMeters == 11)
        #expect(dive.environment.bottomTemperatureCelsius == 24)
        #expect(dive.environment.surfaceTemperatureCelsius == 27)
        #expect(dive.environment.water == .salt)
        #expect(dive.tech.gradientFactorLow == 40)
        #expect(dive.tech.gradientFactorHigh == 85)
        #expect(dive.manualNumber == nil)
        #expect(dive.gear.computer == "Shearwater Peregrine TX")
        #expect(dive.source.computer?.fingerprint == "0a0b0c0d")
        #expect(dive.source.computer?.serialNumber == "SAMPLE01")
        #expect(dive.source.computer?.decoModel == "Bühlmann GF 40/85")
    }

    @Test func worksOutWhatTheComputerLeftOut() throws {
        let dive = try convert(DownloadedDive(fingerprint: "aa", start: nineAM, samples: [
            .init(timeSeconds: 0, depthMeters: 0, temperatureCelsius: 26),
            .init(timeSeconds: 60, depthMeters: 10, temperatureCelsius: 23),
            .init(timeSeconds: 120, depthMeters: 0, temperatureCelsius: 25),
        ]))
        #expect(dive.details.maxDepthMeters == 10)
        #expect(dive.details.durationSeconds == 120)
        #expect(dive.details.averageDepthMeters == 5)
        #expect(dive.environment.bottomTemperatureCelsius == 23)
    }

    @Test func tankTakesTheBreathedGasAndPressuresFromTheProfile() throws {
        let dive = try convert(DownloadedDive(
            fingerprint: "aa", start: nineAM,
            gases: [GasMix(oxygen: 0.21), GasMix(oxygen: 0.32)],
            tanks: [.init()],
            samples: [
                .init(timeSeconds: 0, depthMeters: 1, tankPressuresBar: [0: 200], gasIndex: 1),
                .init(timeSeconds: 60, depthMeters: 12, tankPressuresBar: [0: 0]), // no signal
                .init(timeSeconds: 120, depthMeters: 2, tankPressuresBar: [0: 90]),
            ]
        ))
        // The air mix was only programmed in, never breathed.
        #expect(dive.gas.tanks == [TankUse(mix: GasMix(oxygen: 0.32), startPressureBar: 200, endPressureBar: 90)])
        #expect(dive.samples[1].tankPressuresBar.isEmpty)
        // Starting on a gas is not a switch.
        #expect(dive.samples.allSatisfy { $0.events.isEmpty })
    }

    @Test func aBreathedGasWithoutATankGetsOne() throws {
        let dive = try convert(DownloadedDive(
            fingerprint: "aa", start: nineAM,
            gases: [GasMix(oxygen: 0.21), GasMix(oxygen: 0.5), GasMix(oxygen: 1)],
            tanks: [.init(gasIndex: 0, startPressureBar: 210, endPressureBar: 80)],
            samples: [
                .init(timeSeconds: 0, depthMeters: 1, gasIndex: 0),
                .init(timeSeconds: 60, depthMeters: 21),
                .init(timeSeconds: 90, gasIndex: 1), // switch reported between depth readings
                .init(timeSeconds: 120, depthMeters: 20),
            ]
        ))
        #expect(dive.gas.tanks.map(\.mix.oxygen) == [0.21, 0.5])
        #expect(dive.samples.count == 3)
        #expect(dive.samples[1].events == [.gasSwitch(tankIndex: 1)])
    }

    @Test func withoutTanksTheFirstGasIsKept() throws {
        let dive = try convert(DownloadedDive(fingerprint: "aa", start: nineAM, gases: [GasMix(oxygen: 0.32), GasMix(oxygen: 0.5)]))
        #expect(dive.gas.tanks == [TankUse(mix: GasMix(oxygen: 0.32))])
    }

    @Test func ignoresIndexesThatPointNowhere() throws {
        let dive = try convert(DownloadedDive(
            fingerprint: "aa", start: nineAM, gases: [.air], tanks: [.init(gasIndex: 7)],
            samples: [.init(timeSeconds: 0, depthMeters: 3, tankPressuresBar: [4: 100], gasIndex: 9)]
        ))
        #expect(dive.gas.tanks == [TankUse(mix: .air)])
        #expect(dive.samples[0].tankPressuresBar.isEmpty)
    }

    @Test func carriesDecoReadings() throws {
        let dive = try convert(DownloadedDive(fingerprint: "aa", start: nineAM, samples: [
            .init(timeSeconds: 0, depthMeters: 30, heartRateBPM: 80, ppo2Bar: 1.2, ndlSeconds: 300),
            .init(timeSeconds: 10, depthMeters: 30, decoStopDepthMeters: 6, decoStopSeconds: 120),
        ]))
        #expect(dive.samples[0].ndlSeconds == 300)
        #expect(dive.samples[0].heartRateBPM == 80)
        #expect(dive.samples[0].ppo2Bar == 1.2)
        #expect(dive.samples[1].decoStopDepthMeters == 6)
        #expect(dive.samples[1].decoStopSeconds == 120)
    }

    @Test func displayNameDoesNotRepeatTheMaker() {
        #expect(DiveComputerInfo(vendor: "Shearwater", model: "Teric").displayName == "Shearwater Teric")
        #expect(DiveComputerInfo(vendor: "Shearwater", model: "Shearwater Teric").displayName == "Shearwater Teric")
        #expect(DiveComputerInfo(vendor: "", model: "").displayName == "")
    }
}

struct DownloadDeduplicationTests {
    private func download(_ fingerprint: String, hour: Int = 9) throws -> DiveLog {
        try convert(DownloadedDive(fingerprint: fingerprint, start: .clockTime(year: 2026, month: 5, day: 4, hour: hour, minute: 0, second: 0), maxDepthMeters: 18))
    }

    @Test func matchesTheSameDiveFromAFile() throws {
        // The file wrote its own kind of fingerprint for the same dive.
        var imported = try download("subsurface-id")
        imported.source = .file(FileImportInfo(format: .subsurface, importedAt: .now, computer: imported.source.computer))
        #expect(ImportDeduplication.isDuplicate(imported, try download("0a0b0c0d")))
    }

    @Test func matchesADiveMovedToItsPlacesZone() throws {
        let fresh = try download("0a0b0c0d")
        var logged = fresh
        logged.source = .manual
        let moved = try #require(DiveTimeZone.placed(logged, in: TimeZone(identifier: "America/Los_Angeles")!))
        #expect(moved.startTime != fresh.startTime)
        #expect(ImportDeduplication.isDuplicate(moved, fresh))
        #expect(ImportDeduplication.isDuplicate(fresh, moved))
        #expect(!ImportDeduplication.isDuplicate(moved, try download("0a0b0c0e", hour: 11)))
    }

    @Test func twoDownloadsFromOneComputerAreTwoDives() throws {
        #expect(!ImportDeduplication.isDuplicate(try download("01"), try download("02")))
        #expect(ImportDeduplication.isDuplicate(try download("01"), try download("01")))
    }
}
