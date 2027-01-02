import Foundation

/// The part of a dive site a reviewer may change before publishing it
/// (Serge, 2027-01-01): name, pin and place, kinds of dive and details.
/// JSON as in `DiverSite`, the same in the database (`site_edits`).
public struct SiteFields: Codable, Sendable, Equatable {
    public var name: String
    public var location: DiveLocation
    public var types: [SiteType]
    public var details: SiteDetails

    public init(name: String = "", location: DiveLocation = DiveLocation(), types: [SiteType] = [], details: SiteDetails = SiteDetails()) {
        self.name = name
        self.location = location
        self.types = types
        self.details = details
    }

    private enum CodingKeys: String, CodingKey { case name, location, types, details }

    /// Missing keys and nulls read as empty; unknown types are dropped.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        location = try c.decodeIfPresent(DiveLocation.self, forKey: .location) ?? DiveLocation()
        types = (try c.decodeIfPresent([String].self, forKey: .types) ?? []).compactMap(SiteType.init(rawValue:))
        details = try c.decodeIfPresent(SiteDetails.self, forKey: .details) ?? SiteDetails()
    }
}

public extension DiverSite {
    var fields: SiteFields {
        get { SiteFields(name: name, location: location, types: types, details: details) }
        set {
            name = newValue.name
            location = newValue.location
            types = newValue.types
            details = newValue.details
        }
    }

    init(id: UUID, fields: SiteFields) {
        self.init(id: id, name: fields.name, location: fields.location, types: fields.types, details: fields.details)
    }

    /// Stores the country's code when only its name is known: the server
    /// goes by the code.
    mutating func fillCountryCode() {
        if let country = location.resolvedCountry() { location.countryCode = country.code }
    }
}

/// One thing that differs between two versions of a site, as text to show.
public struct SiteChange: Sendable, Equatable, Identifiable {
    public enum Field: String, Sendable, CaseIterable {
        case name, pin, country, state, city, area, types, summary, access, level
        case shallowest, deepest, current, entryNotes, hazards, parkRules, gettingThere

        public var title: String {
            switch self {
            case .name: String(localized: "Name")
            case .pin: String(localized: "Pin")
            case .country: String(localized: "Country")
            case .state: String(localized: "State / region")
            case .city: String(localized: "Town")
            case .area: String(localized: "Area")
            case .types: String(localized: "Kind of dive")
            case .summary: String(localized: "Description")
            case .access: String(localized: "Access")
            case .level: String(localized: "Level")
            case .shallowest: String(localized: "Shallowest")
            case .deepest: String(localized: "Deepest")
            case .current: String(localized: "Current")
            case .entryNotes: String(localized: "Getting in and out")
            case .hazards: String(localized: "Hazards")
            case .parkRules: String(localized: "Park rules")
            case .gettingThere: String(localized: "Getting there")
            }
        }
    }

    public var field: Field
    /// Nil: it was empty.
    public var before: String?
    /// Nil: it was cleared.
    public var after: String?
    /// How far the pin moved, when there was one before and after.
    public var movedMeters: Double?

    public var id: Field { field }

    /// What changed from one version to another, in the order the form has.
    public static func changes(from old: SiteFields, to new: SiteFields, units: UnitPreferences) -> [SiteChange] {
        Field.allCases.compactMap { field in
            let before = text(field, old, units), after = text(field, new, units)
            guard before != after else { return nil }
            var change = SiteChange(field: field, before: before, after: after)
            if field == .pin, let a = old.location.coordinate, let b = new.location.coordinate {
                change.movedMeters = DiveSites.distanceMeters(a, b)
            }
            return change
        }
    }

    private static func text(_ field: Field, _ site: SiteFields, _ units: UnitPreferences) -> String? {
        let details = site.details
        let value: String? = switch field {
        case .name: site.name
        case .pin: site.location.coordinate.map { pin in
            [pin.latitude, pin.longitude].map { $0.formatted(.number.precision(.fractionLength(5))) }.joined(separator: ", ")
        }
        case .country: country(site.location)
        case .state: site.location.stateOrRegion
        case .city: site.location.city
        case .area: site.location.region
        case .types: list(SiteType.allCases.filter(site.types.contains).map(\.title))
        case .summary: details.summary.map(units.localizingMeasurements)
        case .access: list(SiteAccess.allCases.filter(details.access.contains).map(\.title))
        case .level: details.level?.title
        case .shallowest: length(details.depthMinMeters, units)
        case .deepest: length(details.depthMaxMeters, units)
        case .current: details.current?.title
        case .entryNotes: details.entryNotes.map(units.localizingMeasurements)
        case .hazards: units.localizingMeasurements(in: details.hazards.joined(separator: "\n"))
        case .parkRules: details.parkRules.map(units.localizingMeasurements)
        case .gettingThere: details.gettingThere.map(units.localizingMeasurements)
        }
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// With the flag only when the code is stored, so adding it shows.
    private static func country(_ location: DiveLocation) -> String? {
        let name = location.resolvedCountry()?.name ?? location.country ?? location.countryCode
        guard let code = location.countryCode, let name else { return name }
        return "\(Countries.flag(for: code)) \(name)"
    }

    private static func list(_ titles: [String]) -> String {
        ListFormatter.localizedString(byJoining: titles)
    }

    private static func length(_ meters: Double?, _ units: UnitPreferences) -> String? {
        meters.map { "\(units.displayLength($0).formatted(.number.precision(.fractionLength(0...1)))) \(units.lengthSymbol)" }
    }
}

/// A site the team changed while publishing it. Public at once; the diver
/// who sent it accepts or rejects the changes (Serge, 2027-01-01).
public struct SiteEdit: Sendable, Equatable, Identifiable {
    public enum Status: String, Codable, Sendable {
        /// Waiting for the diver. Counts as accepted after `answerBy`.
        case sent
        case accepted
        /// Back with the team, with the diver's reason.
        case rejected
        /// The team decided about the rejection: see `outcome`.
        case settled
    }

    public enum Outcome: String, Codable, Sendable {
        /// The team's edits stay.
        case kept
        /// Back to the diver's version.
        case restored
        /// The team changed it again; `edited` is the newest version.
        case changed
    }

    public var id: UUID
    public var siteID: UUID
    /// As the diver sent it. Always kept, so any edit can be undone.
    public var original: SiteFields
    public var edited: SiteFields
    public var status: Status
    /// Why the diver rejected it.
    public var note: String?
    public var outcome: Outcome?
    public var createdAt: Date
    /// No answer by then counts as accepted (14 days).
    public var answerBy: Date

    public init(id: UUID = UUID(), siteID: UUID, original: SiteFields, edited: SiteFields, status: Status = .sent, note: String? = nil, outcome: Outcome? = nil, createdAt: Date, answerBy: Date) {
        self.id = id
        self.siteID = siteID
        self.original = original
        self.edited = edited
        self.status = status
        self.note = note
        self.outcome = outcome
        self.createdAt = createdAt
        self.answerBy = answerBy
    }

    /// Whether the diver can still accept or reject it.
    public func needsAnswer(at date: Date = .now) -> Bool { status == .sent && date < answerBy }

    /// Whether the diver's version can be published as it was: the server
    /// needs a name, a pin and a country.
    public var canRestore: Bool { DiverSite(id: siteID, fields: original).canPublishFields }

    /// Reads the rows of `my_site_edits` and `rejected_site_edits`. Rows this
    /// version can't read are left out and counted.
    public static func decode(_ data: Data) throws -> (edits: [SiteEdit], unreadable: Int) {
        let rows = try SyncCoding.decoder.decode([Lossy<Row>].self, from: data)
        let edits = rows.compactMap(\.value).map {
            SiteEdit(id: $0.id, siteID: $0.site_id, original: $0.original, edited: $0.edited, status: $0.status, note: $0.note,
                     outcome: $0.outcome, createdAt: $0.created_at, answerBy: $0.answer_by)
        }
        return (edits, rows.count - edits.count)
    }

    private struct Row: Decodable {
        var id: UUID
        var site_id: UUID
        var original: SiteFields
        var edited: SiteFields
        var status: Status
        var note: String?
        var outcome: Outcome?
        var created_at: Date
        var answer_by: Date
    }
}

extension DiverSite {
    /// `canPublish` with the country's code stored, as the server checks it.
    var canPublishFields: Bool { canPublish && location.countryCode?.count == 2 }
}

public extension SiteEdit {
    /// Placeholder edits for previews: waiting, accepted, rejected. Not real sites.
    static let samples: [SiteEdit] = {
        let site = DiverSite.samples[1]
        var edited = site.fields
        edited.name = "Sample Wall, North End (placeholder)"
        if let pin = edited.location.coordinate { edited.location.coordinate = Coordinate(latitude: pin.latitude + 0.003, longitude: pin.longitude) }
        edited.details.access = [.boat, .shore]
        edited.details.hazards = ["Placeholder hazard."]
        let sent = Date.now.addingTimeInterval(-2 * 86_400)
        func edit(_ number: Int, _ status: Status, note: String? = nil, outcome: Outcome? = nil) -> SiteEdit {
            SiteEdit(id: UUID(uuidString: "5A3E0000-0000-4000-8000-0000000000F\(number)")!, siteID: site.id, original: site.fields, edited: edited,
                     status: status, note: note, outcome: outcome, createdAt: sent.addingTimeInterval(Double(-number) * 86_400),
                     answerBy: sent.addingTimeInterval(Double(14 - number) * 86_400))
        }
        return [edit(1, .sent), edit(2, .accepted), edit(3, .rejected, note: "The pin was right before (placeholder)."),
                edit(4, .settled, note: "The pin was right before (placeholder).", outcome: .restored)]
    }()
}
