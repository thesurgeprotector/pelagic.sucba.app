import Foundation

/// The diver's own profile: name, tagline, photo and certifications. Stored on the
/// device now; syncs with the account later.
public struct DiverProfile: Codable, Sendable, Equatable {
    public var name: String
    /// A short line about the diver, at most `taglineLimit` characters.
    public var tagline: String
    /// True when a profile photo is saved (see `DiverProfileStore.photoURL`).
    public var hasPhoto: Bool
    public var certifications: [Certification]
    /// "My Shops and Dive Centers": where gear came from and who ran dives.
    public var shops: [DiveShop]

    public static let taglineLimit = 50

    public init(name: String = "", tagline: String = "", hasPhoto: Bool = false, certifications: [Certification] = [], shops: [DiveShop] = []) {
        self.name = name
        self.tagline = Self.cleanTagline(tagline)
        self.hasPhoto = hasPhoto
        self.certifications = certifications
        self.shops = shops
    }

    /// The certification to show first: the highest level (see
    /// `Certification.levelRank`), newest first among equals.
    public var highestCertification: Certification? {
        certifications.max { a, b in
            if a.levelRank != b.levelRank { return a.levelRank < b.levelRank }
            return (a.issuedOn ?? .distantPast) < (b.issuedOn ?? .distantPast)
        }
    }

    /// Certifications for the wallet: highest level first, then newest.
    public var sortedCertifications: [Certification] {
        certifications.sorted { a, b in
            if a.levelRank != b.levelRank { return a.levelRank > b.levelRank }
            return (a.issuedOn ?? .distantPast) > (b.issuedOn ?? .distantPast)
        }
    }

    /// One line, no outer spaces, at most `taglineLimit` characters.
    public static func cleanTagline(_ text: String) -> String {
        let oneLine = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        return String(oneLine.trimmingCharacters(in: .whitespaces).prefix(taglineLimit))
            .trimmingCharacters(in: .whitespaces)
    }

    private enum CodingKeys: String, CodingKey { case name, tagline, hasPhoto, certifications, shops }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        tagline = Self.cleanTagline(try c.decodeIfPresent(String.self, forKey: .tagline) ?? "")
        hasPhoto = try c.decodeIfPresent(Bool.self, forKey: .hasPhoto) ?? false
        certifications = try c.decodeIfPresent([Certification].self, forKey: .certifications) ?? []
        shops = (try? c.decodeIfPresent([DiveShop].self, forKey: .shops)) ?? []
    }
}

/// One certification card.
public struct Certification: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: UUID
    public var course: TrainingCourse
    /// The number printed on the card, as the agency writes it.
    public var number: String
    public var issuedOn: Date?
    /// When the card runs out, for the ones that do (first aid, oxygen
    /// provider, instructor and other renewals). Nil: it doesn't expire.
    public var expiresOn: Date?

    public init(id: UUID = UUID(), course: TrainingCourse, number: String = "", issuedOn: Date? = nil, expiresOn: Date? = nil) {
        self.id = id
        self.course = course
        self.number = number
        self.issuedOn = issuedOn
        self.expiresOn = expiresOn
    }

    /// For picking the highest level. Core courses rank by their place in
    /// the agency's progression (`CourseCatalog`, "Core courses" first
    /// group), from 100 up; tech courses rank with recreational courses at
    /// Rescue and above, by their own order; specialties and typed courses
    /// rank 0, below every core course.
    public var levelRank: Double {
        let groups = CourseCatalog.groups(for: course.agency)
        guard let core = groups.first else { return 0 }
        if let index = core.courses.firstIndex(of: course.name) { return 100 + Double(index) * 10 }
        if let tech = groups.first(where: { $0.title == "Tec" }), let index = tech.courses.firstIndex(of: course.name) {
            let rescue = core.courses.firstIndex { $0.localizedCaseInsensitiveContains("Rescue") } ?? 0
            return 100 + Double(rescue) * 10 + 1 + Double(index)
        }
        return 0
    }

    private enum CodingKeys: String, CodingKey { case id, course, number, issuedOn, expiresOn }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        course = try c.decode(TrainingCourse.self, forKey: .course)
        number = try c.decodeIfPresent(String.self, forKey: .number) ?? ""
        issuedOn = try c.decodeIfPresent(Date.self, forKey: .issuedOn)
        expiresOn = try? c.decodeIfPresent(Date.self, forKey: .expiresOn)
    }
}
