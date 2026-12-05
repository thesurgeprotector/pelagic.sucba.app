import Foundation
import Testing
@testable import PelagicKit

struct DivePageLayoutTests {
    @Test func defaultOrderAndStats() {
        let layout = DivePageLayout()
        #expect(layout.visibleCards == [.stats, .profile, .gas, .gear, .diveType, .conditions, .photos, .species, .buddies, .notes, .site])
        // Visibility is off by default but can be added.
        #expect(!layout.stats.contains(.visibility))
        #expect(layout.hiddenStats == [.visibility])
    }

    @Test func moveAndHideCards() {
        var layout = DivePageLayout()
        // Move "site" (last) to the top, like dragging in a list.
        layout.moveCards(from: [10], to: 0)
        #expect(layout.order.first == .site)
        layout.setCard(.photos, visible: false)
        #expect(!layout.visibleCards.contains(.photos))
        #expect(layout.order.contains(.photos)) // still in the list, just hidden
        layout.setCard(.photos, visible: true)
        #expect(layout.visibleCards.contains(.photos))
    }

    @Test func listMoveMatchesSwiftUISemantics() {
        // Destination is an index in the original array.
        #expect(DivePageLayout.moving([1, 2, 3, 4], from: [0], to: 2) == [2, 1, 3, 4])
        #expect(DivePageLayout.moving([1, 2, 3, 4], from: [3], to: 0) == [4, 1, 2, 3])
        #expect(DivePageLayout.moving([1, 2, 3, 4], from: [0, 1], to: 4) == [3, 4, 1, 2])
    }

    @Test func addAndRemoveStats() {
        var layout = DivePageLayout()
        layout.setStat(.visibility, shown: true)
        #expect(layout.stats.last == .visibility)
        layout.setStat(.visibility, shown: true) // no duplicates
        #expect(layout.stats.filter { $0 == .visibility }.count == 1)
        layout.setStat(.maxDepth, shown: false)
        #expect(!layout.stats.contains(.maxDepth))
        layout.moveStats(from: [0], to: layout.stats.count)
        #expect(layout.stats.last == .diveTime)
    }

    @Test func roundTripsAndRepairsOldOrUnknownData() throws {
        var layout = DivePageLayout()
        layout.moveCards(from: [0], to: 3)
        layout.setCard(.site, visible: false)
        let data = try JSONEncoder().encode(layout)
        #expect(try JSONDecoder().decode(DivePageLayout.self, from: data) == layout)

        // A saved order from an older version that lacks cards, with an
        // unknown card from a newer one: unknown dropped, missing ones
        // inserted after their default neighbor.
        let json = #"{"order":["notes","stats","hologram","profile"],"hiddenCards":["hologram"],"stats":["diveTime","warpSpeed"]}"#
        let repaired = try JSONDecoder().decode(DivePageLayout.self, from: Data(json.utf8))
        #expect(Set(repaired.order) == Set(DivePageLayout.Card.allCases))
        #expect(repaired.order.count == DivePageLayout.Card.allCases.count)
        #expect(repaired.order.firstIndex(of: .notes)! < repaired.order.firstIndex(of: .stats)!)
        #expect(repaired.order.firstIndex(of: .gas) == repaired.order.firstIndex(of: .profile)! + 1)
        #expect(repaired.hiddenCards.isEmpty)
        #expect(repaired.stats == [.diveTime])
    }
}
