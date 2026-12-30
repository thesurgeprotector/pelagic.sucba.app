import Foundation
import Testing
@testable import PelagicKit

struct SeparateUnitsTests {
    @Test func eachMeasureFollowsItsOwnSetting() {
        let mixed = UnitPreferences(depth: .imperial, pressure: .bar, temperature: .celsius, weight: .kilograms, volume: .cubicFeet)
        #expect(mixed.lengthSymbol == "ft")
        #expect(abs(mixed.displayLength(10) - 32.8084) < 1e-3)
        #expect(mixed.temperatureSymbol == "°C")
        #expect(mixed.displayTemperature(26) == 26)
        #expect(mixed.weightSymbol == "kg")
        #expect(mixed.displayWeight(4) == 4)
        #expect(mixed.volumeSymbol == "cu ft")
        #expect(abs(mixed.displayVolume(28.3168) - 1) < 1e-3)
        #expect(mixed.pressureSymbol == "bar")

        let other = UnitPreferences(depth: .metric, pressure: .psi, temperature: .fahrenheit, weight: .pounds, volume: .liters)
        #expect(other.lengthSymbol == "m")
        #expect(abs(other.displayTemperature(0) - 32) < 1e-9)
        #expect(abs(other.storedWeight(10) - 4.5359237) < 1e-6)
        #expect(other.volumeSymbol == "L")
    }

    @Test func systemShortcutSetsEveryMeasure() {
        #expect(UnitPreferences.imperial == UnitPreferences(depth: .imperial, pressure: .psi, temperature: .fahrenheit, weight: .pounds, volume: .cubicFeet))
        #expect(UnitPreferences.metric == UnitPreferences())
    }

    @Test func safetyStopFollowsDepthUnit() {
        #expect(SafetyStop.standard(for: UnitPreferences(depth: .imperial)).depthMeters == UnitConversion.meters(fromFeet: 15))
        #expect(SafetyStop.standard(for: UnitPreferences(depth: .metric, temperature: .fahrenheit)).depthMeters == 5)
    }
}

@MainActor
struct SeparateSettingsStoreTests {
    private func freshDefaults() -> UserDefaults {
        UserDefaults(suiteName: "SeparateSettingsStoreTests.\(UUID().uuidString)")!
    }

    @Test func eachUnitAndTimeSettingPersists() {
        let defaults = freshDefaults()
        let store = PreferencesStore(defaults: defaults, locale: Locale(identifier: "en_US"))
        store.units.temperature = .celsius
        store.units.volume = .liters
        store.dateTime = DateTimePreferences(clock: .twentyFourHour, dateOrder: .yearMonthDay)

        let reopened = PreferencesStore(defaults: defaults, locale: Locale(identifier: "en_US"))
        #expect(reopened.units == UnitPreferences(depth: .imperial, pressure: .psi, temperature: .celsius, weight: .pounds, volume: .liters))
        #expect(reopened.dateTime == DateTimePreferences(clock: .twentyFourHour, dateOrder: .yearMonthDay))
    }

    @Test func earlierSingleChoiceIsKept() {
        let defaults = freshDefaults()
        defaults.set("metric", forKey: "units.system")
        defaults.set("psi", forKey: "units.pressure")
        let store = PreferencesStore(defaults: defaults, locale: Locale(identifier: "en_US"))
        #expect(store.units == UnitPreferences(system: .metric, pressure: .psi))
        #expect(store.dateTime == DateTimePreferences())
    }
}

struct DateTimeFormatTests {
    // 2026-12-05 14:07 UTC
    private let date = Date(timeIntervalSince1970: 1_796_479_620)
    private let utc = TimeZone(identifier: "UTC")!
    private let english = Locale(identifier: "en_US")

    @Test func dateOrders() {
        #expect(DateTimePreferences(dateOrder: .dayMonthYear).date(date, timeZone: utc, locale: english) == "5 Dec 2026")
        #expect(DateTimePreferences(dateOrder: .monthDayYear).date(date, timeZone: utc, locale: english) == "Dec 5, 2026")
        #expect(DateTimePreferences(dateOrder: .yearMonthDay).date(date, timeZone: utc, locale: english) == "2026-12-05")
        #expect(!DateTimePreferences().date(date, timeZone: utc, locale: english).isEmpty)
    }

    @Test func clocks() {
        #expect(DateTimePreferences(clock: .twentyFourHour).time(date, timeZone: utc, locale: english) == "14:07")
        #expect(DateTimePreferences(clock: .twelveHour).time(date, timeZone: utc, locale: english) == "2:07 PM")
        #expect(DateTimePreferences(clock: .twentyFourHour, dateOrder: .yearMonthDay).dateAndTime(date, timeZone: utc, locale: english) == "2026-12-05, 14:07")
    }

    @Test func usesTheDivesTimeZone() {
        let manila = TimeZone(identifier: "Asia/Manila")!
        #expect(DateTimePreferences(clock: .twentyFourHour).time(date, timeZone: manila, locale: english) == "22:07")
    }

    @Test func localeForPickersCarriesTheClock() {
        #expect(DateTimePreferences(clock: .twentyFourHour).locale(adjusting: english).hourCycle == .zeroToTwentyThree)
        #expect(DateTimePreferences(clock: .twelveHour).locale(adjusting: Locale(identifier: "de_DE")).hourCycle == .oneToTwelve)
        #expect(DateTimePreferences().locale(adjusting: english) == english)
    }
}

struct MultipleComputersTests {
    @Test func olderSingleComputerDecodes() throws {
        let json = #"{"bcd":"B","regulator":"R","computer":"Old One","other":[],"lockerItemIDs":[]}"#
        let gear = try JSONDecoder().decode(DiveGear.self, from: Data(json.utf8))
        #expect(gear.computers == ["Old One"])
        #expect(gear.computer == "Old One")
    }

    @Test func severalComputersRoundTrip() throws {
        let gear = DiveGear(computers: ["Main", "Backup"])
        let decoded = try JSONDecoder().decode(DiveGear.self, from: JSONEncoder().encode(gear))
        #expect(decoded == gear)
        #expect(decoded.computer == "Main")
    }

    @Test func settingTheMainComputerKeepsBackups() {
        var gear = DiveGear(computers: ["Main", "Backup"])
        gear.computer = "New Main"
        #expect(gear.computers == ["New Main", "Backup"])
        gear.computer = ""
        #expect(gear.computers == ["Backup"])
        #expect(GearOptions.names(of: .computer, in: DiveGear(computers: ["A", " ", "B"])) == ["A", "B"])
    }
}

struct FullDateTests {
    @Test func weekdayDateAndTime() {
        let date = Date(timeIntervalSince1970: 1_796_479_620)
        let prefs = DateTimePreferences(clock: .twentyFourHour, dateOrder: .dayMonthYear)
        #expect(prefs.fullDateAndTime(date, timeZone: TimeZone(identifier: "UTC")!, locale: Locale(identifier: "en_US")) == "Saturday, 5 Dec 2026, 14:07")
    }
}

@MainActor
struct ConfirmSwipeDeleteTests {
    @Test func asksUntilTurnedOffAndCanBeTurnedBackOn() throws {
        let name = "ConfirmSwipeDeleteTests"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }

        let store = PreferencesStore(defaults: defaults)
        #expect(store.confirmSwipeDelete)
        store.confirmSwipeDelete = false
        #expect(!PreferencesStore(defaults: defaults).confirmSwipeDelete)
        store.confirmSwipeDelete = true
        #expect(PreferencesStore(defaults: defaults).confirmSwipeDelete)
    }
}
