import Foundation
import Testing
@testable import PelagicKit

struct DiveAutofillTests {
    @Test func lastDiveIsTheMostRecentBeforeTheDate() {
        let all = SampleDives.all
        #expect(DiveAutofill.lastDive(before: SampleDives.nightShore.startTime, in: all)?.id == SampleDives.afternoonReef.id)
        #expect(DiveAutofill.lastDive(before: .distantFuture, in: all)?.id == SampleDives.nightShore.id)
        // Logging a dive older than every logged one still offers the newest.
        #expect(DiveAutofill.lastDive(before: .distantPast, in: all)?.id == SampleDives.nightShore.id)
        #expect(DiveAutofill.lastDive(before: .now, in: []) == nil)
    }

    @Test func copyLastDiveTakesRepeatingFieldsOnly() {
        var draft = SampleDives.blank
        draft.details.maxDepthMeters = 18
        draft.gas.tanks = [TankUse(endPressureBar: 70)]
        draft.notes.text = "Mine"

        let filled = DiveAutofill.copyingLastDive(SampleDives.morningReef, into: draft)

        // Copied
        #expect(filled.location == SampleDives.morningReef.location)
        // Conditions the diver typed are copied; looked-up ones are not.
        #expect(filled.environment.water == .salt)
        #expect(filled.environment.airTemperatureCelsius == 30)
        #expect(filled.environment.current == .light)
        #expect(filled.environment.waves == nil)
        #expect(filled.environment.weather == nil)
        #expect(filled.environment.measured == nil)
        #expect(filled.environment.autoFilled.isEmpty)
        #expect(filled.gear == SampleDives.morningReef.gear)
        #expect(filled.people == SampleDives.morningReef.people)
        #expect(filled.details.diveTypes == [.boat, .reef])
        #expect(filled.gas.tanks.first?.setup == SampleDives.morningReef.gas.tanks.first?.setup)
        #expect(filled.gas.tanks.first?.startPressureBar == 200)
        // Kept from the draft
        #expect(filled.id == draft.id)
        #expect(filled.startTime == draft.startTime)
        #expect(filled.details.maxDepthMeters == 18)
        #expect(filled.details.durationSeconds == nil)
        #expect(filled.gas.tanks.first?.endPressureBar == 70)
        #expect(filled.notes.text == "Mine")
        #expect(filled.samples.isEmpty)
        #expect(filled.source == .manual)
    }

    @Test func suggestionsPickTheMostUsedValue() {
        let s = DiveAutofill.suggestions(from: SampleDives.all)
        #expect(s.weightKilograms == 4)              // 4, 4, 2
        #expect(s.siteName == "Sample Reef (placeholder)")
        #expect(s.tankSetup?.mix == .nitrox(32))     // 2 of 3
        #expect(s.suit == ExposureSuit(kind: .wetsuit, thicknessMillimeters: 3))
        #expect(s.water == .salt)
        #expect(s.buddies.first == "Alex (sample)")
        #expect(s.diveTypes.prefix(2) == [.boat, .reef])
    }

    @Test func tiesGoToTheMostRecentValue() {
        var older = SampleDives.morningReef
        older.gear.weightKilograms = 6
        var newer = SampleDives.nightShore
        newer.gear.weightKilograms = 3
        #expect(DiveAutofill.suggestions(from: [older, newer]).weightKilograms == 3)
    }

    @Test func noHistoryMeansNoSuggestions() {
        #expect(DiveAutofill.suggestions(from: []) == .none)
    }

    @Test func blankStringsAreIgnored() {
        var a = SampleDives.blank
        a.location.siteName = "   "
        #expect(DiveAutofill.suggestions(from: [a]).siteName == nil)
    }

    @Test func newDiveStartsWithMostUsedWaterElseSalt() {
        let zone = TimeZone(identifier: "Asia/Manila")!
        let blank = DiveAutofill.newDive(startTime: .now, timeZone: zone, history: [])
        #expect(blank.environment.water == .salt)
        #expect(blank.timeZoneIdentifier == "Asia/Manila")

        var lake = SampleDives.blank
        lake.environment.water = .fresh
        #expect(DiveAutofill.newDive(startTime: .now, timeZone: zone, history: [lake]).environment.water == .fresh)
    }

    @Test func suggestsMostUsedTags() {
        var a = SampleDives.blank
        a.notes.tags = ["turtle", "drift"]
        var b = SampleDives.blank
        b.notes.tags = ["turtle", " "]
        var c = SampleDives.blank
        c.notes.tags = ["night"]
        let tags = DiveAutofill.suggestions(from: [a, b, c]).tags
        #expect(tags.first == "turtle")
        #expect(Set(tags) == ["turtle", "drift", "night"])
    }
}
