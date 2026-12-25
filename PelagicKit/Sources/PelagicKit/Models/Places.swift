import Foundation

/// A country or territory (ISO 3166-1 alpha-2), including dependent and
/// autonomous territories such as the Cayman Islands, Puerto Rico or Greenland.
public struct Country: Hashable, Sendable, Identifiable {
    /// ISO 3166-1 alpha-2 code, e.g. "BS".
    public let code: String
    /// Name in the user's language, e.g. "Bahamas".
    public let name: String

    public init(code: String, name: String) {
        self.code = code
        self.name = name
    }

    public var id: String { code }
    /// The flag emoji, e.g. 🇰🇾 for "KY".
    public var flag: String { Countries.flag(for: code) }
}

/// A state, province or region (ISO 3166-2), e.g. "US-FL" Florida.
public struct Subdivision: Hashable, Sendable, Identifiable {
    /// ISO 3166-2 code, e.g. "US-FL".
    public let code: String
    /// English name from Unicode CLDR, e.g. "Florida".
    public let name: String

    public init(code: String, name: String) {
        self.code = code
        self.name = name
    }

    public var id: String { code }
    /// The part after the country, e.g. "FL".
    public var shortCode: String { code.split(separator: "-").dropFirst().joined(separator: "-") }
    /// The country part, e.g. "US".
    public var countryCode: String { String(code.prefix(2)) }
}

public enum Countries {
    /// ISO codes that are groupings or placeholders, not places.
    static let notPlaces: Set<String> = ["ZZ", "EU", "EZ", "UN", "QO", "XA", "XB"]

    /// Every country and territory, sorted by name in `locale`.
    public static func all(locale: Locale = .current) -> [Country] {
        var codes = Set(Locale.Region.isoRegions.map(\.identifier).filter(isAlpha2))
        codes.subtract(notPlaces)
        codes.insert("XK") // Kosovo uses a user-assigned code.
        return codes.compactMap { code in
            guard let name = name(for: code, locale: locale) else { return nil }
            return Country(code: code, name: name)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The country's name in `locale`, or nil for an unknown code.
    public static func name(for code: String, locale: Locale = .current) -> String? {
        let upper = code.uppercased()
        guard isAlpha2(upper), let name = locale.localizedString(forRegionCode: upper), name != upper else { return nil }
        return name
    }

    /// The flag emoji for an ISO 3166-1 alpha-2 code ("" when it isn't one).
    public static func flag(for code: String) -> String {
        let upper = code.uppercased()
        guard isAlpha2(upper) else { return "" }
        let base: UInt32 = 0x1F1E6 - 65 // Regional indicator A minus "A".
        var flag = ""
        for scalar in upper.unicodeScalars {
            guard let indicator = Unicode.Scalar(base + scalar.value) else { return "" }
            flag.unicodeScalars.append(indicator)
        }
        return flag
    }

    /// Finds the country for typed or imported text: an ISO code, its name in
    /// `locale` or in English, or a common short form ("USA", "UK").
    public static func match(_ text: String, locale: Locale = .current) -> Country? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let key = fold(trimmed)
        if let code = aliases[key], let name = name(for: code, locale: locale) {
            return Country(code: code, name: name)
        }
        if trimmed.count == 2, let name = name(for: trimmed, locale: locale) {
            return Country(code: trimmed.uppercased(), name: name)
        }
        let english = Locale(identifier: "en")
        return all(locale: locale).first { country in
            fold(country.name) == key || name(for: country.code, locale: english).map(fold) == key
        }
    }

    static let aliases: [String: String] = [
        "usa": "US", "u.s.": "US", "u.s.a.": "US", "united states of america": "US", "america": "US",
        "uk": "GB", "u.k.": "GB", "great britain": "GB", "britain": "GB",
        "uae": "AE", "the bahamas": "BS", "holland": "NL",
    ]

    static func isAlpha2(_ code: String) -> Bool {
        code.count == 2 && code.unicodeScalars.allSatisfy { ("A"..."Z").contains($0) }
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum Subdivisions {
    /// The country's top-level states, provinces or regions, sorted by name.
    /// Empty for places with none (e.g. the Cayman Islands); type it instead.
    public static func list(for countryCode: String) -> [Subdivision] {
        table[countryCode.uppercased()] ?? []
    }

    /// Finds a subdivision by name or short code ("Florida", "FL", "US-FL").
    public static func match(_ text: String, in countryCode: String) -> Subdivision? {
        let key = Countries.fold(text)
        guard !key.isEmpty else { return nil }
        return list(for: countryCode).first { item in
            Countries.fold(item.name) == key
                || Countries.fold(item.shortCode) == key
                || Countries.fold(item.code) == key
        }
    }

    /// Unicode CLDR subdivisions (Unicode License v3), generated by
    /// scripts/make-subdivisions.py.
    private static let table: [String: [Subdivision]] = {
        guard let url = Bundle.module.url(forResource: "Subdivisions", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let raw = try? JSONDecoder().decode([String: [[String]]].self, from: data)
        else { return [:] }
        return raw.mapValues { rows in
            rows.compactMap { row in row.count == 2 ? Subdivision(code: row[0], name: row[1]) : nil }
        }
    }()
}

/// What a reverse geocode says about a map pin.
public struct GeocodedPlace: Sendable, Equatable {
    public var countryCode: String?
    public var country: String?
    public var stateOrRegion: String?
    public var city: String?
    /// An island, bay, park or neighborhood.
    public var area: String?

    public init(countryCode: String? = nil, country: String? = nil, stateOrRegion: String? = nil, city: String? = nil, area: String? = nil) {
        self.countryCode = countryCode
        self.country = country
        self.stateOrRegion = stateOrRegion
        self.city = city
        self.area = area
    }
}

/// Keeps the typed place and the map pin in step while logging a dive:
/// a pin the diver drops fills in the country and state, and a place the
/// diver types drops a pin at the most precise part of it.
public struct PlaceAutofill: Sendable, Equatable {
    /// The pin placed from the typed place, which may move again.
    public private(set) var automaticPin: Coordinate?
    /// True when the pin came from the typed place.
    public var pinIsAutomatic: Bool { automaticPin != nil }
    /// The query that placed the automatic pin, e.g. "Florida, United States".
    public private(set) var automaticPinQuery: String?
    private var filledCountry: String?
    private var filledState: String?

    public init() {}

    /// Geocoding queries from most to least precise:
    /// area + city + state + country, then city + state + country, and so on.
    public static func queries(for location: DiveLocation) -> [String] {
        let parts = [location.region, location.city ?? "", location.stateOrRegion ?? "", location.country ?? ""]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        var result: [String] = []
        for start in parts.indices {
            let query = parts[start...].filter { !$0.isEmpty }.joined(separator: ", ")
            if !query.isEmpty, !result.contains(query) { result.append(query) }
        }
        return result
    }

    /// Whether typing a place may drop or move the pin.
    public func mayPlacePin(on location: DiveLocation) -> Bool {
        location.coordinate == nil || (automaticPin != nil && location.coordinate == automaticPin)
    }

    /// Records a pin placed from the typed place.
    public mutating func placedPin(_ coordinate: Coordinate, from query: String, on location: inout DiveLocation) {
        location.coordinate = coordinate
        automaticPin = coordinate
        automaticPinQuery = query
    }

    /// Removes a pin that came from the typed place once the place is cleared.
    public mutating func clearAutomaticPin(on location: inout DiveLocation) {
        if automaticPin != nil, location.coordinate == automaticPin { location.coordinate = nil }
        automaticPin = nil
        automaticPinQuery = nil
    }

    /// Records a pin the diver placed by hand, and fills the country and state
    /// from it unless the diver already chose them. Values this filled earlier
    /// from another pin are replaced.
    public mutating func diverPlacedPin(_ place: GeocodedPlace?, on location: inout DiveLocation, locale: Locale = .current) {
        automaticPin = nil
        automaticPinQuery = nil
        guard let place else { return }

        let country = place.countryCode.flatMap { code in Countries.name(for: code, locale: locale).map { Country(code: code.uppercased(), name: $0) } }
            ?? place.country.flatMap { Countries.match($0, locale: locale) }
        let countryWasOurs = isBlank(location.country) || location.country == filledCountry
        let stateWasOurs = isBlank(location.stateOrRegion) || location.stateOrRegion == filledState

        if countryWasOurs, let country {
            location.country = country.name
            location.countryCode = country.code
            filledCountry = country.name
        }
        let code = location.resolvedCountry(locale: locale)?.code
        if stateWasOurs, let state = place.stateOrRegion, !state.isEmpty, code == country?.code {
            let name = code.flatMap { Subdivisions.match(state, in: $0)?.name } ?? state
            location.stateOrRegion = name
            filledState = name
        }
    }

    /// After choosing a dive site: fills the country, state, city and area the
    /// site leaves blank, first from the registry's own entry (a site logged
    /// before may lack them), then from what is at its pin. Never changes
    /// what is there, and leaves state and city alone in another country.
    public static func fillBlanks(of location: inout DiveLocation, from registry: DiveLocation?, pin place: GeocodedPlace?, locale: Locale = .current) {
        func text(_ value: String?) -> String? {
            let trimmed = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        let country = place.flatMap { place in
            place.countryCode.flatMap { code in Countries.name(for: code, locale: locale).map { Country(code: code.uppercased(), name: $0) } }
                ?? place.country.flatMap { Countries.match($0, locale: locale) }
        }
        let known = registry?.resolvedCountry(locale: locale) ?? country
        if text(location.country) == nil, let known {
            location.country = known.name
            location.countryCode = known.code
        }
        let code = location.resolvedCountry(locale: locale)?.code
        if let registry, registry.resolvedCountry(locale: locale)?.code == code {
            if text(location.stateOrRegion) == nil { location.stateOrRegion = text(registry.stateOrRegion) }
            if text(location.city) == nil { location.city = text(registry.city) }
            if text(location.region) == nil { location.region = registry.region }
        }
        if let place, let country, country.code == code {
            if text(location.stateOrRegion) == nil, let state = text(place.stateOrRegion) {
                location.stateOrRegion = Subdivisions.match(state, in: country.code)?.name ?? state
            }
            if text(location.city) == nil { location.city = text(place.city) }
        }
        if text(location.region) == nil, let area = text(place?.area), area != text(location.siteName) { location.region = area }
    }

    private func isBlank(_ text: String?) -> Bool {
        (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public extension DiveLocation {
    /// Sets the country from the dropdown and clears a state that belongs elsewhere.
    mutating func setCountry(_ country: Country?) {
        let previous = countryCode
        self.country = country?.name
        countryCode = country?.code
        if previous != country?.code, let state = stateOrRegion {
            let belongs = country.map { Subdivisions.match(state, in: $0.code) != nil } ?? false
            if !belongs { stateOrRegion = nil }
        }
    }

    /// The country as a dropdown value, from the stored code or the typed name.
    func resolvedCountry(locale: Locale = .current) -> Country? {
        if let countryCode, let name = Countries.name(for: countryCode, locale: locale) {
            return Country(code: countryCode.uppercased(), name: name)
        }
        return country.flatMap { Countries.match($0, locale: locale) }
    }
}
