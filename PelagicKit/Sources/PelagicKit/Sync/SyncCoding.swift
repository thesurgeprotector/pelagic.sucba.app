import Foundation

/// The JSON every client sends to and reads from Supabase.
///
/// Payloads use the PelagicKit `Codable` shapes with one difference from the
/// local store: dates are ISO 8601 UTC strings with milliseconds
/// ("2026-03-14T01:41:07.250Z"), so Postgres, Android and the web read them
/// without knowing Apple's reference date.
public enum SyncCoding {
    public static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(format(date))
        }
        return encoder
    }

    /// Reads ISO 8601 strings (any number of fraction digits, `Z` or an
    /// offset) and, for older local data, Apple reference-date numbers.
    public static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let text = try? container.decode(String.self) {
                guard let date = parse(text) else {
                    throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO 8601 date: \(text)")
                }
                return date
            }
            return Date(timeIntervalSinceReferenceDate: try container.decode(Double.self))
        }
        return decoder
    }

    /// "2026-03-14T01:41:07.250Z". Milliseconds, rounded down.
    public static func format(_ date: Date) -> String {
        let millis = (date.timeIntervalSince1970 * 1000).rounded(.down)
        let seconds = (millis / 1000).rounded(.down)
        let fraction = Int(millis - seconds * 1000)
        let base = wholeSecondFormatter.string(from: Date(timeIntervalSince1970: seconds))
        return String(base.dropLast()) + "." + String(format: "%03d", fraction) + "Z"
    }

    /// Parses ISO 8601 timestamps as Postgres and other clients write them:
    /// "2026-03-14T01:41:07Z", "...07.25Z", "...07.123456+00:00",
    /// "2026-03-14 01:41:07.1+08". Keeps up to millisecond precision.
    public static func parse(_ text: String) -> Date? {
        var value = text.trimmingCharacters(in: .whitespaces)
        guard value.count >= 19 else { return nil }
        // Postgres may use a space between date and time.
        if value[value.index(value.startIndex, offsetBy: 10)] == " " {
            value.replaceSubrange(value.index(value.startIndex, offsetBy: 10)...value.index(value.startIndex, offsetBy: 10), with: "T")
        }
        let head = String(value.prefix(19)) // yyyy-MM-ddTHH:mm:ss
        var rest = Substring(value.dropFirst(19))

        var fraction = 0.0
        if rest.first == "." {
            rest = rest.dropFirst()
            let digits = rest.prefix { $0.isASCII && $0.isNumber }
            guard !digits.isEmpty else { return nil }
            rest = rest.dropFirst(digits.count)
            let millis = String((digits + "000").prefix(3))
            fraction = Double(millis)! / 1000
        }

        let offsetSeconds: Int
        if rest.isEmpty || rest == "Z" || rest == "z" {
            offsetSeconds = 0
        } else if let sign = rest.first, sign == "+" || sign == "-" {
            let numbers = rest.dropFirst().filter { $0 != ":" }
            guard numbers.allSatisfy({ $0.isASCII && $0.isNumber }), [2, 4].contains(numbers.count) else { return nil }
            let hours = Int(numbers.prefix(2))!
            let minutes = numbers.count == 4 ? Int(numbers.suffix(2))! : 0
            offsetSeconds = (hours * 3600 + minutes * 60) * (sign == "-" ? -1 : 1)
        } else {
            return nil
        }

        guard let base = wholeSecondFormatter.date(from: head + "Z") else { return nil }
        return base.addingTimeInterval(fraction - Double(offsetSeconds))
    }

    /// Two timestamps that are the same once sent through Supabase (which
    /// keeps milliseconds from us).
    public static func sameInstant(_ a: Date, _ b: Date) -> Bool {
        abs(a.timeIntervalSince(b)) < 0.001
    }

    /// Rounds down to the millisecond, the precision that survives a round
    /// trip. Local change times are stamped with this so "unchanged since
    /// the last push" compares exactly.
    public static func truncated(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 * 1000).rounded(.down) / 1000)
    }

    nonisolated(unsafe) private static let wholeSecondFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()
}
