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
        #expect(SurfaceInterval.seconds(for: SampleDives.afternoonReef, in: all) == 2 * 3600 + 48 * 60)
        #expect(SurfaceInterval.seconds(for: SampleDives.morningReef, in: all) == nil)

        var typed = SampleDives.afternoonReef
        typed.details.surfaceIntervalOverrideSeconds = 3600
        #expect(SurfaceInterval.seconds(for: typed, in: all) == 3600)
    }
}
