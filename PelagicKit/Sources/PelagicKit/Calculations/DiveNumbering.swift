import Foundation

/// Works out each dive's log number.
///
/// Rules (the spec other platforms follow):
/// 1. Dives are ordered by `startTime`, oldest first. Equal times are
///    ordered by `id` (UUID string) so every device agrees.
/// 2. The first dive gets `startingNumber` (default 1); each next dive
///    gets the previous number + 1.
/// 3. A dive with a `manualNumber` keeps that number, and the dives after it
///    count on from it. So changing the starting number shifts every
///    automatic number, and fixing one dive's number shifts only the
///    automatic dives after it.
/// 4. Deleting or inserting a dive renumbers the automatic dives after it.
/// 5. Duplicate numbers are allowed (the user may want them); the app
///    warns using `duplicates(in:)`.
///
/// Numbers are computed, never stored, except for manual ones.
public enum DiveNumbering {
    public struct Entry: Sendable, Equatable {
        public var id: UUID
        public var startTime: Date
        public var manualNumber: Int?
        public init(id: UUID, startTime: Date, manualNumber: Int?) {
            self.id = id
            self.startTime = startTime
            self.manualNumber = manualNumber
        }
    }

    public static let defaultStartingNumber = 1

    /// Number for every dive, by id. With `automatic` off (Settings >
    /// Automatic Details), only typed numbers are given.
    public static func numbers(for entries: [Entry], startingNumber: Int = defaultStartingNumber, automatic: Bool = true) -> [UUID: Int] {
        guard automatic else {
            return Dictionary(uniqueKeysWithValues: entries.compactMap { e in e.manualNumber.map { (e.id, $0) } })
        }
        var result: [UUID: Int] = [:]
        var next = startingNumber
        for entry in sorted(entries) {
            let number = entry.manualNumber ?? next
            result[entry.id] = number
            next = number + 1
        }
        return result
    }

    /// The number a new dive at `startTime` would get if saved now, so the
    /// form can show it before saving.
    public static func number(forNewDiveAt startTime: Date, among entries: [Entry], startingNumber: Int = defaultStartingNumber) -> Int {
        // A new dive sorts after existing dives at the same time.
        let earlier = entries.filter { $0.startTime <= startTime }
        let numbers = numbers(for: earlier, startingNumber: startingNumber)
        guard let last = sorted(earlier).last, let lastNumber = numbers[last.id] else {
            return startingNumber
        }
        return lastNumber + 1
    }

    /// Numbers used by more than one dive, with the ids that share each.
    public static func duplicates(in numbers: [UUID: Int]) -> [Int: Set<UUID>] {
        var byNumber: [Int: Set<UUID>] = [:]
        for (id, number) in numbers { byNumber[number, default: []].insert(id) }
        return byNumber.filter { $0.value.count > 1 }
    }

    /// The order dives are numbered in.
    public static func sorted(_ entries: [Entry]) -> [Entry] {
        entries.sorted {
            if $0.startTime != $1.startTime { return $0.startTime < $1.startTime }
            return $0.id.uuidString < $1.id.uuidString
        }
    }
}

public extension DiveNumbering.Entry {
    init(_ dive: DiveLog) {
        self.init(id: dive.id, startTime: dive.startTime, manualNumber: dive.manualNumber)
    }
}
