import Foundation

/// The kinds of gear the log form picks from.
public enum GearKind: String, Codable, Sendable, CaseIterable, Hashable {
    case computer, bcd, regulator, camera, other
}

/// One item in the diver's gear locker (Pro). Usage tracking and service
/// reminders build on this later.
public struct GearLockerItem: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: UUID
    public var kind: GearKind
    public var name: String
    public var addedAt: Date

    public init(id: UUID = UUID(), kind: GearKind, name: String, addedAt: Date = .now) {
        self.id = id
        self.kind = kind
        self.name = name
        self.addedAt = addedAt
    }
}

/// A choice in a gear picker.
public struct GearOption: Sendable, Equatable, Identifiable, Hashable {
    public var name: String
    /// Set when the option is a locker item.
    public var lockerItemID: UUID?
    public var id: String { name.lowercased() }

    public init(name: String, lockerItemID: UUID? = nil) {
        self.name = name
        self.lockerItemID = lockerItemID
    }
}

public enum GearOptions {
    /// Locker items of this kind first (alphabetical), then names typed on
    /// past dives, most used first. No duplicates by name.
    public static func options(for kind: GearKind, locker: [GearLockerItem], dives: [DiveLog]) -> [GearOption] {
        var result = locker
            .filter { $0.kind == kind }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .map { GearOption(name: $0.name, lockerItemID: $0.id) }
        let names = dives.sorted { $0.startTime > $1.startTime }.flatMap { names(of: kind, in: $0.gear) }
        for name in DiveAutofill.ranked(names, limit: 50) where !result.contains(where: { $0.id == name.lowercased() }) {
            result.append(GearOption(name: name))
        }
        return result
    }

    /// The typed names for one kind of gear on a dive.
    public static func names(of kind: GearKind, in gear: DiveGear) -> [String] {
        let raw: [String] = switch kind {
        case .computer: gear.computers
        case .bcd: [gear.bcd]
        case .regulator: [gear.regulator]
        case .camera: gear.cameras
        case .other: gear.other
        }
        return raw.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}
