import Foundation
import Testing
@testable import PelagicKit

private let english = Locale(identifier: "en_US")

struct CountriesTests {
    @Test func listsCountriesAndTerritories() {
        let all = Countries.all(locale: english)
        let codes = Set(all.map(\.code))
        // Sovereign countries, dependent and autonomous territories.
        for code in ["US", "BS", "KY", "PR", "VI", "GU", "GL", "FO", "AX", "BM", "TC", "CW", "AW", "BQ", "HK", "PF", "NC", "XK"] {
            #expect(codes.contains(code), "missing \(code)")
        }
        // No groupings or placeholders.
        #expect(codes.isDisjoint(with: ["EU", "UN", "ZZ", "001"]))
        #expect(all.count > 240)
        #expect(all.map(\.name) == all.map(\.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending })
    }

    @Test func flags() {
        #expect(Countries.flag(for: "US") == "🇺🇸")
        #expect(Countries.flag(for: "bs") == "🇧🇸")
        #expect(Countries.flag(for: "KY") == "🇰🇾")
        #expect(Countries.flag(for: "USA") == "")
        #expect(Countries.flag(for: "") == "")
        #expect(Country(code: "KY", name: "Cayman Islands").flag == "🇰🇾")
    }

    @Test func matchesCodesNamesAndShortForms() {
        #expect(Countries.match("KY", locale: english)?.name == "Cayman Islands")
        #expect(Countries.match("cayman islands", locale: english)?.code == "KY")
        #expect(Countries.match("The Bahamas", locale: english)?.code == "BS")
        #expect(Countries.match("USA", locale: english)?.code == "US")
        #expect(Countries.match("UK", locale: english)?.code == "GB")
        #expect(Countries.match("Curacao", locale: english)?.code == "CW") // Diacritics ignored.
        #expect(Countries.match("Sampleland (placeholder)", locale: english) == nil)
        #expect(Countries.match("  ", locale: english) == nil)
    }

    @Test func englishNamesMatchInAnyLanguage() {
        #expect(Countries.match("Germany", locale: Locale(identifier: "de_DE"))?.code == "DE")
        #expect(Countries.match("Deutschland", locale: Locale(identifier: "de_DE"))?.code == "DE")
    }
}

struct SubdivisionsTests {
    @Test func listsStatesForACountry() {
        let states = Subdivisions.list(for: "US")
        #expect(states.contains(Subdivision(code: "US-FL", name: "Florida")))
        #expect(states.contains { $0.code == "US-HI" })
        #expect(states.map(\.name) == states.map(\.name).sorted { $0.caseInsensitiveCompare($1) == .orderedAscending })
        #expect(Subdivisions.list(for: "bs").contains { $0.name == "Bimini" })
        #expect(Subdivisions.list(for: "GB").map(\.name) == ["England", "Northern Ireland", "Scotland", "Wales"])
    }

    @Test func placesWithoutStatesHaveAnEmptyList() {
        #expect(Subdivisions.list(for: "KY").isEmpty)
        #expect(Subdivisions.list(for: "ZZ").isEmpty)
    }

    @Test func matchesNameOrCode() {
        #expect(Subdivisions.match("FL", in: "US")?.name == "Florida")
        #expect(Subdivisions.match("florida", in: "US")?.code == "US-FL")
        #expect(Subdivisions.match("US-FL", in: "US")?.shortCode == "FL")
        #expect(Subdivisions.match("Florida", in: "MX") == nil)
        #expect(Subdivisions.match("", in: "US") == nil)
    }
}

struct PlaceAutofillTests {
    @Test func queriesGoFromMostToLeastPrecise() {
        let location = DiveLocation(country: "United States", stateOrRegion: "Florida", city: "Key Largo", region: "John Pennekamp")
        #expect(PlaceAutofill.queries(for: location) == [
            "John Pennekamp, Key Largo, Florida, United States",
            "Key Largo, Florida, United States",
            "Florida, United States",
            "United States",
        ])
        #expect(PlaceAutofill.queries(for: DiveLocation(country: "Cayman Islands", city: "George Town")) == [
            "George Town, Cayman Islands",
            "Cayman Islands",
        ])
        #expect(PlaceAutofill.queries(for: DiveLocation()).isEmpty)
    }

    @Test func pinFillsEmptyCountryAndState() {
        var location = DiveLocation(coordinate: Coordinate(latitude: 25, longitude: -80))
        var autofill = PlaceAutofill()
        autofill.diverPlacedPin(GeocodedPlace(countryCode: "US", country: "United States", stateOrRegion: "FL", city: "Key Largo"), on: &location, locale: english)
        #expect(location.country == "United States")
        #expect(location.countryCode == "US")
        #expect(location.stateOrRegion == "Florida")
        #expect(location.city == nil) // Only country and state are filled.
    }

    @Test func pinNeverOverwritesWhatTheDiverChose() {
        var location = DiveLocation(country: "Bahamas", stateOrRegion: "Bimini", countryCode: "BS")
        var autofill = PlaceAutofill()
        autofill.diverPlacedPin(GeocodedPlace(countryCode: "US", stateOrRegion: "FL"), on: &location, locale: english)
        #expect(location.country == "Bahamas")
        #expect(location.stateOrRegion == "Bimini")
    }

    @Test func movingThePinReplacesWhatAnEarlierPinFilled() {
        var location = DiveLocation()
        var autofill = PlaceAutofill()
        autofill.diverPlacedPin(GeocodedPlace(countryCode: "US", stateOrRegion: "FL"), on: &location, locale: english)
        autofill.diverPlacedPin(GeocodedPlace(countryCode: "BS", stateOrRegion: "Bimini"), on: &location, locale: english)
        #expect(location.countryCode == "BS")
        #expect(location.stateOrRegion == "Bimini")
    }

    @Test func pinDoesNotFillAStateFromAnotherCountry() {
        var location = DiveLocation(country: "Mexico", countryCode: "MX")
        var autofill = PlaceAutofill()
        autofill.diverPlacedPin(GeocodedPlace(countryCode: "US", stateOrRegion: "Texas"), on: &location, locale: english)
        #expect(location.country == "Mexico")
        #expect(location.stateOrRegion == nil)
    }

    // MARK: Choosing a site

    @Test func aChosenSiteFillsOnlyItsBlanks() {
        let place = GeocodedPlace(countryCode: "US", stateOrRegion: "FL", city: "Key Largo", area: "Sample Bay (placeholder)")
        var blank = DiveLocation(siteName: "Sample Reef (placeholder)")
        PlaceAutofill.fillBlanks(of: &blank, from: nil, pin: place, locale: english)
        #expect(blank.country == "United States" && blank.countryCode == "US")
        #expect(blank.stateOrRegion == "Florida" && blank.city == "Key Largo" && blank.region == "Sample Bay (placeholder)")

        var full = DiveLocation(country: "United States", stateOrRegion: "Hawaii", city: "Hilo", region: "Sample Point (placeholder)", countryCode: "US")
        let before = full
        PlaceAutofill.fillBlanks(of: &full, from: nil, pin: place, locale: english)
        #expect(full == before)
    }

    @Test func theRegistryComesBeforeThePin() {
        let registry = DiveLocation(country: "United States", stateOrRegion: "Florida", city: "Islamorada", region: "Sample Reef Tract (placeholder)", countryCode: "US")
        var location = DiveLocation(siteName: "Sample Reef (placeholder)", country: "USA") // typed by hand long ago
        PlaceAutofill.fillBlanks(of: &location, from: registry, pin: nil, locale: english)
        #expect(location.city == "Islamorada" && location.stateOrRegion == "Florida" && location.region == "Sample Reef Tract (placeholder)")
        PlaceAutofill.fillBlanks(of: &location, from: registry, pin: GeocodedPlace(countryCode: "US", city: "Key Largo"), locale: english)
        #expect(location.city == "Islamorada")
    }

    @Test func aPinInAnotherCountryFillsNoStateOrCity() {
        var location = DiveLocation(country: "Mexico", countryCode: "MX")
        PlaceAutofill.fillBlanks(of: &location, from: nil, pin: GeocodedPlace(countryCode: "US", stateOrRegion: "Texas", city: "Brownsville"), locale: english)
        #expect(location.stateOrRegion == nil && location.city == nil && location.country == "Mexico")
    }

    @Test func typedPlaceMovesOnlyAnAutomaticPin() {
        var location = DiveLocation()
        var autofill = PlaceAutofill()
        #expect(autofill.mayPlacePin(on: location))
        autofill.placedPin(Coordinate(latitude: 19.3, longitude: -81.25), from: "Cayman Islands", on: &location)
        #expect(location.coordinate == Coordinate(latitude: 19.3, longitude: -81.25))
        #expect(autofill.pinIsAutomatic)
        #expect(autofill.automaticPinQuery == "Cayman Islands")
        #expect(autofill.mayPlacePin(on: location))

        autofill.diverPlacedPin(nil, on: &location, locale: english)
        #expect(!autofill.mayPlacePin(on: location))
        #expect(autofill.automaticPinQuery == nil)
        // A saved pin on a dive being edited counts as the diver's own.
        #expect(!PlaceAutofill().mayPlacePin(on: location))
    }

    @Test func changingCountryClearsAStateFromElsewhere() {
        var location = DiveLocation(country: "United States", stateOrRegion: "Florida", countryCode: "US")
        location.setCountry(Country(code: "BS", name: "Bahamas"))
        #expect(location.stateOrRegion == nil)
        #expect(location.countryCode == "BS")

        var kept = DiveLocation(country: "USA", stateOrRegion: "Florida")
        kept.setCountry(Country(code: "US", name: "United States"))
        #expect(kept.stateOrRegion == "Florida")

        kept.setCountry(nil)
        #expect(kept.country == nil && kept.countryCode == nil && kept.stateOrRegion == nil)
    }

    @Test func resolvedCountryFromCodeOrName() {
        #expect(DiveLocation(countryCode: "KY").resolvedCountry(locale: english)?.name == "Cayman Islands")
        #expect(DiveLocation(country: "Bahamas").resolvedCountry(locale: english)?.code == "BS")
        #expect(DiveLocation(country: "Sampleland (placeholder)").resolvedCountry(locale: english) == nil)
    }
}

struct AutomaticPinClearingTests {
    @Test func clearingTheTypedPlaceRemovesOnlyAnAutomaticPin() {
        var location = DiveLocation()
        var autofill = PlaceAutofill()
        autofill.placedPin(Coordinate(latitude: 1, longitude: 2), from: "Somewhere", on: &location)
        autofill.clearAutomaticPin(on: &location)
        #expect(location.coordinate == nil)
        #expect(!autofill.pinIsAutomatic)

        var mine = DiveLocation(coordinate: Coordinate(latitude: 1, longitude: 2))
        autofill.clearAutomaticPin(on: &mine)
        #expect(mine.coordinate != nil)
    }
}

struct AutomaticPinReplacedTests {
    @Test func aPinFromAPickedSiteIsNotMoved() {
        var location = DiveLocation()
        var autofill = PlaceAutofill()
        autofill.placedPin(Coordinate(latitude: 1, longitude: 2), from: "Somewhere", on: &location)
        // Picking a past site brings that site's own pin.
        location.coordinate = Coordinate(latitude: 3, longitude: 4)
        #expect(!autofill.mayPlacePin(on: location))
        autofill.clearAutomaticPin(on: &location)
        #expect(location.coordinate == Coordinate(latitude: 3, longitude: 4))
    }
}

struct ListLocationTests {
    @Test func siteIsLeftOutWhenItIsTheTitle() {
        var dive = DiveLog(startTime: .now)
        dive.location = DiveLocation(siteName: "Sample Reef (placeholder)", country: "Cayman Islands", city: "George Town", countryCode: "KY")
        #expect(dive.listLocation == "George Town, Cayman Islands")
        dive.title = "Morning dive"
        #expect(dive.listLocation == "Sample Reef (placeholder) · George Town, Cayman Islands")
    }

    @Test func mostSpecificPlaceWins() {
        var dive = DiveLog(startTime: .now, title: "Dive")
        dive.location = DiveLocation(country: "Sampleland (placeholder)", stateOrRegion: "State", city: "City", region: "Bay")
        #expect(dive.listLocation == "Bay, Sampleland (placeholder)")
        dive.location = DiveLocation(stateOrRegion: "State")
        #expect(dive.listLocation == "State")
        dive.location = DiveLocation()
        #expect(dive.listLocation == nil)
    }
}
