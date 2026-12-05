import Foundation

/// A training agency. "Other" carries a typed name on the course.
public enum TrainingAgency: String, Codable, Sendable, CaseIterable, Hashable {
    case padi, ssi, gue, other

    /// Unknown values from newer versions read as "other".
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = TrainingAgency(rawValue: raw) ?? .other
    }

    /// Short name as the agency writes it. Brand names, so not localized.
    public var shortName: String {
        switch self {
        case .padi: "PADI"
        case .ssi: "SSI"
        case .gue: "GUE"
        case .other: ""
        }
    }
}

/// The course a training dive counts toward, e.g. PADI Advanced Open Water Diver.
public struct TrainingCourse: Codable, Sendable, Equatable, Hashable {
    public var agency: TrainingAgency
    /// The agency's name when `agency` is `.other`, e.g. "NAUI".
    public var agencyName: String?
    public var name: String

    public init(agency: TrainingAgency, agencyName: String? = nil, name: String) {
        self.agency = agency
        self.agencyName = agencyName
        self.name = name
    }

    /// "PADI Deep Diver", or the typed agency and course.
    public var displayName: String {
        let agencyLabel = agency == .other ? (agencyName ?? "") : agency.shortName
        return [agencyLabel, name].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// Course names offered per agency: the main progression first, then
/// specialties and other courses. Names follow each agency's own course
/// lists (padi.com, divessi.com, gue.com, checked December 2026); any
/// course not listed can be typed with "Other…".
public enum CourseCatalog {
    public struct Group: Sendable, Equatable {
        public let title: String
        public let courses: [String]
    }

    public static func groups(for agency: TrainingAgency) -> [Group] {
        switch agency {
        case .padi:
            [
                Group(title: "Core courses", courses: [
                    "Discover Scuba Diving", "Scuba Diver", "Open Water Diver", "Advanced Open Water Diver",
                    "Rescue Diver", "Master Scuba Diver", "Divemaster", "Assistant Instructor",
                    "Open Water Scuba Instructor",
                ]),
                Group(title: "Specialties", courses: [
                    "Altitude Diver", "Boat Diver", "Cavern Diver", "Deep Diver", "Digital Underwater Photographer",
                    "Drift Diver", "Dry Suit Diver", "Enriched Air Diver", "Equipment Specialist",
                    "Full Face Mask Diver", "Ice Diver", "Night Diver", "Peak Performance Buoyancy",
                    "Search and Recovery Diver", "Self-Reliant Diver", "Sidemount Diver",
                    "Underwater Naturalist", "Underwater Navigator", "Wreck Diver",
                ]),
                Group(title: "Tec", courses: ["Tec 40", "Tec 45", "Tec 50", "Tec Trimix 65"]),
            ]
        case .ssi:
            [
                Group(title: "Core courses", courses: [
                    "Try Scuba", "Scuba Diver", "Open Water Diver", "Advanced Adventurer",
                    "Stress & Rescue", "Dive Guide", "Divemaster", "Instructor Training Course",
                ]),
                Group(title: "Specialties", courses: [
                    "Boat Diving", "Computer Diving", "Decompression Diving", "Deep Diving", "DPV Diving",
                    "Dry Suit Diving", "Enriched Air Nitrox", "Equipment Techniques", "Full Face Mask Diving",
                    "Navigation", "Night Diving & Limited Visibility", "Perfect Buoyancy", "Photo & Video",
                    "Recreational Sidemount Diving", "Science of Diving", "Search & Recovery",
                    "Waves, Tides & Currents", "Wreck Diving",
                ]),
            ]
        case .gue:
            [
                Group(title: "Core courses", courses: [
                    "Discover Diving", "Supervised Diver", "Recreational Diver 1", "GUE Fundamentals",
                    "Recreational Diver 2", "Recreational Diver 3", "Technical Diver 1", "Technical Diver 2",
                    "Cave Diver 1", "Cave Diver 2",
                ]),
                Group(title: "Other courses", courses: [
                    "Doubles Primer", "Drysuit Primer", "Rescue Primer", "Triox Primer", "DPV 1",
                    "Navigation Diver", "Documentation Diver", "Photogrammetry Diver", "Scientific Diver",
                    "Gas Blender", "GUE Technical Fundamentals", "Tech 60", "CCR 1", "CCR 2",
                    "DPV Cave", "Cave Survey", "Cave Sidemount",
                ]),
            ]
        case .other:
            []
        }
    }

    /// Every listed course for the agency, in order.
    public static func courses(for agency: TrainingAgency) -> [String] {
        groups(for: agency).flatMap(\.courses)
    }
}
