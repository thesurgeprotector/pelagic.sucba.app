#if canImport(SwiftData)
import Foundation
import Testing
@testable import PelagicKit

@MainActor
struct DiveStoreTests {
    @Test func savesAndReadsBackNewestFirst() throws {
        let store = DiveStore.inMemory()
        for dive in SampleDives.all { try store.save(dive) }
        let dives = try store.allDives()
        #expect(dives.map(\.id) == SampleDives.all.reversed().map(\.id))
        #expect(dives.last == SampleDives.morningReef)
    }

    @Test func keptDivesFollowEverySaveAndDelete() throws {
        let store = DiveStore.inMemory(seed: SampleDives.all)
        #expect(try store.allDives().count == 3)
        var dive = SampleDives.nightShore
        dive.title = "Kept, then edited"
        try store.save(dive)
        #expect(try store.allDives().first { $0.id == dive.id }?.title == "Kept, then edited")
        try store.delete(id: dive.id)
        #expect(try store.allDives().count == 2)
        var new = SampleDives.morningReef
        new.id = UUID()
        try store.save([new])
        #expect(try store.allDives().contains { $0.id == new.id })
    }

    @Test func saveUpdatesAnExistingDive() throws {
        let store = DiveStore.inMemory(seed: SampleDives.all)
        var dive = SampleDives.nightShore
        dive.title = "Edited"
        dive.manualNumber = 99
        try store.save(dive)
        #expect(try store.allDives().count == 3)
        #expect(try store.dive(id: dive.id)?.title == "Edited")
        #expect(try store.numbers()[dive.id] == 99)
    }

    @Test func numbersFollowStartingNumberAndDeletes() throws {
        let store = DiveStore.inMemory(seed: SampleDives.all)
        #expect(store.startingNumber == 1)
        #expect(try store.numbers()[SampleDives.nightShore.id] == 3)

        try store.setStartingNumber(101)
        #expect(store.startingNumber == 101)
        #expect(try store.numbers()[SampleDives.nightShore.id] == 103)

        try store.delete(id: SampleDives.afternoonReef.id)
        #expect(try store.numbers()[SampleDives.nightShore.id] == 102)
    }

    @Test func clearManualNumbers() throws {
        var dive = SampleDives.morningReef
        dive.manualNumber = 40
        let store = DiveStore.inMemory(seed: [dive, SampleDives.afternoonReef])
        #expect(try store.numbers()[SampleDives.afternoonReef.id] == 41)
        try store.clearManualNumbers()
        #expect(try store.numbers()[SampleDives.afternoonReef.id] == 2)
    }
}
#endif

#if canImport(SwiftData)
@MainActor
struct DiveStoreBatchTests {
    @Test func batchSaveInsertsAll() throws {
        let store = DiveStore.inMemory()
        try store.save(SampleDives.all)
        #expect(try store.allDives().count == 3)
    }
}
#endif
