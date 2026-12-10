import Foundation

/// Gear that dives together (Serge, 2026-12-10). An item follows the dives
/// of what it's kept with:
/// - a second stage or octopus, its first stage or set (`attachedToID`);
/// - a wing its backplate, or a backplate its wing (`attachedToID`);
/// - other gear the BCD it's attached to (`attachedToID`);
/// - a housing, light or camera accessory its camera (`cameraID`);
/// - an AI transmitter the regulator it's on (`transmitterRegulatorID`).
/// Following is the default; the diver can still untick a dive for the
/// item alone (`skippedDiveIDs`) or add it to more dives.
public enum GearKits {
    /// What the item follows, if anything.
    public static func parentID(of item: GearLockerItem) -> UUID? {
        if let id = item.specs.attachedToID { return id }
        if let id = item.specs.cameraID, !(item.specs.cameraType?.takesPictures ?? false) { return id }
        if item.kind == .gauge, let id = item.specs.transmitterRegulatorID { return id }
        return nil
    }

    /// The item's parent, the parent's parent and so on (ids), stopping at
    /// a loop.
    public static func chain(from item: GearLockerItem, in locker: [GearLockerItem]) -> [UUID] {
        let byID = Dictionary(locker.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var ids = [item.id]
        var seen: Set<UUID> = [item.id]
        var current = item
        while let next = parentID(of: current), !seen.contains(next), let parent = byID[next] {
            ids.append(next)
            seen.insert(next)
            current = parent
        }
        return ids
    }

    /// Dives the item was on: dives it's linked to, plus the dives of what
    /// it follows, less the ones the diver unticked.
    public static func diveIDs(of item: GearLockerItem, in dives: [DiveLog], locker: [GearLockerItem]) -> Set<UUID> {
        diveIDs(of: item, linked: linkedDives(dives), locker: locker, visiting: [])
    }

    /// The dives the item follows from its parent alone.
    public static func inheritedDiveIDs(of item: GearLockerItem, in dives: [DiveLog], locker: [GearLockerItem]) -> Set<UUID> {
        guard let parentID = parentID(of: item), let parent = locker.first(where: { $0.id == parentID && $0.id != item.id }) else { return [] }
        return diveIDs(of: parent, linked: linkedDives(dives), locker: locker, visiting: [item.id])
    }

    /// Dive counts for every locker item, by id.
    public static func diveCounts(in dives: [DiveLog], locker: [GearLockerItem]) -> [UUID: Int] {
        let linked = linkedDives(dives)
        var counts: [UUID: Int] = [:]
        for item in locker {
            let count = diveIDs(of: item, linked: linked, locker: locker, visiting: []).count
            if count > 0 { counts[item.id] = count }
        }
        // Ids on dives with no locker item (deleted gear) keep their count.
        for (id, diveSet) in linked where counts[id] == nil && !locker.contains(where: { $0.id == id }) {
            counts[id] = diveSet.count
        }
        return counts
    }

    /// Saving a new dive selection for the item: links dives it isn't on,
    /// unlinks ones it was linked to directly, and for dives it follows
    /// from its parent records an untick (or clears one) instead.
    /// Returns the updated item and the dives that changed.
    public static func applying(selection: Set<UUID>, to item: GearLockerItem, dives: [DiveLog], locker: [GearLockerItem]) -> (item: GearLockerItem, dives: [DiveLog]) {
        let others = locker.filter { $0.id != item.id } + [item]
        let inherited = inheritedDiveIDs(of: item, in: dives, locker: others)
        var updated = item
        var skipped = Set(item.specs.skippedDiveIDs)
        var changed: [DiveLog] = []
        for dive in dives {
            let wanted = selection.contains(dive.id)
            let direct = dive.gear.lockerItemIDs.contains(item.id)
            let follows = inherited.contains(dive.id)
            if wanted {
                skipped.remove(dive.id)
                if !follows, !direct { changed.append(DiveGearLinking.adding(item, to: dive)) }
            } else {
                if direct { changed.append(DiveGearLinking.removing(item, from: dive)) }
                if follows { skipped.insert(dive.id) } else { skipped.remove(dive.id) }
            }
        }
        // Keep only unticks for dives that still exist, in a stable order.
        updated.specs.skippedDiveIDs = dives.map(\.id).filter { skipped.contains($0) }
        return (updated, changed)
    }

    // MARK: Private

    private static func linkedDives(_ dives: [DiveLog]) -> [UUID: Set<UUID>] {
        var result: [UUID: Set<UUID>] = [:]
        for dive in dives {
            for id in Set(dive.gear.lockerItemIDs) { result[id, default: []].insert(dive.id) }
        }
        return result
    }

    private static func diveIDs(of item: GearLockerItem, linked: [UUID: Set<UUID>], locker: [GearLockerItem], visiting: Set<UUID>) -> Set<UUID> {
        var result = linked[item.id] ?? []
        var seen = visiting
        seen.insert(item.id)
        if let parentID = parentID(of: item), !seen.contains(parentID), let parent = locker.first(where: { $0.id == parentID }) {
            result.formUnion(diveIDs(of: parent, linked: linked, locker: locker, visiting: seen))
        }
        result.subtract(item.specs.skippedDiveIDs)
        return result
    }
}
