import Foundation

/// A stamp in the diver's logbook passport: our name for an achievement.
/// Never call them "badges" in the app (Serge, 2026-12-15). Stamps are
/// computed from the logbook every time, never stored, so they are awarded
/// retroactively and stay right when a dive is edited or deleted.
///
/// Rules: `StampBook`. Passport page layout: `PassportLayout`. Plan and
/// decisions: docs/feature-plan.md.
public struct Stamp: Sendable, Equatable, Hashable, Identifiable {
    /// How big the stamp is pressed in the passport. On the Stamps screen
    /// every tile is one size; this only changes the passport pages.
    public enum Size: Int, Sendable, Comparable, CaseIterable {
        case small, medium, large
        public static func < (a: Size, b: Size) -> Bool { a.rawValue < b.rawValue }
    }

    /// The stamp's outline, so a page isn't a grid of identical circles.
    public enum Shape: String, Sendable, CaseIterable {
        case circle, oval, rectangle, octagon

        /// Height over width.
        public var aspect: Double {
            switch self {
            case .circle, .octagon: 1
            case .oval: 0.72
            case .rectangle: 0.68
            }
        }
    }

    /// Groups on the Stamps screen, in display order.
    public enum Category: String, Sendable, CaseIterable {
        case milestones, certifications, countries, sites, places, depth, time, light,
             diveTypes, water, gas, life, streaks, people, logbook
    }

    /// Stable id, e.g. "dives.10", "country.MX", "cert.<uuid>". The passport
    /// layout seeds each stamp's tilt from it.
    public var id: String
    /// Name shown on the stamp. Our own names; none taken from other apps.
    public var title: String
    /// What earns it. The app turns this into text in the diver's units.
    public var requirement: StampRequirement
    public var category: Category
    public var size: Size
    public var shape: Shape
    /// The stamp's centre picture: an SF Symbol name, or one of our own
    /// drawings named "pelagic.<name>" (tank, wreck, cave).
    public var symbol: String
    /// Certification stamps: the agency's name, shown as the stamp's big
    /// centre text with the course name above it (Serge, 2026-12-15).
    public var agency: String?
    /// ISO 3166-1 alpha-2, for country stamps (outline and flag).
    public var countryCode: String?
    public var isEarned: Bool
    /// When it was earned: the dive that crossed the line, or the date on
    /// the certification card. Nil when earned without a date.
    public var earnedOn: Date?
    /// The dive that earned it, when one did.
    public var diveID: UUID?
    /// How far along a locked counting stamp is.
    public var progress: StampProgress?

    /// A stable value in -1...1 for this stamp's n-th random choice (tilt,
    /// worn edge...), the same on every device.
    public func seeded(_ n: UInt64) -> Double { PassportLayout.Seed(id).unit(n) }

    public init(id: String, title: String, requirement: StampRequirement, category: Category, size: Size = .small, shape: Shape = .circle, symbol: String, agency: String? = nil, countryCode: String? = nil, isEarned: Bool = false, earnedOn: Date? = nil, diveID: UUID? = nil, progress: StampProgress? = nil) {
        self.id = id
        self.title = title
        self.requirement = requirement
        self.category = category
        self.size = size
        self.shape = shape
        self.symbol = symbol
        self.agency = agency
        self.countryCode = countryCode
        self.isEarned = isEarned
        self.earnedOn = earnedOn
        self.diveID = diveID
        self.progress = progress
    }
}

public struct StampProgress: Sendable, Equatable, Hashable {
    public var current: Double
    public var target: Double

    public init(current: Double, target: Double) {
        self.current = min(current, target)
        self.target = target
    }

    /// 0...1.
    public var fraction: Double { target > 0 ? min(1, max(0, current / target)) : 0 }
}

/// What earns a stamp, in stored (metric) units. Display text lives in the app.
public enum StampRequirement: Sendable, Equatable, Hashable {
    case dives(Int)
    case certification(course: String)
    case specialty(course: String)
    case country(code: String)
    case countries(Int)
    case sites(Int)
    /// A site on a curated registry list, e.g. the Top 100.
    case listSite(listID: String)
    case listSites(listID: String, listTitle: String, count: Int)
    case depth(meters: Double)
    case diveMinutes(Int)
    case hoursUnderwater(Double)
    case diveType(DiveType)
    case cave
    case freshWater
    case waterAtOrBelow(celsius: Double)
    case waterAtOrAbove(celsius: Double)
    case strongCurrent
    case gas(GasMix.Kind)
    case species(Int)
    /// A species from a `SpeciesCategory` (sharks, rays, turtles...).
    case speciesGroup(categoryID: String, name: String)
    case daysInARow(Int)
    case everyMonthOfAYear
    case firstBuddyDive
    case divesWithSameBuddy(Int)
    case notes(Int)
    case photos(Int)
}

/// Totals for the Stamps screen header.
public struct StampSummary: Sendable, Equatable {
    public var earned: Int
    /// Earned plus locked stamps still to get.
    public var total: Int
    /// The most recently earned dated stamp.
    public var latest: Stamp?
    /// The locked stamp closest to being earned.
    public var next: Stamp?

    public init(_ stamps: [Stamp]) {
        let earnedStamps = stamps.filter(\.isEarned)
        earned = earnedStamps.count
        total = stamps.count
        latest = earnedStamps.filter { $0.earnedOn != nil }.max { ($0.earnedOn ?? .distantPast) < ($1.earnedOn ?? .distantPast) }
        next = stamps.filter { !$0.isEarned && $0.progress != nil }
            .max { ($0.progress?.fraction ?? 0) < ($1.progress?.fraction ?? 0) }
    }
}
