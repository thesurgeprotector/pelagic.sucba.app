import Foundation

/// Country shapes for country stamps, from Natural Earth 1:10m Admin 0
/// Countries (public domain; Serge approved bundling it, 2026-12-15).
/// Built by scripts/stamps/make-country-outlines.py into
/// Resources/CountryOutlines.json.
///
/// Each country is a list of rings in a unit box: x and y from 0 to 1, y
/// pointing down, centred and keeping the country's proportions.
public struct CountryOutlines: Sendable, Equatable {
    public struct Point: Sendable, Equatable, Hashable {
        public var x: Double
        public var y: Double
        public init(x: Double, y: Double) { self.x = x; self.y = y }
    }

    public let countries: [String: [[Point]]]

    public init(countries: [String: [[Point]]]) { self.countries = countries }

    /// Rings for an ISO 3166-1 alpha-2 code, empty when not known.
    public func rings(for code: String) -> [[Point]] { countries[code.uppercased()] ?? [] }

    private struct File: Decodable {
        var countries: [String: [[[Double]]]]
    }

    public static func decode(_ data: Data) throws -> CountryOutlines {
        let file = try JSONDecoder().decode(File.self, from: data)
        var result: [String: [[Point]]] = [:]
        for (code, rings) in file.countries {
            result[code] = rings.map { ring in ring.compactMap { $0.count == 2 ? Point(x: $0[0], y: $0[1]) : nil } }
        }
        return CountryOutlines(countries: result)
    }

    /// The bundled outlines, loaded once. Empty if the file can't be read.
    public static let bundled: CountryOutlines = {
        guard let url = Bundle.module.url(forResource: "CountryOutlines", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let outlines = try? decode(data) else { return CountryOutlines(countries: [:]) }
        return outlines
    }()
}
