import Foundation

/// A guide or instructor from past dives, with the details last logged
/// for them.
public struct PastGuide: Sendable, Equatable, Identifiable {
    public let name: String
    public let center: String?
    public let agency: TrainingAgency?
    public let number: String?
    /// Guide or instructor, as last logged.
    public var role: DivePeople.GuideRole? = nil
    public var id: String { name.lowercased() }
}

/// Buddies and guides from past dives, most used first. The friends list
/// joins these once social arrives.
public struct PastPeople: Sendable, Equatable {
    public let buddies: [String]
    public let guides: [PastGuide]

    public init(dives: [DiveLog]) {
        let newest = dives.sorted { $0.startTime > $1.startTime }
        buddies = Self.uniqueRanked(newest.flatMap(\.people.buddies))
        let names = Self.uniqueRanked(newest.map(\.people.guide))
        guides = names.map { name in
            let theirs = newest.map(\.people).filter { $0.guide.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(name) == .orderedSame }
            return PastGuide(
                name: name,
                center: theirs.lazy.compactMap { Self.nonEmpty($0.guideCenter) }.first,
                agency: theirs.lazy.compactMap(\.guideAgency).first,
                number: theirs.lazy.compactMap { Self.nonEmpty($0.guideNumber) }.first,
                role: theirs.lazy.compactMap(\.guideRole).first
            )
        }
    }

    /// Most used first (ties to the most recent), one entry per name
    /// ignoring case, spelled as most recently typed.
    static func uniqueRanked(_ names: [String]) -> [String] {
        let trimmed = names.compactMap { nonEmpty($0) }
        var spelling: [String: String] = [:]
        for name in trimmed where spelling[name.lowercased()] == nil { spelling[name.lowercased()] = name }
        return DiveAutofill.ranked(trimmed.map { $0.lowercased() }, limit: .max).compactMap { spelling[$0] }
    }

    static func nonEmpty(_ text: String?) -> String? {
        let trimmed = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

public extension DivePeople {
    /// Sets the guide and fills their center, agency and number from past
    /// dives where those are still blank.
    mutating func setGuide(_ name: String, from past: PastPeople) {
        let changed = guide.caseInsensitiveCompare(name) != .orderedSame
        guide = name
        if changed {
            guideCenter = nil
            guideAgency = nil
            guideNumber = nil
            guideRole = nil
            certificationID = nil
        }
        guard let record = past.guides.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else { return }
        if (guideCenter ?? "").isEmpty { guideCenter = record.center }
        if guideAgency == nil { guideAgency = record.agency }
        if (guideNumber ?? "").isEmpty { guideNumber = record.number }
        if guideRole == nil { guideRole = record.role }
    }
}
