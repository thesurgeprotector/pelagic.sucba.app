import Foundation

/// A coarse world land map (for the Stats passport card) and each country's
/// continent (for the continent tiles), from Natural Earth 1:10m Admin 0
/// Countries (public domain). Built by scripts/stats/make-world-map.py into
/// Resources/WorldMap.json.
public struct WorldMap: Sendable, Equatable {
    /// Land rings as (longitude, latitude) pairs, degrees.
    public let land: [[Coordinate]]
    /// ISO 3166-1 alpha-2 code to continent name, e.g. "MX": "North America".
    public let continents: [String: String]

    public init(land: [[Coordinate]], continents: [String: String]) {
        self.land = land
        self.continents = continents
    }

    /// The continent for a country code, nil when unknown.
    public func continent(for code: String?) -> String? {
        guard let code else { return nil }
        return continents[code.uppercased()]
    }

    private struct File: Decodable {
        var land: [[[Double]]]
        var continents: [String: String]
    }

    public static func decode(_ data: Data) throws -> WorldMap {
        let file = try JSONDecoder().decode(File.self, from: data)
        let land = file.land.map { ring in
            ring.compactMap { $0.count == 2 ? Coordinate(latitude: $0[1], longitude: $0[0]) : nil }
        }
        return WorldMap(land: land, continents: file.continents)
    }

    /// The bundled map, loaded once. Empty if the file can't be read.
    public static let bundled: WorldMap = {
        guard let url = Bundle.module.url(forResource: "WorldMap", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let map = try? decode(data) else { return WorldMap(land: [], continents: [:]) }
        return map
    }()
}
