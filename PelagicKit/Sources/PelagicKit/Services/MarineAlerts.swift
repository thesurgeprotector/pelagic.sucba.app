import Foundation

/// Finds official warnings in force at a place.
public protocol MarineAlertsProvider: Sendable {
    /// Whether this source covers a country (ISO code). Elsewhere the app
    /// says it has no warnings to check, rather than "no warnings".
    func covers(countryCode: String?) -> Bool
    func alerts(at coordinate: Coordinate) async throws -> [MarineAlert]
}

/// US National Weather Service alerts (https://api.weather.gov): open data,
/// free for any use, no key. Reads the ones that matter on the water.
public enum NationalWeatherService {
    public static let attribution = "Warnings from the US National Weather Service"
    public static let homepage = URL(string: "https://www.weather.gov/")!

    /// The states and the territories it serves.
    public static let countries: Set<String> = ["US", "PR", "VI", "GU", "AS", "MP"]

    public static func request(at c: Coordinate) -> URL {
        var components = URLComponents(string: "https://api.weather.gov/alerts/active")!
        // At most four decimals, or the service redirects.
        components.queryItems = [.init(name: "point", value: String(format: "%.4f,%.4f", c.latitude, c.longitude))]
        return components.url!
    }

    private struct Answer: Decodable {
        struct Feature: Decodable { var properties: Properties }
        struct Properties: Decodable {
            var id: String
            var event: String
            var headline: String?
            var status: String?
            var messageType: String?
            var onset: String?
            var effective: String?
            var ends: String?
            var expires: String?
        }
        var features: [Feature]
    }

    /// Real, uncancelled alerts that concern divers, worst first.
    public static func alerts(in data: Data) throws -> [MarineAlert] {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw ConditionsError.badResponse }
        return answer.features.map(\.properties)
            .filter { ($0.status ?? "Actual") == "Actual" && $0.messageType != "Cancel" && isRelevant($0.event) }
            .map { p in
                MarineAlert(id: p.id, event: p.event, headline: p.headline, level: level(of: p.event),
                            starts: (p.onset ?? p.effective).flatMap(SyncCoding.parse), ends: (p.ends ?? p.expires).flatMap(SyncCoding.parse))
            }
            .sorted { rank($0.level) < rank($1.level) }
    }

    /// Wind, sea, surf, storm, coastal flood and fog alerts. Heat, river floods, fire weather and
    /// the like are left out.
    static func isRelevant(_ event: String) -> Bool {
        let words = ["marine", "small craft", "gale", "storm", "hurricane", "tropical", "typhoon", "tsunami", "surf", "rip current",
                     "beach hazard", "hazardous seas", "wind", "fog", "tornado", "freezing spray",
                     "coastal flood", "surge"]
        let name = event.lowercased()
        // Wind chill and winter storms are about land.
        let landOnly = ["wind chill", "winter", "ice storm", "snow", "dust"]
        return words.contains { name.contains($0) } && !landOnly.contains { name.contains($0) }
    }

    static func level(of event: String) -> MarineAlert.Level {
        let name = event.lowercased()
        if name.hasSuffix("warning") || name.hasSuffix("emergency") { return .warning }
        // Often only a very high tide with a calm sea: shown, but no cap.
        if name.contains("coastal flood") { return .watch }
        if name.hasSuffix("advisory") { return .advisory }
        return .watch
    }

    private static func rank(_ level: MarineAlert.Level) -> Int {
        switch level {
        case .warning: 0
        case .advisory: 1
        case .watch: 2
        }
    }
}

/// The live lookup. `fetch` is injectable so tests run offline.
public struct NationalWeatherServiceProvider: MarineAlertsProvider {
    let fetch: OpenMeteoProvider.Fetch

    public init(fetch: OpenMeteoProvider.Fetch? = nil) {
        self.fetch = fetch ?? { url in
            let (data, _) = try await URLSession.shared.data(from: url)
            return data
        }
    }

    public func covers(countryCode: String?) -> Bool {
        countryCode.map { NationalWeatherService.countries.contains($0.uppercased()) } ?? false
    }

    public func alerts(at coordinate: Coordinate) async throws -> [MarineAlert] {
        try NationalWeatherService.alerts(in: try await fetch(NationalWeatherService.request(at: coordinate)))
    }
}
