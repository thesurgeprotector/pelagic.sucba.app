import Testing
@testable import PelagicKit

@MainActor
struct EntitlementsServiceTests {
    @Test func proGetsFullAccessToEveryProFeature() {
        let service = EntitlementsService(source: StubEntitlementSource(tier: .pro), initialTier: .pro)
        for feature in ProFeature.allCases {
            #expect(service.access(to: feature) == .full)
        }
    }

    @Test func freeAndLapsedGetReadOnlyNeverHidden() {
        let service = EntitlementsService(source: StubEntitlementSource(tier: .free))
        for feature in ProFeature.allCases {
            #expect(service.access(to: feature) == .readOnly)
            #expect(service.access(to: feature).canEdit == false)
        }
    }

    @Test func refreshReadsTheSource() async {
        let service = EntitlementsService(source: StubEntitlementSource(tier: .pro), initialTier: .free)
        #expect(service.isPro == false)
        await service.refresh()
        #expect(service.isPro)
    }

    @Test func debugOverrideWinsAndCanBeCleared() {
        let service = EntitlementsService(source: StubEntitlementSource(tier: .free))
        service.debugOverride = .pro
        #expect(service.isPro)
        service.debugOverride = nil
        #expect(service.isPro == false)
    }
}
