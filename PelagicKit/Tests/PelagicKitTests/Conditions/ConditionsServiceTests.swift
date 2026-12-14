#if canImport(SwiftData)
import Foundation
import Testing
@testable import PelagicKit

/// Background lookups: after a save and for the whole logbook.
@MainActor
struct ConditionsServiceTests {
    /// Answers every lookup with fixed readings, or fails when `offline`.
    final class StubProvider: ConditionsProvider, @unchecked Sendable {
        private let lock = NSLock()
        private var _calls: [(Coordinate, Date, Bool)] = []
        let offline: Bool
        init(offline: Bool = false) { self.offline = offline }

        var calls: [(Coordinate, Date, Bool)] { lock.withLock { _calls } }

        func conditions(at coordinate: Coordinate, hour: Date, includeSea: Bool) async throws -> MeasuredConditions {
            lock.withLock { _calls.append((coordinate, hour, includeSea)) }
            if offline { throw URLError(.notConnectedToInternet) }
            return MeasuredConditions(time: hour, coordinate: coordinate, source: "test", airTemperatureCelsius: 30, weatherCode: 0, windSpeedMetersPerSecond: 3, seaSurfaceTemperatureCelsius: 28.5, waveHeightMeters: 1.2)
        }
    }

    func make(_ provider: StubProvider, autoFill: Bool = true, pro: Bool = true, seed: [DiveLog] = []) -> (DiveStore, ConditionsService) {
        let store = DiveStore.inMemory(seed: seed)
        let service = ConditionsService(provider: provider, store: store, registry: DiveSiteRegistry(sites: []), spacing: .zero)
        service.lookupsAllowed = { pro }
        service.autoFillEnabled = { pro && autoFill }
        store.onDivesSaved = { [weak service] in service?.divesSaved($0) }
        return (store, service)
    }

    @Test func savingADiveFillsItsConditions() async throws {
        let provider = StubProvider()
        let (store, service) = make(provider)
        let dive = ConditionsAutofillTests.dive()
        try store.save(dive)
        await service.waitUntilIdle()

        let saved = try #require(try store.dive(id: dive.id))
        #expect(saved.environment.airTemperatureCelsius == 30)
        #expect(saved.environment.waves == .moderate)
        #expect(saved.environment.weather == .sunny)
        #expect(saved.environment.measured?.source == "test")
        // The fill's own save doesn't start another lookup.
        #expect(provider.calls.count == 1)
    }

    @Test func theDiversValuesSurviveTheLookup() async throws {
        let provider = StubProvider()
        let (store, service) = make(provider)
        var dive = ConditionsAutofillTests.dive()
        dive.environment.airTemperatureCelsius = 25
        dive.environment.waves = .strong
        try store.save(dive)
        await service.waitUntilIdle()

        let saved = try #require(try store.dive(id: dive.id))
        #expect(saved.environment.airTemperatureCelsius == 25)
        #expect(saved.environment.waves == .strong)
        #expect(saved.environment.surfaceTemperatureCelsius == 28.5)
        #expect(!saved.environment.autoFilled.contains(.waves))
    }

    @Test func editingAnAutoFieldMakesItTheDivers() async throws {
        let (store, service) = make(StubProvider())
        let dive = ConditionsAutofillTests.dive()
        try store.save(dive)
        await service.waitUntilIdle()

        var edited = try #require(try store.dive(id: dive.id))
        edited.environment.weather = .rain
        try store.save(edited)
        await service.waitUntilIdle()
        let saved = try #require(try store.dive(id: dive.id))
        #expect(saved.environment.weather == .rain)
        #expect(!saved.environment.autoFilled.contains(.weather))
    }

    @Test func freshwaterDivesSkipTheSea() async throws {
        let provider = StubProvider()
        let (store, service) = make(provider)
        var lake = ConditionsAutofillTests.dive()
        lake.environment.water = .fresh
        try store.save(lake)
        await service.waitUntilIdle()
        #expect(provider.calls.first?.2 == false)
    }

    @Test func nothingIsLookedUpWithoutProOrWithTheSettingOff() async throws {
        for (pro, autoFill) in [(false, true), (true, false)] {
            let provider = StubProvider()
            let (store, service) = make(provider, autoFill: autoFill, pro: pro)
            try store.save(ConditionsAutofillTests.dive())
            await service.waitUntilIdle()
            #expect(provider.calls.isEmpty)
        }
    }

    @Test func offlineLeavesTheDiveAsItWas() async throws {
        let (store, service) = make(StubProvider(offline: true))
        let dive = ConditionsAutofillTests.dive()
        try store.save(dive)
        await service.waitUntilIdle()
        #expect(try store.dive(id: dive.id) == dive)
    }

    @Test func fillPastDivesCoversTheLogbook() async throws {
        let withPin = ConditionsAutofillTests.dive()
        let noPin = ConditionsAutofillTests.dive(pin: nil)
        var done = ConditionsAutofillTests.dive(start: "2024-05-01T03:00:00Z")
        done.environment.measured = MeasuredConditions(time: ConditionsAutofill.targetHour(for: done), coordinate: ConditionsAutofillTests.pin, source: "test")
        let provider = StubProvider()
        // Auto-fill off, so only the explicit run looks anything up.
        let (store, service) = make(provider, autoFill: false, seed: [withPin, noPin, done])

        service.fillPastDives()
        #expect(service.progress == .running(done: 0, total: 1))
        await service.waitUntilIdle()
        #expect(service.progress == .finished(filled: 1, noLocation: 1, failed: 0))
        #expect(provider.calls.count == 1)
        #expect(try store.dive(id: withPin.id)?.environment.measured != nil)
    }

    @Test func fillPastDivesCountsFailures() async throws {
        let (_, service) = make(StubProvider(offline: true), seed: [ConditionsAutofillTests.dive()])
        service.fillPastDives()
        await service.waitUntilIdle()
        #expect(service.progress == .finished(filled: 0, noLocation: 0, failed: 1))
    }

    @Test func fillPastDivesWithNothingToDoFinishesAtOnce() {
        let (_, service) = make(StubProvider(), seed: [ConditionsAutofillTests.dive(pin: nil)])
        service.fillPastDives()
        #expect(service.progress == .finished(filled: 0, noLocation: 1, failed: 0))
    }
}
#endif
