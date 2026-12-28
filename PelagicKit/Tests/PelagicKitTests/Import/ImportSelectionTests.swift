import Foundation
import Testing
@testable import PelagicKit

struct ImportSelectionTests {
    private let dives = (0..<4).map { _ in UUID() }
    /// The last one may be a snorkel.
    private var selection: ImportSelection { ImportSelection(offered: dives, suggested: Set(dives.prefix(3))) }

    @Test func nothingStartsTicked() {
        #expect(selection.chosen.isEmpty)
        #expect(!selection.hasAllSuggested)
    }

    @Test func tickingOneDiveChoosesOnlyThatDive() {
        var picked = selection
        picked.toggle(dives[1])
        #expect(picked.chosen == [dives[1]])
        picked.toggle(dives[1])
        #expect(picked.chosen.isEmpty)
    }

    @Test func selectAllLeavesOutPossibleSnorkels() {
        var picked = selection
        picked.toggleAllSuggested()
        #expect(picked.chosen == Set(dives.prefix(3)))
        #expect(picked.hasAllSuggested)
    }

    @Test func deselectAllKeepsASnorkelTickedByHand() {
        var picked = selection
        picked.toggle(dives[3])
        picked.toggleAllSuggested()
        picked.toggleAllSuggested()
        #expect(picked.chosen == [dives[3]])
    }

    @Test func selectAllFinishesAPartlyTickedList() {
        var picked = selection
        picked.toggle(dives[0])
        picked.toggleAllSuggested()
        #expect(picked.chosen == Set(dives.prefix(3)))
    }

    @Test func divesNotOnOfferCannotBeTicked() {
        var picked = selection
        picked.toggle(UUID())
        #expect(picked.chosen.isEmpty)
    }

    @Test func onlySnorkelsMeansNothingToSelectAll() {
        var picked = ImportSelection(offered: dives, suggested: [])
        picked.toggleAllSuggested()
        #expect(picked.chosen.isEmpty)
        #expect(!picked.hasAllSuggested)
    }
}
