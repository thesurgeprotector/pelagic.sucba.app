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

    @Test func displayNameComesFromInfoPlist() {
        #expect(!Brand.appName.isEmpty)
        #expect(Brand.appName != "App")
        #expect(Brand.proName.hasSuffix(" Pro"))
    }
}
