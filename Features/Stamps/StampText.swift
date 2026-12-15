import Foundation
import PelagicKit

/// Words for stamps, in the diver's units. Thresholds are stored in metric;
/// feet and °F are rounded so they read naturally (18 m shows as 60 ft).
enum StampText {
    static func title(_ stamp: Stamp) -> String {
        if stamp.category == .countries, let code = stamp.countryCode {
            return Locale.current.localizedString(forRegionCode: code) ?? stamp.title
        }
        return stamp.title
    }

    /// The name with the country's flag beside it, for country stamps.
    static func label(_ stamp: Stamp) -> String {
        if stamp.category == .countries, let code = stamp.countryCode {
            return "\(StampFlag.emoji(code)) \(title(stamp))"
        }
        return title(stamp)
    }

    static func category(_ category: Stamp.Category) -> String {
        switch category {
        case .milestones: String(localized: "Milestones")
        case .certifications: String(localized: "Certifications")
        case .countries: String(localized: "Countries")
        case .sites: String(localized: "Famous Sites")
        case .places: String(localized: "Places")
        case .depth: String(localized: "Depth")
        case .time: String(localized: "Time Underwater")
        case .light: String(localized: "Dawn and Dark")
        case .diveTypes: String(localized: "Kinds of Dive")
        case .water: String(localized: "Water")
        case .gas: String(localized: "Gas")
        case .life: String(localized: "Marine Life")
        case .streaks: String(localized: "Streaks")
        case .people: String(localized: "Buddies")
        case .logbook: String(localized: "Logbook")
        }
    }

    static func depth(_ meters: Double, _ units: UnitPreferences) -> String {
        switch units.depth {
        case .metric: "\(Int(meters.rounded())) m"
        case .imperial: "\(Int((meters / 0.3048 / 5).rounded() * 5)) ft"
        }
    }

    static func temperature(_ celsius: Double, _ units: UnitPreferences) -> String {
        switch units.temperature {
        case .celsius: "\(Int(celsius.rounded())) °C"
        case .fahrenheit: "\(Int((celsius * 9 / 5 + 32).rounded())) °F"
        }
    }

    static func listTitle(_ id: String) -> String {
        DiveSiteRegistry.bundled.lists.first { $0.id == id }?.shortTitle ?? id
    }

    static func requirement(_ requirement: StampRequirement, units: UnitPreferences) -> String {
        switch requirement {
        case .dives(let n): n == 1 ? String(localized: "Log your first dive") : String(localized: "Log \(n) dives")
        case .certification(let course): String(localized: "Certified: \(course)")
        case .specialty(let course): String(localized: "Specialty: \(course)")
        case .country(let code): String(localized: "Dive in \(Locale.current.localizedString(forRegionCode: code) ?? code)")
        case .countries(let n): String(localized: "Dive in \(n) countries")
        case .sites(let n): String(localized: "Dive \(n) different sites")
        case .listSite(let id): String(localized: "A site on the \(listTitle(id)) list")
        case .listSites(_, let title, let count): String(localized: "Dive \(count) sites on the \(title) list")
        case .depth(let meters): String(localized: "Reach \(depth(meters, units))")
        case .diveMinutes(let minutes): String(localized: "A dive of \(minutes) minutes or longer")
        case .hoursUnderwater(let hours): String(localized: "\(Int(hours)) hours underwater in total")
        case .diveType(let type): diveType(type)
        case .cave: String(localized: "Dive a cave or cavern")
        case .freshWater: String(localized: "Dive in fresh water")
        case .waterAtOrBelow(let c): String(localized: "Dive in water of \(temperature(c, units)) or colder")
        case .waterAtOrAbove(let c): String(localized: "Dive in water of \(temperature(c, units)) or warmer")
        case .strongCurrent: String(localized: "Dive in strong current")
        case .gas(let kind): kind == .trimix ? String(localized: "Dive on trimix") : String(localized: "Dive on nitrox")
        case .species(let n): n == 1 ? String(localized: "Log your first species") : String(localized: "\(n) species on your life list")
        case .speciesGroup(_, let name): String(localized: "Log a species from \(name)")
        case .daysInARow(let n): String(localized: "Dive \(n) days in a row")
        case .everyMonthOfAYear: String(localized: "Dive in every month of one year")
        case .firstBuddyDive: String(localized: "Dive with a buddy")
        case .divesWithSameBuddy(let n): String(localized: "\(n) dives with the same buddy")
        case .notes(let n): String(localized: "Write notes on \(n) dives")
        case .photos(let n): String(localized: "Add photos to \(n) dives")
        }
    }

    private static func diveType(_ type: DiveType) -> String {
        switch type {
        case .dawn: String(localized: "Dive at first light")
        case .night: String(localized: "Dive after dark")
        case .wreck: String(localized: "Dive a wreck")
        case .drift: String(localized: "Make a drift dive")
        case .shore: String(localized: "Dive from shore")
        case .boat: String(localized: "Dive from a boat")
        case .altitude: String(localized: "Dive at altitude")
        default: String(localized: "Log a \(type.rawValue) dive")
        }
    }

    /// "9 of 10", in the stamp's own units.
    static func progress(_ stamp: Stamp, units: UnitPreferences) -> String? {
        guard let p = stamp.progress else { return nil }
        switch stamp.requirement {
        case .depth:
            return String(localized: "Deepest so far: \(Formatting.measure(p.current, .length, units))")
        case .hoursUnderwater:
            return String(localized: "\(p.current.formatted(.number.precision(.fractionLength(0...1)))) of \(Int(p.target)) hours")
        default:
            return String(localized: "\(Int(p.current)) of \(Int(p.target))")
        }
    }
}
