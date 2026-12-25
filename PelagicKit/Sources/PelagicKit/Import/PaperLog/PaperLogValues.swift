import Foundation

/// Reads single values as people write them in logbooks: "18,5 m", "60'",
/// "1h05", "3000-500 psi", "12 May '19". Nothing here knows about the page.
enum PaperLogValues {
    enum LengthUnit { case meters, feet }
    enum PressureUnit { case bar, psi }
    enum TemperatureUnit { case celsius, fahrenheit }
    enum WeightUnit { case kilograms, pounds }

    /// A number with its unit when written.
    struct Measure<Unit: Equatable>: Equatable {
        var value: Double
        var unit: Unit?
    }

    struct Clock: Equatable {
        var hour: Int
        var minute: Int
        /// Neither am/pm nor an hour that only a 24-hour clock has.
        var halfOfDayUnknown = false
        var minutes: Int { hour * 60 + minute }
    }

    /// A date as written. `first` and `second` are kept apart from day and
    /// month because the order depends on who wrote it.
    enum PaperDate: Equatable {
        case known(year: Int?, month: Int, day: Int)
        case numeric(first: Int, second: Int, year: Int?)
    }

    // MARK: Matching

    /// Capture groups of the first match (index 0 is the whole match), and
    /// where it was.
    static func match(_ pattern: String, in text: String) -> (groups: [String?], range: Range<String.Index>)? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let found = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(found.range, in: text) else { return nil }
        let groups = (0..<found.numberOfRanges).map { Range(found.range(at: $0), in: text).map { String(text[$0]) } }
        return (groups, range)
    }

    /// Letters that handwriting readers return for digits (O, l, I, |, S),
    /// put right inside numbers only: "l8.5 m" is 18.5 m, "3OOO" is 3000.
    static func repairDigits(_ text: String) -> String {
        guard text.contains(where: { "OolI|S".contains($0) }), text.contains(where: \.isNumber),
              let regex = try? NSRegularExpression(pattern: #"(?<![\p{L}\d])[0-9OolI|S]*[0-9][0-9OolI|S]*(?=$|[^\p{L}\d|]|(?:m|ft|feet|mins?|bar|psi|kgs?|lbs?|c|f)\b)|(?<=[0-9][:/.,\-])[0-9OolI|S]+(?=$|[^\p{L}\d|])|(?<![\p{L}\d])[OolI|S]{1,2}(?=[:/][0-9OolI|S])"#)
        else { return text }
        var result = text
        for found in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(found.range, in: result) else { continue }
            let digits = result[range].map { c -> Character in
                switch c {
                case "O", "o": "0"
                case "l", "I", "|": "1"
                case "S": "5"
                default: c
                }
            }
            result.replaceSubrange(range, with: String(digits))
        }
        return result
    }

    static func number(_ text: String?) -> Double? { text.flatMap(XElement.parseNumber) }

    // MARK: Measures

    private static let start = #"^[\s:=~≈<>(\-]*"#
    /// A decimal number that isn't part of a date, time or longer number.
    private static let decimal = #"(\d{1,4}(?:[.,]\d{1,2})?)(?![\d:/]|[.,]\d)"#

    static let lengthUnits = #"(m|mt|mts|mtrs?|met(?:er|re)s?|ft|feet|foot|['’′])"#
    static let pressureUnits = #"(bars?|b|psi|lbs|kg/cm2)"#

    /// Depth or visibility.
    static func length(_ text: String) -> Measure<LengthUnit>? {
        guard let g = measure(text, units: lengthUnits, others: #"min|bar|psi|kg|lb|[°º]|c\b|f\b|%|h|l\b"#), let value = number(g[1]) else { return nil }
        return Measure(value: value, unit: g[2].map { $0.lowercased().hasPrefix("m") ? .meters : .feet })
    }

    static func temperature(_ text: String) -> Measure<TemperatureUnit>? {
        guard let g = measure(text, units: #"[°º˚*]?\s?([cf])\b|[°º˚]"#, others: #"min|bar|psi|kg|lb|m\b|ft|%|l\b"#), let value = number(g[1]) else { return nil }
        return Measure(value: value, unit: (g.count > 2 ? g[2] : nil).map { $0.lowercased() == "c" ? .celsius : .fahrenheit })
    }

    static func weight(_ raw: String) -> Measure<WeightUnit>? {
        // "lbs" by hand is often read as "Ibs", "1bs" or "lOs".
        let text = raw.replacingOccurrences(of: #"(?<=\d)\s*[lLI1|][bO06]s\b"#, with: " lbs", options: .regularExpression)
        guard let g = measure(text, units: #"(kgs?|kilos?|lbs?|pounds?|#)"#, others: #"min|bar|psi|m\b|ft|[°º%]|l\b"#), let value = number(g[1]) else { return nil }
        return Measure(value: value, unit: g[2].map { $0.lowercased().hasPrefix("k") ? .kilograms : .pounds })
    }

    static func pressure(_ text: String) -> Measure<PressureUnit>? {
        let text = joiningThousands(text)
        guard let g = measure(text, units: pressureUnits, others: #"min|kg|m\b|ft|[°º%]|l\b|cu"#), let value = number(g[1]) else { return nil }
        return Measure(value: value, unit: pressureUnit(g[2]))
    }

    /// Start and end written together: "200-50 bar", "3000 / 500", "200 → 50".
    static func pressurePair(_ text: String) -> (start: Double, end: Double, unit: PressureUnit?)? {
        let text = joiningThousands(repairDigits(text))
        let pattern = start + #"(\d{2,4})\s*"# + pressureUnits + #"?\s*(?:-|–|—|/|→|>|to|,)+\s*(\d{1,4})\s*"# + pressureUnits + #"?(?![\d/:\p{L}])"#
        guard let g = match(pattern, in: text)?.groups, let a = number(g[1]), let b = number(g[3]) else { return nil }
        let unit = pressureUnit(g[2]) ?? pressureUnit(g[4])
        // Without a unit this must look like a tank: full to near empty.
        guard a > b, unit != nil || a >= 100 else { return nil }
        return (a, b, unit)
    }

    private static func pressureUnit(_ text: String?) -> PressureUnit? {
        guard let text = text?.lowercased() else { return nil }
        return text == "psi" || text == "lbs" ? .psi : .bar
    }

    /// "3,000" and "3 000" are three thousand, not 3.0.
    private static func joiningThousands(_ text: String) -> String {
        text.replacingOccurrences(of: #"\b(\d)[,. ](\d{3})\b"#, with: "$1$2", options: .regularExpression)
    }

    /// Groups of number + unit, or nil when the text is something else or
    /// carries the unit of another kind of value.
    private static func measure(_ raw: String, units: String, others: String) -> [String?]? {
        let text = repairDigits(raw)
        guard let found = match(start + decimal + #"\s*(?:"# + units + #")?(?!\p{L})"#, in: text) else { return nil }
        let rest = String(text[found.range.upperBound...])
        // The unit group is empty: make sure it isn't another unit.
        if (found.groups.last ?? nil) == nil, match(#"^\s*(?:"# + others + ")", in: rest) != nil { return nil }
        return found.groups
    }

    // MARK: Time

    static func clock(_ raw: String, bareDigits: Bool = false) -> Clock? {
        let text = repairDigits(raw)
        let half = #"\s*(a\.?m\.?|p\.?m\.?|a|p)?(?!\p{L})"#
        if let g = match(start + #"(\d{1,2})\s?[:.hH]\s?(\d{2})"# + half + #"(?![\d/])"#, in: text)?.groups {
            return clock(hour: g[1], minute: g[2], half: g[3])
        }
        if let g = match(start + #"(\d{1,2})\s*(a\.?m\.?|p\.?m\.?)(?!\p{L})"#, in: text)?.groups {
            return clock(hour: g[1], minute: "0", half: g[2])
        }
        if bareDigits, let g = match(start + #"([01]?\d|2[0-3])([0-5]\d)"# + half + #"(?=\s*(?:h|hrs?)?\s*$)"#, in: text)?.groups {
            return clock(hour: g[1], minute: g[2], half: g[3])
        }
        return nil
    }

    private static func clock(hour: String?, minute: String?, half: String?) -> Clock? {
        guard var h = hour.flatMap({ Int($0) }), let m = minute.flatMap({ Int($0) }), h < 24, m < 60 else { return nil }
        let twentyFour = h > 12 || h == 0 || (hour?.hasPrefix("0") ?? false)
        if let half = half?.lowercased().first, h <= 12 {
            h = h % 12 + (half == "p" ? 12 : 0)
            return Clock(hour: h, minute: m)
        }
        return Clock(hour: h, minute: m, halfOfDayUnknown: !twentyFour)
    }

    /// "10:30 - 11:15".
    static func clockPair(_ text: String) -> (from: Clock, to: Clock)? {
        guard let split = match(#"\s*(?:-|–|—|→|>|\bto\b)+\s*"#, in: text),
              let from = clock(String(text[..<split.range.lowerBound])),
              let to = clock(String(text[split.range.upperBound...])) else { return nil }
        return (from, to)
    }

    /// Seconds. "45", "45 min", "45'", "1:05", "1h05", "1 hr 5 min".
    static func duration(_ raw: String) -> TimeInterval? {
        let text = repairDigits(raw)
        if let g = match(start + #"(\d{1,2})\s*(?:h|hrs?|hours?)\s*(?:(\d{1,2})\s*(?:m|mins?|minutes?|')?)?(?![\p{L}\d])"#, in: text)?.groups, let h = number(g[1]) {
            return h * 3600 + (number(g[2]) ?? 0) * 60
        }
        if let g = match(start + #"(\d{1,3}):(\d{2})(?::(\d{2}))?(?!\d|\s*[ap]\.?m)"#, in: text)?.groups, let a = number(g[1]), let b = number(g[2]), b < 60 {
            if let c = number(g[3]) { return a * 3600 + b * 60 + c }
            // h:mm up to 5 hours, else mm:ss.
            return a <= 5 ? a * 3600 + b * 60 : a * 60 + b
        }
        if let g = match(start + #"(\d{1,3})(?![\d.,:/])\s*(m|mins?|minutes?|['’′])?(?!\p{L}|\s*(?:bar|psi|kg|lb|ft|[°º%]))"#, in: text)?.groups, let minutes = number(g[1]), minutes > 0 {
            return minutes * 60
        }
        return nil
    }

    // MARK: Date

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let monthPattern = #"(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?"#

    /// - Parameter labelled: the text sits by a "Date" label, so shorter
    ///   forms count too (no year, or spaces between the parts).
    static func date(_ raw: String, labelled: Bool, currentYear: Int) -> (date: PaperDate, range: Range<String.Index>, text: String)? {
        let text = repairDigits(raw)
        let year = #"(\d{4}|['’]?\d{2})"#
        func result(_ date: PaperDate, _ range: Range<String.Index>) -> (PaperDate, Range<String.Index>, String) { (date, range, text) }

        if let (g, range) = match(#"(?<!\d)(\d{1,2})(?:st|nd|rd|th)?[\s.\-/]*"# + monthPattern + #"(?:[\s.,\-/]*"# + year + #"(?![\d:]))?"#, in: text),
           let day = Int(g[1]!), (1...31).contains(day), let month = month(g[2]), labelled || g[3] != nil {
            return result(.known(year: fullYear(g[3], currentYear), month: month, day: day), range)
        }
        if let (g, range) = match(#"(?<!\p{L})"# + monthPattern + #"[\s\-]*(\d{1,2})(?:st|nd|rd|th)?(?![\d:])(?:[\s.,\-/]*"# + year + #"(?![\d:]))?"#, in: text),
           let day = Int(g[2]!), (1...31).contains(day), let month = month(g[1]), labelled || g[3] != nil {
            return result(.known(year: fullYear(g[3], currentYear), month: month, day: day), range)
        }
        if let (g, range) = match(#"(?<!\d)(\d{4})\s?[/.\-]\s?(\d{1,2})\s?[/.\-]\s?(\d{1,2})(?!\d)"#, in: text),
           let y = Int(g[1]!), let m = Int(g[2]!), let d = Int(g[3]!), (1...12).contains(m), (1...31).contains(d) {
            return result(.known(year: y, month: m, day: d), range)
        }
        let separator = labelled ? #"\s?[/.\-\s|]\s?"# : #"\s?[/.\-]\s?"#
        if let (g, range) = match(#"(?<![\d.,])(\d{1,2})"# + separator + #"(\d{1,2})"# + separator + #"(\d{4}|['’]?\d{2})(?![\d.,:])"#, in: text),
           let a = Int(g[1]!), let b = Int(g[2]!), plausible(a, b) {
            return result(.numeric(first: a, second: b, year: fullYear(g[3], currentYear)), range)
        }
        if labelled, let (g, range) = match(#"(?<![\d.,])(\d{1,2})\s?[/.\-]\s?(\d{1,2})(?![\d.,:])"#, in: text),
           let a = Int(g[1]!), let b = Int(g[2]!), plausible(a, b) {
            return result(.numeric(first: a, second: b, year: nil), range)
        }
        return nil
    }

    private static func plausible(_ a: Int, _ b: Int) -> Bool {
        (1...31).contains(a) && (1...31).contains(b) && (a <= 12 || b <= 12)
    }

    private static func month(_ name: String?) -> Int? {
        name.flatMap { months.firstIndex(of: $0.lowercased()) }.map { $0 + 1 }
    }

    /// Two digits mean this century, unless that is still to come ('98).
    private static func fullYear(_ text: String?, _ currentYear: Int) -> Int? {
        guard let digits = text?.filter(\.isNumber), let value = Int(digits) else { return nil }
        if digits.count == 4 { return value }
        let century = currentYear / 100 * 100
        return century + value > currentYear ? century - 100 + value : century + value
    }

    // MARK: Gas

    /// "EAN32", "Nitrox 32%", "32 %", "Air". Needs a word or % sign unless
    /// it sits by an oxygen label.
    static func gas(_ raw: String, labelled: Bool) -> GasMix? {
        if match(#"^[\s:=(]*(?:compressed\s+)?air\b(?!\s*(?:temp|in|out|used|start|end|consum))"#, in: raw) != nil, labelled { return .air }
        let patterns = [#"\b(?:ean\s?x?|nitrox|nx|eanx)\s*[:\-]?\s*(\d{2})(?!\d)"#, #"(?<![\d.])(\d{2})\s*%\s*(?:o2|nitrox|ean|$)"#, #"\bo2\s*[:\-]?\s*(\d{2})(?!\d)"#]
            + (labelled ? [#"^[\s:=]*(\d{2})\s*%?\s*$"#] : [])
        for pattern in patterns {
            if let g = match(pattern, in: raw)?.groups, let percent = number(g[1]), (21...100).contains(percent) {
                return percent == 21 ? .air : .nitrox(percent)
            }
        }
        return nil
    }

    // MARK: Choosing between readings

    /// The reader's best guess, or a runner-up that fixes one of two common
    /// slips: a handwritten capital read as a small letter ("sample Reef"),
    /// and a dive number run into the date ("2620/7/2021").
    static func bestReading(_ text: String, alternatives: [String], currentYear: Int) -> String {
        func hasDate(_ text: String) -> Bool { date(text, labelled: false, currentYear: currentYear) != nil }
        var best = text
        if match(#"\d{3}\s?[/.\-]\s?\d{1,2}\s?[/.\-]\s?\d{2}"#, in: text) != nil, !hasDate(text), let fixed = alternatives.first(where: hasDate) {
            best = fixed
        }
        func capitals(_ text: String) -> Int { text.split(separator: " ").count { $0.first?.isUppercase ?? false } }
        /// The same but for the first letter of each word.
        func isSame(_ other: String) -> Bool {
            let a = best.split(separator: " "), b = other.split(separator: " ")
            return a.count == b.count && zip(a, b).allSatisfy { $0.dropFirst() == $1.dropFirst() && $0.prefix(1).lowercased() == $1.prefix(1).lowercased() }
        }
        return alternatives.first { isSame($0) && capitals($0) > capitals(best) } ?? best
    }

    // MARK: Words

    /// Without the ruled lines, dots and colons printed around a value.
    static func words(_ raw: String) -> String? {
        let cleaned = raw
            .replacingOccurrences(of: #"[_…]+|\.{2,}|-{3,}"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " :;=|,-–•*\t\n"))
        return cleaned.contains(where: { $0.isLetter || $0.isNumber }) ? cleaned : nil
    }

    /// `words`, unless they are only a measurement or a time ("39 min").
    static func name(_ raw: String) -> String? {
        guard let words = words(raw), match(#"^\d[\d.,:/\s]*(?:m|ft|feet|mins?|bar|psi|kgs?|lbs?|[ap]m|%|[°º]\s?[cf]?)?$"#, in: repairDigits(words)) == nil else { return nil }
        return words
    }

    static func names(_ raw: String) -> [String] {
        raw.replacingOccurrences(of: #"\s+(?:and|und|et|y)\s+|[,;/&+]"#, with: "\u{1F}", options: .regularExpression)
            .split(separator: "\u{1F}").compactMap { name(String($0)) }
    }
}
