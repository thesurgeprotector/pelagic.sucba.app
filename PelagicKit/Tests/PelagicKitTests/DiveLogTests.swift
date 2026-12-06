import Foundation
import Testing
@testable import PelagicKit

struct DiveLogTests {
    @Test func codableRoundTrip() throws {
        for dive in SampleDives.all + [SampleDives.blank] {
            let data = try JSONEncoder().encode(dive)
            let decoded = try JSONDecoder().decode(DiveLog.self, from: data)
            #expect(decoded == dive)
        }
    }

    @Test func displayTitleFallsBackToSite() {
        var dive = SampleDives.morningReef
        #expect(dive.displayTitle == "Sample Reef (placeholder)")
        dive.title = "  Manta cleaning station  "
        #expect(dive.displayTitle == "Manta cleaning station")
        #expect(SampleDives.blank.displayTitle == nil)
    }

    @Test func endTimeNeedsDuration() {
        #expect(SampleDives.blank.endTime == nil)
        #expect(SampleDives.morningReef.endTime == SampleDives.morningReef.startTime.addingTimeInterval(52 * 60))
    }

    @Test(arguments: [
        (GasMix.air, GasMix.Kind.air),
        (GasMix.nitrox(32), .nitrox),
        (GasMix(oxygen: 0.18, helium: 0.45), .trimix),
        (GasMix(oxygen: 1.0), .oxygen),
        (GasMix(oxygen: 0.2, helium: 0.8), .heliox),
    ])
    func gasKind(mix: GasMix, kind: GasMix.Kind) {
        #expect(mix.kind == kind)
    }

    @Test func ratingIsClampedToOneToFive() {
        #expect(DiveNotes(rating: 9).rating == 5)
        #expect(DiveNotes(rating: 0).rating == 1)
        #expect(DiveNotes().rating == nil)
    }

    @Test func primaryTankEditsTheFirstTank() {
        var gas = DiveGas()
        gas.primary = TankUse(startPressureBar: 200)
        #expect(gas.tanks.count == 1)
        gas.primary?.endPressureBar = 50
        #expect(gas.tanks[0].endPressureBar == 50)
    }

    @Test func surfaceIntervalFromPreviousDive() {
        let all = SampleDives.all
        // Morning dive: 01:30 + 52 min = 02:22; afternoon starts 05:10 → 2 h 48 min.
        #expect(SurfaceInterval.seconds(for: SampleDives.afternoonReef, in: all) == TimeInterval(2 * 3600 + 48 * 60))
        #expect(SurfaceInterval.seconds(for: SampleDives.morningReef, in: all) == nil)

        var typed = SampleDives.afternoonReef
        typed.details.surfaceIntervalOverrideSeconds = 3600
        #expect(SurfaceInterval.seconds(for: typed, in: all) == 3600)
    }
}

struct DiveValidationTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func sampleDivesAreClean() {
        for dive in SampleDives.all {
            #expect(DiveValidation.warnings(for: dive, now: now).isEmpty)
        }
    }

    @Test func catchesImpossibleValues() {
        var dive = SampleDives.morningReef
        dive.details.averageDepthMeters = 30
        dive.details.bottomTimeSeconds = 90 * 60
        dive.gas.tanks[0].endPressureBar = 210
        dive.details.safetyStop = SafetyStop(depthMeters: 40, durationSeconds: 180)
        let warnings = DiveValidation.warnings(for: dive, now: now)
        #expect(warnings == [.averageDeeperThanMax, .bottomTimeLongerThanDuration, .endPressureAboveStart, .safetyStopDeeperThanMax])
    }

    @Test func futureAndExtremeDives() {
        var dive = SampleDives.blank
        dive.startTime = now.addingTimeInterval(86_400)
        dive.details.maxDepthMeters = 120
        dive.details.durationSeconds = 7 * 3600
        #expect(DiveValidation.warnings(for: dive, now: now) == [.startInFuture, .unusuallyDeep, .unusuallyLong])
    }

    @Test func missingValuesNeverWarn() {
        #expect(DiveValidation.warnings(for: SampleDives.blank, now: now).isEmpty)
    }
}

@MainActor
struct PreferencesStoreTests {
    private func freshDefaults() -> UserDefaults {
        let name = "PreferencesStoreTests.\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }

    @Test func firstLaunchFollowsRegionThenPersists() {
        let defaults = freshDefaults()
        let us = PreferencesStore(defaults: defaults, locale: Locale(identifier: "en_US"))
        #expect(us.units == .imperial)

        us.units = UnitPreferences(system: .metric, pressure: .psi)
        let reopened = PreferencesStore(defaults: defaults, locale: Locale(identifier: "en_US"))
        #expect(reopened.units == UnitPreferences(system: .metric, pressure: .psi))
    }

    @Test func metricRegion() {
        #expect(PreferencesStore(defaults: freshDefaults(), locale: Locale(identifier: "de_DE")).units == .metric)
    }
}

struct TankPresetTests {
    @Test func idsAreUniqueAndSpecsCarryTheirID() {
        let ids = TankPreset.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        for preset in TankPreset.all {
            #expect(preset.spec.presetID == preset.id)
            #expect(preset.spec.material != nil)
            #expect((preset.spec.waterCapacityLiters ?? 0) > 0)
        }
    }

    @Test func aluminum80IsAbout80CubicFeet() throws {
        let al80 = try #require(TankPreset.preset(id: "al80"))
        let cubicFeet = UnitConversion.cubicFeet(fromLiters: try #require(al80.spec.nominalGasVolumeLiters))
        #expect(abs(cubicFeet - 80) < 1)
    }

    @Test func matchingFindsPresetBySpecWithoutID() {
        let typed = TankSpec(waterCapacityLiters: 11.1, workingPressureBar: 207, material: .aluminum)
        #expect(TankPreset.matching(typed)?.id == "al80")
        #expect(TankPreset.matching(TankSpec(waterCapacityLiters: 3)) == nil)
    }
}

struct DiveLogDecodingTests {
    @Test func missingSectionsDecodeAsEmpty() throws {
        let json = #"{"id":"00000000-0000-0000-0000-00000000D009","startTime":0}"#
        let dive = try JSONDecoder().decode(DiveLog.self, from: Data(json.utf8))
        #expect(dive.startTime == Date(timeIntervalSinceReferenceDate: 0))
        #expect(dive.tech == DiveTech())
        #expect(dive.gas.tanks.isEmpty)
        #expect(dive.source == .manual)
        #expect(dive.title.isEmpty)
    }

    @Test func gasMixRecreational() {
        #expect(GasMix.air.isRecreational)
        #expect(GasMix.nitrox(36).isRecreational)
        #expect(GasMix(oxygen: 0.21, helium: 0.35).isRecreational == false)
    }

    @Test func emptyTankSlotsAreLeftOutOfTheCard() {
        var gas = DiveGas(tanks: [
            TankUse(startPressureBar: 200, endPressureBar: 100),
            TankUse(startPressureBar: 0, endPressureBar: 0),
            TankUse(),
            TankUse(mix: GasMix(oxygen: 0.5, helium: 0)),
        ])
        #expect(gas.tanksWithData.map(\.index) == [0, 3])
        gas.tanks = [TankUse(), TankUse()]
        #expect(gas.tanksWithData.map(\.index) == [0])
        gas.tanks = []
        #expect(gas.tanksWithData.isEmpty)
    }
}
