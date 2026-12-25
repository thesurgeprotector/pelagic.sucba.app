import Foundation

/// Fixes a letter the reader got wrong in a dive site's name: iOS 27 reads a
/// handwritten "Reef" as "Reet" and offers no better guess.
///
/// Rules (the spec other platforms follow):
/// - Only one word may differ, by one letter, and it has at least four letters
///   and no digits: "Wreck 1" and "Wreck 2" are two places.
/// - Every fix is marked `PaperLogDraft.Doubt.corrected`, so the diver compares
///   it with the page.
enum PaperLogNames {
    /// Words common in dive site names. One that looks like another real place
    /// word ("Hole" and the Hawaiian "Hale") is left out on purpose.
    static let siteWords: Set<String> = [
        "reef", "reefs", "wall", "walls", "wreck", "wrecks", "rock", "rocks", "point", "arch", "arches", "cave", "caves", "cavern",
        "cove", "bank", "beach", "island", "islands", "pinnacle", "pinnacles", "garden", "gardens", "lagoon", "channel", "canyon",
        "canyons", "ledge", "ledges", "pier",
    ]

    /// Letters that look alike by hand.
    private static let lookalikes: Set<Set<Character>> = Set(
        ["ft", "lt", "il", "it", "ij", "ao", "ou", "au", "ce", "nu", "nr", "uv", "bh", "hk", "mn", "gq", "gy", "sz", "rv"].map { Set($0) }
    )

    /// The name with misread site words put right ("Sample Reet" is "Sample
    /// Reef"), or nil when there is nothing to fix.
    static func fixingSiteWords(_ name: String) -> String? {
        let words = name.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        let fixed = words.map { fixedSiteWord($0) ?? $0 }
        return fixed == words ? nil : fixed.joined(separator: " ")
    }

    private static func fixedSiteWord(_ word: String) -> String? {
        let lower = Array(word.lowercased())
        guard lower.count >= 4, lower.count == word.count, !siteWords.contains(String(lower)) else { return nil }
        for known in siteWords.sorted() where known.count == lower.count {
            let slips = zip(lower, known).enumerated().filter { $0.element.0 != $0.element.1 }
            guard slips.count == 1, let slip = slips.first, lookalikes.contains([slip.element.0, slip.element.1]) else { continue }
            var letters = Array(word)
            letters[slip.offset] = letters[slip.offset].isUppercase ? Character(slip.element.1.uppercased()) : slip.element.1
            return String(letters)
        }
        return nil
    }

    /// The one site already logged whose name is a single misread letter away,
    /// or nil when there is none or more than one.
    static func misread(_ name: String, among known: [String]) -> String? {
        let close = known.filter { isOneLetterApart(name, $0) }
        return close.count == 1 ? close.first : nil
    }

    static func isOneLetterApart(_ a: String, _ b: String) -> Bool {
        let a = DiveSites.key(a).split(separator: " "), b = DiveSites.key(b).split(separator: " ")
        guard a.count == b.count else { return false }
        let different = zip(a, b).filter { $0 != $1 }
        guard different.count == 1, let (x, y) = different.first,
              min(x.count, y.count) >= 4, !(x + y).contains(where: \.isNumber), abs(x.count - y.count) <= 1 else { return false }
        // What is left after the letters they share at each end is the slip.
        let start = zip(x, y).prefix { $0 == $1 }.count
        let end = min(zip(x.reversed(), y.reversed()).prefix { $0 == $1 }.count, min(x.count, y.count) - start)
        return max(x.count, y.count) - start - end == 1
    }
}
