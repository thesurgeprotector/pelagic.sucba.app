import Foundation

/// Searching the logbook by any term (Serge, 2026-12-15): title, site,
/// place, country, dive centre, buddies, guide, notes, tags, species, gear,
/// dive types and water. Every word typed must match somewhere; case and
/// accents are ignored.
public enum DiveSearch {
    public static func filter(_ dives: [DiveLog], query: String) -> [DiveLog] {
        let words = terms(query)
        guard !words.isEmpty else { return dives }
        return dives.filter { matches($0, words: words) }
    }

    public static func matches(_ dive: DiveLog, query: String) -> Bool {
        let words = terms(query)
        return words.isEmpty || matches(dive, words: words)
    }

    static func matches(_ dive: DiveLog, words: [String]) -> Bool {
        let haystack = fold(searchableText(dive))
        return words.allSatisfy { haystack.contains($0) }
    }

    static func terms(_ query: String) -> [String] {
        fold(query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// Everything about a dive a diver might type, in one string.
    public static func searchableText(_ dive: DiveLog) -> String {
        var parts: [String] = [dive.title]
        let place = dive.location
        parts += [place.siteName, place.country ?? "", place.stateOrRegion ?? "", place.city ?? "", place.region, place.operatorName]
        if let code = place.countryCode {
            parts.append(code)
            parts.append(Countries.name(for: code, locale: Locale(identifier: "en_US")) ?? "")
            parts.append(Countries.name(for: code) ?? "")
        }
        parts += dive.people.buddies
        parts += [dive.people.guide, dive.people.guideCenter ?? ""]
        parts.append(dive.notes.text)
        parts += dive.notes.tags
        parts += dive.species.map(\.name)
        let gear = dive.gear
        parts += [gear.bcd, gear.regulator] + gear.computers + gear.cameras + gear.other
        if let suit = gear.suit { parts.append(DiveStats.suitName(suit)) }
        parts += dive.details.diveTypes.map(\.rawValue)
        if let water = dive.environment.water { parts.append(water.rawValue) }
        parts += dive.gas.tanks.map { $0.mix.kind.rawValue }
        return parts.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}
