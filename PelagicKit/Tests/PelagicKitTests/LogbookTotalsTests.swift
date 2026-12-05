import Foundation
import Testing
@testable import PelagicKit

struct LogbookTotalsTests {
    @Test func totalsForSampleDives() {
        let totals = LogbookTotals(dives: SampleDives.all)
        #expect(totals.diveCount == 3)
        #expect(totals.totalTimeSeconds == (52 + 58 + 45) * 60)
        #expect(totals.deepestMeters == 24.3)
        #expect(totals.longestSeconds == 58 * 60)
        #expect(totals.coldestCelsius == 25)
        #expect(totals.countryCount == 1)
        #expect(totals.siteCount == 2) // Sample Reef twice, Sample Jetty
        #expect(totals.firstDive == SampleDives.morningReef.startTime)
        #expect(totals.lastDive == SampleDives.nightShore.startTime)
    }

    @Test func emptyLogbook() {
        let totals = LogbookTotals(dives: [])
        #expect(totals.diveCount == 0)
        #expect(totals.totalTimeSeconds == 0)
        #expect(totals.deepestMeters == nil)
        #expect(totals.countryCount == 0)
        #expect(totals.firstDive == nil)
    }

    @Test func countriesByCodeOrName() {
        var a = SampleDives.blank; a.location.countryCode = "ph"
        var b = SampleDives.blank; b.location.countryCode = "PH"
        var c = SampleDives.blank; c.location.country = "Mexico"
        var d = SampleDives.blank; d.location.country = "mexico "
        #expect(LogbookTotals(dives: [a, b, c, d]).countryCount == 2)
    }

    @Test func lockerUsageCountsEachDiveOnce() {
        let id = UUID()
        var a = SampleDives.blank; a.gear.lockerItemIDs = [id, id]
        var b = SampleDives.blank; b.gear.lockerItemIDs = [id]
        let c = SampleDives.blank
        #expect(GearLockerItem.diveCounts(in: [a, b, c]) == [id: 2])
    }
}
