import Foundation
import Testing
@testable import PelagicKit

struct DiveNumberingTests {
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)
    private func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))! }
    private func entry(_ n: Int, hoursAfterStart h: Double, manual: Int? = nil) -> DiveNumbering.Entry {
        .init(id: id(n), startTime: t0.addingTimeInterval(h * 3600), manualNumber: manual)
    }

    @Test func countsFromOneInDateOrder() {
        // Given out of order on purpose.
        let entries = [entry(3, hoursAfterStart: 10), entry(1, hoursAfterStart: 0), entry(2, hoursAfterStart: 5)]
        let numbers = DiveNumbering.numbers(for: entries)
        #expect(numbers == [id(1): 1, id(2): 2, id(3): 3])
    }

    @Test func startingNumberShiftsEveryAutomaticDive() {
        let entries = [entry(1, hoursAfterStart: 0), entry(2, hoursAfterStart: 5), entry(3, hoursAfterStart: 10)]
        let numbers = DiveNumbering.numbers(for: entries, startingNumber: 120)
        #expect(numbers == [id(1): 120, id(2): 121, id(3): 122])
    }

    @Test func manualNumberIsKeptAndLaterDivesCountOnFromIt() {
        let entries = [
            entry(1, hoursAfterStart: 0),
            entry(2, hoursAfterStart: 5, manual: 50),
            entry(3, hoursAfterStart: 10),
            entry(4, hoursAfterStart: 15),
        ]
        let numbers = DiveNumbering.numbers(for: entries)
        #expect(numbers == [id(1): 1, id(2): 50, id(3): 51, id(4): 52])
    }

    @Test func deletingADiveRenumbersTheAutomaticDivesAfterIt() {
        let all = [entry(1, hoursAfterStart: 0), entry(2, hoursAfterStart: 5), entry(3, hoursAfterStart: 10)]
        let afterDelete = all.filter { $0.id != id(2) }
        #expect(DiveNumbering.numbers(for: afterDelete) == [id(1): 1, id(3): 2])
    }

    @Test func addingAnOlderDiveShiftsLaterAutomaticDives() {
        let all = [entry(1, hoursAfterStart: 10), entry(2, hoursAfterStart: 20), entry(9, hoursAfterStart: 0)]
        #expect(DiveNumbering.numbers(for: all) == [id(9): 1, id(1): 2, id(2): 3])
    }

    @Test func equalStartTimesOrderByID() {
        let all = [entry(2, hoursAfterStart: 0), entry(1, hoursAfterStart: 0)]
        #expect(DiveNumbering.numbers(for: all) == [id(1): 1, id(2): 2])
    }

    @Test func duplicatesAreReportedNotPrevented() {
        let entries = [entry(1, hoursAfterStart: 0, manual: 5), entry(2, hoursAfterStart: 5, manual: 5), entry(3, hoursAfterStart: 10)]
        let numbers = DiveNumbering.numbers(for: entries)
        #expect(numbers[id(3)] == 6)
        #expect(DiveNumbering.duplicates(in: numbers) == [5: [id(1), id(2)]])
    }

    @Test func numberForNewDive() {
        let entries = [entry(1, hoursAfterStart: 0), entry(2, hoursAfterStart: 5, manual: 40)]
        #expect(DiveNumbering.number(forNewDiveAt: t0.addingTimeInterval(-3600), among: entries) == 1)
        #expect(DiveNumbering.number(forNewDiveAt: t0.addingTimeInterval(3 * 3600), among: entries) == 2)
        #expect(DiveNumbering.number(forNewDiveAt: t0.addingTimeInterval(9 * 3600), among: entries) == 41)
        #expect(DiveNumbering.number(forNewDiveAt: t0, among: [], startingNumber: 7) == 7)
    }

    @Test func emptyLogHasNoNumbers() {
        #expect(DiveNumbering.numbers(for: []).isEmpty)
    }
}
