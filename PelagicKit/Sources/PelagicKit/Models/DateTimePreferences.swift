import Foundation

/// How dates and times are shown. "System" follows the phone's settings.
/// Dive times are always shown in the dive's own time zone.
public struct DateTimePreferences: Codable, Sendable, Equatable {
    public enum Clock: String, Codable, Sendable, CaseIterable {
        case system
        case twelveHour
        case twentyFourHour
    }

    public enum DateOrder: String, Codable, Sendable, CaseIterable {
        case system
        /// 5 Dec 2026
        case dayMonthYear
        /// Dec 5, 2026
        case monthDayYear
        /// 2026-12-05
        case yearMonthDay
    }

    public var clock: Clock
    public var dateOrder: DateOrder

    public init(clock: Clock = .system, dateOrder: DateOrder = .system) {
        self.clock = clock
        self.dateOrder = dateOrder
    }

    /// The date alone, e.g. "5 Dec 2026".
    public func date(_ date: Date, timeZone: TimeZone, locale: Locale = .current) -> String {
        guard let pattern = datePattern else {
            return date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, timeZone: timeZone))
        }
        return format(date, pattern, timeZone: timeZone, locale: locale)
    }

    /// The time alone, e.g. "2:07 PM" or "14:07".
    public func time(_ date: Date, timeZone: TimeZone, locale: Locale = .current) -> String {
        guard let pattern = timePattern else {
            return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone))
        }
        return format(date, pattern, timeZone: timeZone, locale: locale)
    }

    /// "5 Dec 2026, 14:07".
    public func dateAndTime(_ date: Date, timeZone: TimeZone, locale: Locale = .current) -> String {
        "\(self.date(date, timeZone: timeZone, locale: locale)), \(time(date, timeZone: timeZone, locale: locale))"
    }

    /// With the weekday, e.g. "Saturday, 5 Dec 2026, 14:07".
    public func fullDateAndTime(_ date: Date, timeZone: TimeZone, locale: Locale = .current) -> String {
        let day: String
        if datePattern == nil {
            day = date.formatted(Date.FormatStyle(date: .complete, time: .omitted, locale: locale, timeZone: timeZone))
        } else {
            let weekday = date.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).weekday(.wide))
            day = "\(weekday), \(self.date(date, timeZone: timeZone, locale: locale))"
        }
        return "\(day), \(time(date, timeZone: timeZone, locale: locale))"
    }

    /// `locale` with the chosen clock, for system controls such as date pickers.
    public func locale(adjusting locale: Locale = .current) -> Locale {
        guard clock != .system else { return locale }
        var components = Locale.Components(locale: locale)
        components.hourCycle = clock == .twelveHour ? .oneToTwelve : .zeroToTwentyThree
        return Locale(components: components)
    }

    private var datePattern: String? {
        switch dateOrder {
        case .system: nil
        case .dayMonthYear: "d MMM yyyy"
        case .monthDayYear: "MMM d, yyyy"
        case .yearMonthDay: "yyyy-MM-dd"
        }
    }

    private var timePattern: String? {
        switch clock {
        case .system: nil
        case .twelveHour: "h:mm a"
        case .twentyFourHour: "HH:mm"
        }
    }

    private func format(_ date: Date, _ pattern: String, timeZone: TimeZone, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}
