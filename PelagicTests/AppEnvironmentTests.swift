import Foundation
import Testing
import PelagicKit
@testable import Pelagic

@MainActor
struct AppEnvironmentTests {
    @Test func debugBuildsStartAsPro() {
        #if DEBUG
        #expect(EntitlementsService.defaultForBuild().isPro)
        #endif
    }

    /// Runs in the app, which has an App Group: the dives must not move there.
    @Test func divesStayInTheAppsOwnFolder() {
        let store = DiveStore.liveConfiguration.url
        #expect(store.deletingLastPathComponent().standardizedFileURL == URL.applicationSupportDirectory.standardizedFileURL)
        #expect(store.lastPathComponent == "default.store")
    }

    @Test func deletingADiveLeavesTheOthers() throws {
        let env = AppEnvironment.preview()
        let before = try env.dives.allDives()
        let gone = try #require(before.first)
        try env.deleteDive(gone)
        #expect(try env.dives.allDives().map(\.id) == before.dropFirst().map(\.id))
    }

    @Test func aLongSwipeOnlyShowsTheDeleteButton() {
        let swipe = RowSwipe()
        let dive = UUID()
        swipe.drag(dive, by: -400, from: 0)
        #expect(swipe.isDragging)
        swipe.release(velocity: -3_000)
        #expect(swipe.row == dive)
        #expect(swipe.offset == -RowSwipe.buttonWidth)
        #expect(!swipe.isDragging)
    }

    @Test func aShortSwipeClosesAgain() {
        let swipe = RowSwipe()
        swipe.drag(UUID(), by: -20, from: 0)
        swipe.release(velocity: 0)
        #expect(swipe.offset == 0)
    }

    @Test func displayNameComesFromInfoPlist() {
        #expect(!Brand.appName.isEmpty)
        #expect(Brand.appName != "App")
        #expect(Brand.proName.hasSuffix(" Pro"))
    }
}
