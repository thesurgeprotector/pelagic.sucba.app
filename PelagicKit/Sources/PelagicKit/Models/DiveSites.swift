import Foundation

/// A dive site the log form can offer: from the diver's past dives now,
/// and from the shared dive site database once it exists.
public struct DiveSiteOption: Sendable, Equatable, Identifiable {
    public enum Origin: Sendable, Equatable {
        /// A site the diver has logged before.
        case pastDive(count: Int)
        /// A site from the shared registry.
        case registry
        /// A site the diver added in Profile > My Dive Sites.
        case diverSite
    }

    public var location: DiveLocation
    public var origin: Origin
    public var lastUsed: Date?

    public var id: String { location.siteID?.uuidString ?? DiveSites.key(location.siteName) }
    public var name: String { location.siteName }

    public init(location: DiveLocation, origin: Origin, lastUsed: Date? = nil) {
        self.location = location
        self.origin = origin
        self.lastUsed = lastUsed
    }
}

/// Where site suggestions come from. Past dives today; the shared site
/// registry will add a second source with the same shape.
public protocol DiveSiteSource: Sendable {
    /// Sites whose name or place matches `text` (all sites when empty).
    func search(_ text: String) -> [DiveSiteOption]
    /// Sites closest to a point, nearest first, within `radiusMeters`.
    func nearest(to point: Coordinate, limit: Int, radiusMeters: Double) -> [(site: DiveSiteOption, meters: Double)]
}

public enum DiveSites {
    /// Case- and space-insensitive key for matching site names.
    static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Great-circle distance in meters (haversine, mean Earth radius).
    public static func distanceMeters(_ a: Coordinate, _ b: Coordinate) -> Double {
        let radius = 6_371_008.8
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLat = lat2 - lat1
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * radius * asin(min(1, sqrt(h)))
    }
}

/// Sites from the diver's own past dives, one per site name. Each keeps the
/// most recent dive's details (place, pin) and how often it was dived.
public struct PastDiveSites: DiveSiteSource {
    public let sites: [DiveSiteOption]

    public init(dives: [DiveLog]) {
        var byKey: [String: DiveSiteOption] = [:]
        for dive in dives.sorted(by: { $0.startTime > $1.startTime }) {
            let key = DiveSites.key(dive.location.siteName)
            guard !key.isEmpty else { continue }
            if var existing = byKey[key] {
                if case .pastDive(let count) = existing.origin { existing.origin = .pastDive(count: count + 1) }
                // Fill a missing pin or place from older dives.
                if existing.location.coordinate == nil { existing.location.coordinate = dive.location.coordinate }
                if existing.location.placeDescription.isEmpty {
                    let pin = existing.location.coordinate
                    existing.location = dive.location.site
                    existing.location.coordinate = pin ?? dive.location.coordinate
                }
                byKey[key] = existing
            } else {
                byKey[key] = DiveSiteOption(location: dive.location.site, origin: .pastDive(count: 1), lastUsed: dive.startTime)
            }
        }
        sites = byKey.values.sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }
    }

    public func search(_ text: String) -> [DiveSiteOption] {
        let query = DiveSites.key(text)
        guard !query.isEmpty else { return sites }
        return sites.filter {
            DiveSites.key($0.name).contains(query) || DiveSites.key($0.location.placeDescription).contains(query)
        }
    }

    public func nearest(to point: Coordinate, limit: Int = 5, radiusMeters: Double = 50_000) -> [(site: DiveSiteOption, meters: Double)] {
        sites.compactMap { site -> (site: DiveSiteOption, meters: Double)? in
            guard let coordinate = site.location.coordinate else { return nil }
            let meters = DiveSites.distanceMeters(point, coordinate)
            return meters <= radiusMeters ? (site, meters) : nil
        }
        .sorted { $0.meters < $1.meters }
        .prefix(limit)
        .map { $0 }
    }
}
