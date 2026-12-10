import Foundation

/// "Add Gear to Dives" (Serge, 2026-12-10): puts a locker item on dives
/// already logged, several at a time.
public enum DiveGearLinking {
    /// The dive with the item linked (for usage and service counts) and its
    /// name filled into the dive's gear where the dive has a field for that
    /// kind: added to computers, cameras and other gear; BCD and regulator
    /// only when empty, so a dive's own entry is never replaced. Tanks,
    /// suits, masks, fins, gauges and tech gear are linked by id only.
    public static func adding(_ item: GearLockerItem, to dive: DiveLog) -> DiveLog {
        var result = dive
        var gear = result.gear
        if !gear.lockerItemIDs.contains(item.id) { gear.lockerItemIDs.append(item.id) }
        let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        func has(_ list: [String]) -> Bool { list.contains { $0.caseInsensitiveCompare(name) == .orderedSame } }
        if !name.isEmpty {
            switch item.kind {
            case .computer: if !has(gear.computers) { gear.computers.append(name) }
            case .camera: if !has(gear.cameras) { gear.cameras.append(name) }
            case .other: if !has(gear.other) { gear.other.append(name) }
            case .bcd: if gear.bcd.trimmingCharacters(in: .whitespaces).isEmpty { gear.bcd = name }
            case .regulator:
                // Attached seconds and octopuses ride with their first stage.
                if item.specs.attachedToID == nil, gear.regulator.trimmingCharacters(in: .whitespaces).isEmpty { gear.regulator = name }
            case .tank, .suit, .mask, .fins, .gauge, .tech: break
            }
        }
        result.gear = gear
        return result
    }

    /// The dive with the item unlinked. Names typed on the dive stay, as
    /// when an item is deleted from the locker.
    public static func removing(_ item: GearLockerItem, from dive: DiveLog) -> DiveLog {
        var result = dive
        result.gear.lockerItemIDs.removeAll { $0 == item.id }
        return result
    }

    /// The dives that change when the item's dive selection goes from
    /// `before` to `after`: newly chosen ones linked, unchosen ones unlinked.
    public static func changes(for item: GearLockerItem, from before: Set<UUID>, to after: Set<UUID>, in dives: [DiveLog]) -> [DiveLog] {
        dives.compactMap { dive in
            switch (before.contains(dive.id), after.contains(dive.id)) {
            case (false, true): adding(item, to: dive)
            case (true, false): removing(item, from: dive)
            default: nil
            }
        }
    }

    /// Dives that already have the item linked.
    public static func dives(with item: GearLockerItem, in dives: [DiveLog]) -> Set<UUID> {
        Set(dives.filter { $0.gear.lockerItemIDs.contains(item.id) }.map(\.id))
    }
}
