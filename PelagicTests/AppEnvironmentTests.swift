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

    @Test func displayNameComesFromInfoPlist() {
        #expect(!Brand.appName.isEmpty)
        #expect(Brand.appName != "App")
        #expect(Brand.proName.hasSuffix(" Pro"))
    }
}
