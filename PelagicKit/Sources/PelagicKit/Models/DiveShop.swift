import Foundation

/// A dive shop, dive center or operator the diver has used: where gear was
/// bought, or who ran a dive. Kept in the profile as "My Shops and Dive
/// Centers" (Serge, 2026-12-10). Never shown on the main map.
public struct DiveShop: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    /// One line, as the map search gave it. Empty when typed by hand.
    public var address: String
    public var coordinate: Coordinate?
    public var phone: String
    public var website: URL?

    public init(id: UUID = UUID(), name: String, address: String = "", coordinate: Coordinate? = nil, phone: String = "", website: URL? = nil) {
        self.id = id
        self.name = name
        self.address = address
        self.coordinate = coordinate
        self.phone = phone
        self.website = website
    }

    private enum CodingKeys: String, CodingKey { case id, name, address, coordinate, phone, website }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        address = (try? c.decodeIfPresent(String.self, forKey: .address)) ?? ""
        coordinate = try? c.decodeIfPresent(Coordinate.self, forKey: .coordinate)
        phone = (try? c.decodeIfPresent(String.self, forKey: .phone)) ?? ""
        website = try? c.decodeIfPresent(URL.self, forKey: .website)
    }

    /// Same place: the same id, or the same name (ignoring case and outer
    /// spaces) where neither has a pin or the pins are within 200 m.
    public func isSamePlace(as other: DiveShop) -> Bool {
        if id == other.id { return true }
        guard Self.key(name) == Self.key(other.name), !Self.key(name).isEmpty else { return false }
        guard let a = coordinate, let b = other.coordinate else { return true }
        return Self.meters(a, b) < 200
    }

    static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Distance along the surface, meters (haversine).
    static func meters(_ a: Coordinate, _ b: Coordinate) -> Double {
        let r = 6_371_000.0
        let dLat = (b.latitude - a.latitude) * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(a.latitude * .pi / 180) * cos(b.latitude * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }
}

public enum DiveShops {
    /// `shops` with `shop` added, or the matching one updated with any
    /// details it was missing (a pin, an address). Order kept; new ones last.
    public static func adding(_ shop: DiveShop, to shops: [DiveShop]) -> [DiveShop] {
        let trimmed = shop.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return shops }
        var result = shops
        if let index = result.firstIndex(where: { $0.isSamePlace(as: shop) }) {
            var known = result[index]
            if known.coordinate == nil { known.coordinate = shop.coordinate }
            if known.address.isEmpty { known.address = shop.address }
            if known.phone.isEmpty { known.phone = shop.phone }
            if known.website == nil { known.website = shop.website }
            result[index] = known
        } else {
            var new = shop
            new.name = trimmed
            result.append(new)
        }
        return result
    }

    /// Adds every operator named on these dives and every shop gear was
    /// bought from, by name, skipping ones already listed.
    public static func collecting(from dives: [DiveLog], locker: [GearLockerItem], into shops: [DiveShop]) -> [DiveShop] {
        var result = shops
        for shop in locker.compactMap(\.specs.purchasedFrom) { result = adding(shop, to: result) }
        for dive in dives.sorted(by: { $0.startTime < $1.startTime }) {
            let name = dive.location.operatorName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !result.contains(where: { DiveShop.key($0.name) == DiveShop.key(name) }) else { continue }
            result.append(DiveShop(name: name))
        }
        return result
    }

    /// Dives that name a shop under its old name, with the new name, after
    /// the diver edits the shop (Serge, 2026-12-23). Only changed dives are
    /// returned; matching ignores case and spaces, like the shop list.
    public static func renaming(_ oldName: String, to newName: String, in dives: [DiveLog]) -> [DiveLog] {
        let new = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !new.isEmpty else { return [] }
        return dives.compactMap { dive in
            guard DiveShop.key(dive.location.operatorName) == DiveShop.key(oldName), dive.location.operatorName != new else { return nil }
            var copy = dive
            copy.location.operatorName = new
            return copy
        }
    }

    /// Saved shops matching typed text (name or address, any word order),
    /// alphabetical. Empty text lists them all.
    public static func matching(_ text: String, in shops: [DiveShop]) -> [DiveShop] {
        let words = text.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        return shops
            .filter { shop in
                let hay = "\(shop.name) \(shop.address)".lowercased()
                return words.allSatisfy { hay.contains($0) }
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
