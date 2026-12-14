import Foundation
import Testing
@testable import PelagicKit

/// The rules for filling a dive's conditions from a weather lookup. Other
/// platforms must fill dives the same way.
struct ConditionsAutofillTests {
    static let pin = Coordinate(latitude: 7.137, longitude: 134.221)

    static func dive(start: String = "2023-03-10T01:10:00Z", minutes: Double? = 50, pin: Coordinate? = pin) -> DiveLog {
        var dive = DiveLog(startTime: ISO8601DateFormatter().date(from: start)!)
        dive.details.durationSeconds = minutes.map { $0 * 60 }
        dive.location.coordinate = pin
        return dive
    }

    static func readings(hour: Date = ISO8601DateFormatter().date(from: "2023-03-10T02:00:00Z")!) -> MeasuredConditions {
        MeasuredConditions(
            time: hour, coordinate: pin, source: "test", fetchedAt: hour,
            airTemperatureCelsius: 28.04, weatherCode: 2, windSpeedMetersPerSecond: 5,
            seaSurfaceTemperatureCelsius: 29.0, waveHeightMeters: 0.8, currentSpeedMetersPerSecond: 1.7 / 3.6
        )
    }

    // MARK: Where and when

    @Test func looksUpTheHourAtTheMiddleOfTheDive() {
        // 01:10 + 25 min = 01:35, nearest hour 02:00.
        #expect(ConditionsAutofill.targetHour(for: Self.dive()) == ISO8601DateFormatter().date(from: "2023-03-10T02:00:00Z"))
        // Unknown duration: the entry hour. 01:10 rounds to 01:00.
        #expect(ConditionsAutofill.targetHour(for: Self.dive(minutes: nil)) == ISO8601DateFormatter().date(from: "2023-03-10T01:00:00Z"))
    }

    @Test func usesTheDivePinThenTheSitePin() {
        let site = RegistrySite(id: UUID(), name: "Test Wall (placeholder)", countryCode: "PW", latitude: 7.2, longitude: 134.3)
        let registry = DiveSiteRegistry(sites: [site])
        #expect(ConditionsAutofill.coordinate(for: Self.dive(), registry: registry) == Self.pin)

        var linked = Self.dive(pin: nil)
        linked.location.siteID = site.id
        #expect(ConditionsAutofill.coordinate(for: linked, registry: registry) == site.coordinate)

        #expect(ConditionsAutofill.coordinate(for: Self.dive(pin: nil), registry: registry) == nil)
        // 0,0 is an unset pin, not a dive in the Gulf of Guinea.
        #expect(ConditionsAutofill.coordinate(for: Self.dive(pin: Coordinate(latitude: 0, longitude: 0)), registry: registry) == nil)
    }

    @Test func skipsDivesItCannotOrNeedNotLookUp() {
        let now = ISO8601DateFormatter().date(from: "2026-12-14T00:00:00Z")!
        #expect(ConditionsAutofill.skip(Self.dive(), coordinate: nil, now: now) == .noLocation)
        #expect(ConditionsAutofill.skip(Self.dive(start: "2027-01-01T00:00:00Z"), coordinate: Self.pin, now: now) == .inFuture)
        #expect(ConditionsAutofill.skip(Self.dive(start: "1939-06-01T00:00:00Z"), coordinate: Self.pin, now: now) == .tooOld)
        #expect(ConditionsAutofill.skip(Self.dive(), coordinate: Self.pin, now: now) == nil)

        var done = Self.dive()
        done.environment.measured = Self.readings()
        #expect(ConditionsAutofill.skip(done, coordinate: Self.pin, now: now) == .upToDate)
        // Moved the start time an hour: look up again.
        done.startTime.addTimeInterval(3600)
        #expect(ConditionsAutofill.skip(done, coordinate: Self.pin, now: now) == nil)
        // Moved the pin more than 1 km: look up again.
        done.startTime.addTimeInterval(-3600)
        #expect(ConditionsAutofill.skip(done, coordinate: Coordinate(latitude: 7.2, longitude: 134.221), now: now) == nil)
    }

    @Test func freshwaterDivesSkipTheSeaLookup() {
        var lake = Self.dive()
        lake.environment.water = .fresh
        #expect(!ConditionsAutofill.wantsSea(lake))
        #expect(ConditionsAutofill.wantsSea(Self.dive()))
    }

    // MARK: Filling

    @Test func fillsEmptyFieldsAndMarksThemAuto() {
        let env = ConditionsAutofill.apply(Self.readings(), to: DiveEnvironment())
        #expect(env.surfaceTemperatureCelsius == 29.0)
        #expect(env.airTemperatureCelsius == 28.0) // to one decimal
        #expect(env.waves == .light)
        #expect(env.current == .moderate) // 1.7 km/h = 0.47 m/s
        #expect(env.weather == .partlyCloudy)
        #expect(env.autoFilled == Set(ConditionsField.allCases))
        #expect(env.measured == Self.readings())
    }

    @Test func neverOverwritesWhatTheDiverTyped() {
        var typed = DiveEnvironment(surfaceTemperatureCelsius: 27, current: .strong, weather: .rain)
        typed = ConditionsAutofill.apply(Self.readings(), to: typed)
        #expect(typed.surfaceTemperatureCelsius == 27)
        #expect(typed.current == .strong)
        #expect(typed.weather == .rain)
        #expect(typed.waves == .light)
        #expect(typed.autoFilled == [.airTemperature, .waves])
    }

    @Test func aNewLookupReplacesOnlyAutoFields() {
        var env = ConditionsAutofill.apply(Self.readings(), to: DiveEnvironment())
        env.weather = .storm // the diver's fix
        env = ConditionsAutofill.reconciled(env)
        #expect(!env.autoFilled.contains(.weather))

        var later = Self.readings()
        later.waveHeightMeters = 2.5
        later.weatherCode = 0
        env = ConditionsAutofill.apply(later, to: env)
        #expect(env.waves == .strong)
        #expect(env.weather == .storm)
    }

    @Test func fieldsWithNoReadingStayEmptyAndUnmarked() {
        var readings = Self.readings()
        readings.seaSurfaceTemperatureCelsius = nil
        readings.currentSpeedMetersPerSecond = nil
        let env = ConditionsAutofill.apply(readings, to: DiveEnvironment())
        #expect(env.surfaceTemperatureCelsius == nil)
        #expect(env.current == nil)
        #expect(!env.autoFilled.contains(.surfaceTemperature))
        #expect(!env.autoFilled.contains(.current))
    }

    @Test func reconcileKeepsUntouchedAutoFieldsAndAllowsUnitRoundTrips() {
        var env = ConditionsAutofill.apply(Self.readings(), to: DiveEnvironment())
        // A value shown in °F and saved back unchanged comes back a hair off.
        env.airTemperatureCelsius = UnitConversion.celsius(fromFahrenheit: UnitConversion.fahrenheit(fromCelsius: 28.0) + 0.04)
        #expect(ConditionsAutofill.reconciled(env).autoFilled == Set(ConditionsField.allCases))
        // Clearing a field makes it the diver's.
        env.waves = nil
        #expect(!ConditionsAutofill.reconciled(env).autoFilled.contains(.waves))
        // Readings gone: nothing counts as auto.
        env.measured = nil
        #expect(ConditionsAutofill.reconciled(env).autoFilled.isEmpty)
    }

    @Test func copyingConditionsLeavesTheLookupBehind() {
        var env = ConditionsAutofill.apply(Self.readings(), to: DiveEnvironment(water: .salt, current: .strong))
        env = ConditionsAutofill.withoutLookup(env)
        #expect(env == DiveEnvironment(water: .salt, current: .strong))
    }

    // MARK: Readings to fields

    @Test func weatherCodesMapToTheLogsWeather() {
        #expect(ConditionsAutofill.weather(code: 0, windSpeedMetersPerSecond: 3) == .sunny)
        #expect(ConditionsAutofill.weather(code: 1, windSpeedMetersPerSecond: nil) == .sunny)
        #expect(ConditionsAutofill.weather(code: 2, windSpeedMetersPerSecond: 3) == .partlyCloudy)
        #expect(ConditionsAutofill.weather(code: 3, windSpeedMetersPerSecond: 3) == .overcast)
        #expect(ConditionsAutofill.weather(code: 45, windSpeedMetersPerSecond: 3) == .overcast)
        #expect(ConditionsAutofill.weather(code: 53, windSpeedMetersPerSecond: 3) == .rain)
        #expect(ConditionsAutofill.weather(code: 81, windSpeedMetersPerSecond: 3) == .rain)
        #expect(ConditionsAutofill.weather(code: 95, windSpeedMetersPerSecond: 3) == .storm)
        #expect(ConditionsAutofill.weather(code: 0, windSpeedMetersPerSecond: 10.8) == .windy)
        #expect(ConditionsAutofill.weather(code: 61, windSpeedMetersPerSecond: 15) == .rain)
        #expect(ConditionsAutofill.weather(code: 42, windSpeedMetersPerSecond: 3) == nil)
        #expect(ConditionsAutofill.weather(code: nil, windSpeedMetersPerSecond: 20) == nil)
    }

    @Test func waveAndCurrentBands() {
        #expect(ConditionsAutofill.waves(heightMeters: 0.2) == Strength.none)
        #expect(ConditionsAutofill.waves(heightMeters: 0.3) == .light)
        #expect(ConditionsAutofill.waves(heightMeters: 1.0) == .moderate)
        #expect(ConditionsAutofill.waves(heightMeters: 2.0) == .strong)
        #expect(ConditionsAutofill.current(speedMetersPerSecond: 0.05) == Strength.none)
        #expect(ConditionsAutofill.current(speedMetersPerSecond: 0.1) == .light)
        #expect(ConditionsAutofill.current(speedMetersPerSecond: 0.25) == .moderate)
        #expect(ConditionsAutofill.current(speedMetersPerSecond: 0.5) == .strong)
    }

    @Test func compassPointsAndKnots() {
        #expect(Compass.point(0) == "N")
        #expect(Compass.point(22) == "N")
        #expect(Compass.point(23) == "NE")
        #expect(Compass.point(350) == "N")
        #expect(Compass.point(-90) == "W")
        #expect(Compass.point(225) == "SW")
        #expect(abs(UnitConversion.knots(fromMetersPerSecond: 1852.0 / 3600.0) - 1) < 1e-12)
        #expect(abs(UnitConversion.metersPerSecond(fromKnots: UnitConversion.knots(fromMetersPerSecond: 3)) - 3) < 1e-12)
    }

    // MARK: Storage

    @Test func olderDivesWithoutLookupFieldsStillDecode() throws {
        let json = #"{"water":"salt","current":"light"}"#
        let env = try JSONDecoder().decode(DiveEnvironment.self, from: Data(json.utf8))
        #expect(env == DiveEnvironment(water: .salt, current: .light))
    }

    @Test func lookupFieldsRoundTrip() throws {
        let env = ConditionsAutofill.apply(Self.readings(), to: DiveEnvironment(water: .salt))
        let decoded = try JSONDecoder().decode(DiveEnvironment.self, from: JSONEncoder().encode(env))
        #expect(decoded == env)
    }
}

@MainActor
struct ConditionsPreferenceTests {
    @Test func autoFillIsOnByDefaultAndRemembered() {
        let suite = "conditions-pref-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = PreferencesStore(defaults: defaults)
        #expect(first.autoFillConditions)
        first.autoFillConditions = false
        #expect(!PreferencesStore(defaults: defaults).autoFillConditions)
    }
}
