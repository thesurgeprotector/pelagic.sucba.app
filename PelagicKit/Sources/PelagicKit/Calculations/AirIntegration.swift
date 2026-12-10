import Foundation

/// Keeps a computer, a regulator and the AI transmitter between them in
/// step (Serge, 2026-12-09). Turning on air integration on a computer or a
/// regulator adds a transmitter to the Gear Locker under Gauges; picking
/// the other side (the regulator the transmitter is on, or the computer it
/// sends to) turns air integration on there too and links all three.
public enum AirIntegration {
    /// The other locker items to save after `saved` (a computer or a
    /// regulator) is saved: the transmitter (new or updated) and the
    /// partner, plus any item that pointed at `saved` and no longer should.
    /// Empty for other kinds, and when nothing changes.
    public static func updates(for saved: GearLockerItem, in locker: [GearLockerItem], now: Date = .now) -> [GearLockerItem] {
        guard let side = Side(saved.kind) else { return [] }
        var changed: [UUID: GearLockerItem] = [:]
        func current(_ item: GearLockerItem) -> GearLockerItem { changed[item.id] ?? item }
        func record(_ item: GearLockerItem, from original: GearLockerItem?) {
            if item != original { changed[item.id] = item }
        }
        let others = locker.filter { $0.id != saved.id }
        let partner = saved.specs.airIntegration
            ? saved.specs.airIntegrationPartnerID.flatMap { id in others.first { $0.id == id && $0.kind == side.other.kind } }
            : nil

        // Items of the other kind that point at this one but are no longer its partner.
        for item in others where item.kind == side.other.kind && item.specs.airIntegrationPartnerID == saved.id && item.id != partner?.id {
            var unlinked = item
            unlinked.specs.airIntegrationPartnerID = nil
            record(unlinked, from: item)
        }

        let transmitters = others.filter { $0.kind == .gauge && $0.specs.gaugeType == .transmitter }
        guard saved.specs.airIntegration else {
            // Off: the transmitter stays in the locker, no longer linked to this item.
            for t in transmitters where side.link(of: t) == saved.id {
                var unlinked = current(t)
                side.setLink(of: &unlinked, to: nil)
                record(unlinked, from: t)
            }
            return Array(changed.values).sorted { $0.name < $1.name }
        }

        if let partner {
            var linked = current(partner)
            linked.specs.airIntegration = true
            linked.specs.airIntegrationPartnerID = saved.id
            record(linked, from: partner)
        }

        let existing = transmitters.first { side.link(of: $0) == saved.id }
            ?? partner.flatMap { p in transmitters.first { side.other.link(of: $0) == p.id && side.link(of: $0) == nil } }
        var transmitter = existing.map(current) ?? GearLockerItem(
            kind: .gauge,
            name: side == .computer
                ? String(localized: "\(saved.name) transmitter")
                : String(localized: "Transmitter on \(saved.name)"),
            addedAt: now
        )
        transmitter.specs.gaugeType = .transmitter
        side.setLink(of: &transmitter, to: saved.id)
        side.other.setLink(of: &transmitter, to: partner?.id)
        if transmitter.manufacturer.isEmpty {
            let computer = side == .computer ? saved : partner
            transmitter.manufacturer = computer?.manufacturer.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        record(transmitter, from: existing)
        return Array(changed.values).sorted { $0.name < $1.name }
    }

    /// A transmitter's maker when none is typed: the maker of the computer
    /// it sends to, since they usually match (Serge, 2026-12-10). The diver
    /// can change it.
    public static func suggestedManufacturer(for item: GearLockerItem, in locker: [GearLockerItem]) -> String? {
        guard item.kind == .gauge, item.specs.gaugeType == .transmitter,
              let computerID = item.specs.transmitterComputerID,
              let maker = locker.first(where: { $0.id == computerID })?.manufacturer.trimmingCharacters(in: .whitespacesAndNewlines),
              !maker.isEmpty else { return nil }
        return maker
    }

    /// Transmitters with no maker typed, given their computer's maker.
    public static func backfillingTransmitterMakers(in locker: [GearLockerItem]) -> [GearLockerItem] {
        locker.compactMap { item in
            guard item.manufacturer.trimmingCharacters(in: .whitespaces).isEmpty,
                  let maker = suggestedManufacturer(for: item, in: locker) else { return nil }
            var filled = item
            filled.manufacturer = maker
            return filled
        }
    }

    /// The transmitter linked to a computer or regulator, if any.
    public static func transmitter(for item: GearLockerItem, in locker: [GearLockerItem]) -> GearLockerItem? {
        guard let side = Side(item.kind) else { return nil }
        return locker.first { $0.kind == .gauge && $0.specs.gaugeType == .transmitter && side.link(of: $0) == item.id }
    }

    private enum Side {
        case computer, regulator

        init?(_ kind: GearKind) {
            switch kind {
            case .computer: self = .computer
            case .regulator: self = .regulator
            default: return nil
            }
        }

        var kind: GearKind { self == .computer ? .computer : .regulator }
        var other: Side { self == .computer ? .regulator : .computer }

        func link(of transmitter: GearLockerItem) -> UUID? {
            self == .computer ? transmitter.specs.transmitterComputerID : transmitter.specs.transmitterRegulatorID
        }

        func setLink(of transmitter: inout GearLockerItem, to id: UUID?) {
            if self == .computer { transmitter.specs.transmitterComputerID = id } else { transmitter.specs.transmitterRegulatorID = id }
        }
    }
}
