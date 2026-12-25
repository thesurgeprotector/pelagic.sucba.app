import Foundation

/// A label printed (or written) on a logbook page, such as "Max. Depth".
enum PaperLogLabel: CaseIterable {
    case number, date, time, timeIn, timeOut, duration, bottomTime, surfaceInterval
    case maxDepth, averageDepth
    case startPressure, endPressure, pressures
    case waterTemperature, surfaceTemperature, airTemperature
    case visibility, weight, gas
    case site, location, country, buddy, guide, notes
    /// Words that mean one thing by a clock time and another by a pressure
    /// or a temperature ("In", "Start", "Air"); the value decides.
    case start, end, air, surface, bottom
    /// Running totals, tables and signatures. They take the value next to
    /// them, so a total isn't mistaken for this dive's own.
    case ignored

    /// English logbooks for now. Lowercase words, longest match wins.
    var phrases: [String] {
        switch self {
        case .number: ["dive no", "dive number", "dive #", "dive nr", "log no", "log #", "dive", "no", "nr", "#"]
        case .date: ["date", "dive date"]
        case .time: ["time", "time of day", "time in out", "time in / out"]
        case .timeIn: ["time in", "entry time", "start time", "time start", "time of entry", "entry"]
        case .timeOut: ["time out", "exit time", "end time", "time end", "time of exit", "exit"]
        case .duration: ["dive time", "duration", "total time", "time of this dive", "this dive", "dive duration", "actual dive time", "time underwater", "run time", "runtime", "divetime"]
        case .bottomTime: ["bottom time", "actual bottom time", "bt", "time at depth"]
        case .surfaceInterval: ["surface interval", "si", "surface int", "surf int"]
        case .maxDepth: ["max depth", "maximum depth", "depth max", "depth", "deepest", "maxdepth"]
        case .averageDepth: ["avg depth", "average depth", "mean depth", "depth avg", "ave depth"]
        case .startPressure: ["start pressure", "pressure start", "starting pressure", "psi start", "bar start", "start psi", "start bar", "air start", "start air", "pressure in", "psi in", "bar in", "air in", "tank start", "pressure begin", "beginning pressure"]
        case .endPressure: ["end pressure", "pressure end", "ending pressure", "psi end", "bar end", "end psi", "end bar", "air end", "end air", "pressure out", "psi out", "bar out", "air out", "tank end", "final pressure"]
        case .pressures: ["pressure", "tank pressure", "cylinder pressure", "pressure in out", "pressure in / out", "pressure start end", "pressure start / end", "air in / out", "air consumption", "psi", "bar"]
        case .waterTemperature: ["water temp", "water temperature", "bottom temp", "bottom temperature", "temp water", "temp bottom", "min temp", "temp", "temperature", "water"]
        case .surfaceTemperature: ["surface temp", "surface temperature", "temp surface"]
        case .airTemperature: ["air temp", "air temperature", "temp air"]
        case .visibility: ["visibility", "vis", "viz"]
        case .weight: ["weight", "weights", "weight used", "lead", "ballast"]
        case .gas: ["gas", "mix", "gas mix", "nitrox", "o2", "oxygen", "ean", "eanx", "breathing gas", "gas mixture", "nitrox mix"]
        case .site: ["dive site", "site", "site name", "name of site", "name of dive site", "divesite", "dive location"]
        case .location: ["location", "place", "area", "region", "city", "island"]
        case .country: ["country"]
        case .buddy: ["buddy", "buddies", "dive buddy", "buddy name", "partner", "dive partner", "buddy s name", "buddy s"]
        case .guide: ["guide", "divemaster", "dive master", "instructor", "dive guide", "divemaster instructor", "dive leader", "dm"]
        case .notes: ["notes", "comments", "comment", "remarks", "dive notes", "observations", "marine life", "description", "comments / notes", "notes / comments"]
        case .start: ["start", "in", "begin"]
        case .end: ["end", "out", "finish"]
        case .air: ["air"]
        case .surface: ["surface"]
        case .bottom: ["bottom"]
        case .ignored: ["bottom time to date", "time to date", "total time to date", "dive time to date", "cumulative time", "cumulative dive time", "cumulative bottom time", "accumulated time", "total dive time", "total bottom time", "total dives", "previous dives", "rnt", "abt", "tbt", "ndl", "pg", "pressure group", "residual nitrogen time", "signature", "signed", "verification", "verified by", "verification signature", "stamp", "certification no", "certification number", "cert no", "certification", "instructor no", "instructor number", "divemaster no", "safety stop", "tank size", "cylinder size", "tank volume", "air used", "gas used", "sac", "wetsuit", "suit", "exposure suit", "hours", "previous time", "total to date"]
        }
    }

    var takesWords: Bool {
        switch self {
        case .site, .location, .country, .buddy, .guide, .notes, .ignored: true
        default: false
        }
    }

    /// Phrases as words, longest first.
    static let index: [(words: [String], label: PaperLogLabel)] = allCases
        .flatMap { label in label.phrases.map { ($0.split(separator: " ").map(String.init), label) } }
        .sorted { $0.0.count > $1.0.count }
}

/// One thing a page says about a dive.
enum PaperLogValue: Equatable {
    case number(Int)
    case date(PaperLogValues.PaperDate)
    case timeIn(PaperLogValues.Clock), timeOut(PaperLogValues.Clock)
    case duration(TimeInterval), bottomTime(TimeInterval), surfaceInterval(TimeInterval)
    case maxDepth(PaperLogValues.Measure<PaperLogValues.LengthUnit>)
    case averageDepth(PaperLogValues.Measure<PaperLogValues.LengthUnit>)
    case visibility(PaperLogValues.Measure<PaperLogValues.LengthUnit>)
    case startPressure(PaperLogValues.Measure<PaperLogValues.PressureUnit>)
    case endPressure(PaperLogValues.Measure<PaperLogValues.PressureUnit>)
    case waterTemperature(PaperLogValues.Measure<PaperLogValues.TemperatureUnit>)
    case surfaceTemperature(PaperLogValues.Measure<PaperLogValues.TemperatureUnit>)
    case airTemperature(PaperLogValues.Measure<PaperLogValues.TemperatureUnit>)
    case weight(PaperLogValues.Measure<PaperLogValues.WeightUnit>)
    case gas(GasMix)
    case site(String), location(String), country(String), guide(String), notes(String)
    case buddies([String])
    case ignored
}

extension PaperLogLabel {
    /// What `text` says next to this label, or nil when it isn't this kind
    /// of value. `hint` is the unit printed with the label, e.g. "(ft)".
    func values(in text: String, hint: String = "", currentYear: Int) -> [PaperLogValue]? {
        typealias V = PaperLogValues
        func length(_ make: (V.Measure<V.LengthUnit>) -> PaperLogValue) -> [PaperLogValue]? {
            guard var m = V.length(text) else { return nil }
            m.unit = m.unit ?? V.length("1 " + hint)?.unit
            return [make(m)]
        }
        func temperature(_ make: (V.Measure<V.TemperatureUnit>) -> PaperLogValue) -> [PaperLogValue]? {
            guard var m = V.temperature(text), m.value <= 120 else { return nil }
            m.unit = m.unit ?? V.temperature("1 " + hint)?.unit
            return [make(m)]
        }
        let pressureHint = V.pressure("1 " + hint)?.unit
        func pressure(_ make: (V.Measure<V.PressureUnit>) -> PaperLogValue) -> [PaperLogValue]? {
            guard var m = V.pressure(text) else { return nil }
            m.unit = m.unit ?? pressureHint
            return [make(m)]
        }
        func pressurePair() -> [PaperLogValue]? {
            V.pressurePair(text).map {
                [.startPressure(.init(value: $0.start, unit: $0.unit ?? pressureHint)), .endPressure(.init(value: $0.end, unit: $0.unit ?? pressureHint))]
            }
        }
        /// "In"/"Out" and "Start"/"End": a clock time, else a pressure.
        func edge(time: (V.Clock) -> PaperLogValue, pressure make: (V.Measure<V.PressureUnit>) -> PaperLogValue) -> [PaperLogValue]? {
            if let clock = V.clock(text) { return [time(clock)] }
            guard let m = V.pressure(text), m.unit != nil || pressureHint != nil || m.value >= 20 else { return nil }
            return [make(.init(value: m.value, unit: m.unit ?? pressureHint))]
        }

        switch self {
        case .number:
            return V.match(#"^[\s:.#=]*(\d{1,5})(?![\d:/%°]|[.,]\d|\s*(?:m|ft|min|mins|bar|psi|kg|lbs?|st|nd|rd|th)\b)"#, in: V.repairDigits(text))
                .flatMap { $0.groups[1].flatMap { Int($0) } }.map { [.number($0)] }
        case .date:
            return V.date(text, labelled: true, currentYear: currentYear).map { [.date($0.date)] }
        case .time:
            if let pair = V.clockPair(text) { return [.timeIn(pair.from), .timeOut(pair.to)] }
            if let clock = V.clock(text), !(clock.hour == 0 && clock.minute > 0) { return [.timeIn(clock)] }
            return V.duration(text).map { [.duration($0)] }
        case .timeIn:
            if let pair = V.clockPair(text) { return [.timeIn(pair.from), .timeOut(pair.to)] }
            return V.clock(text, bareDigits: true).map { [.timeIn($0)] }
        case .timeOut: return V.clock(text, bareDigits: true).map { [.timeOut($0)] }
        case .duration: return V.duration(text).map { [.duration($0)] }
        case .bottomTime: return V.duration(text).map { [.bottomTime($0)] }
        case .surfaceInterval: return V.duration(text).map { [.surfaceInterval($0)] }
        case .maxDepth: return length { .maxDepth($0) }
        case .averageDepth: return length { .averageDepth($0) }
        case .visibility: return length { .visibility($0) }
        case .startPressure: return pressurePair() ?? pressure { .startPressure($0) }
        case .endPressure: return pressure { .endPressure($0) }
        case .pressures: return pressurePair()
        case .waterTemperature: return temperature { .waterTemperature($0) }
        case .surfaceTemperature: return temperature { .surfaceTemperature($0) }
        case .airTemperature: return temperature { .airTemperature($0) }
        case .weight:
            guard var m = V.weight(text) else { return nil }
            m.unit = m.unit ?? V.weight("1 " + hint)?.unit
            return [.weight(m)]
        case .gas: return V.gas(text, labelled: true).map { [.gas($0)] }
        case .site: return V.name(text).map { [.site($0)] }
        case .location: return V.name(text).map { [.location($0)] }
        case .country: return V.name(text).map { [.country($0)] }
        case .guide: return V.name(text).map { [.guide($0)] }
        case .notes: return V.words(text).map { [.notes($0)] }
        case .buddy:
            let names = V.names(text)
            return names.isEmpty ? nil : [.buddies(names)]
        case .start: return pressurePair() ?? edge(time: { .timeIn($0) }, pressure: { .startPressure($0) })
        case .end: return edge(time: { .timeOut($0) }, pressure: { .endPressure($0) })
        case .air: return pressurePair() ?? temperature { .airTemperature($0) }
        case .surface: return temperature { .surfaceTemperature($0) }
        case .bottom: return temperature { .waterTemperature($0) }
        case .ignored: return V.words(text).map { _ in [.ignored] }
        }
    }
}

/// A label found on the page, with whatever followed it in the same text.
struct PaperLogLabelHit {
    var label: PaperLogLabel
    /// Where the label itself is.
    var box: PaperText
    /// What followed it in the same piece of text, without the unit hint.
    var inline: String
    /// Unit printed with the label: "(ft)", or "m" at the end of a blank line.
    var hint: String
    /// Followed by ":" or "=", or the whole text is the label.
    var isFormal: Bool

    static let unitWords: Set<String> = ["m", "mtr", "mtrs", "meter", "meters", "metre", "metres", "ft", "feet", "bar", "bars", "psi", "min", "mins", "minutes", "hrs", "kg", "kgs", "lb", "lbs", "c", "f", "°", "º", "°c", "°f", "%", "h"]

    /// Splits a piece of text into labels and what follows each.
    /// `before` is any text ahead of the first label.
    static func find(in item: PaperText, currentYear: Int) -> (before: String, hits: [PaperLogLabelHit]) {
        let text = item.text
        guard let regex = try? NSRegularExpression(pattern: #"\p{L}[\p{L}0-9]*|\d+|\S"#) else { return (text, []) }
        let tokens = regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text) }
        let words = tokens.map { text[$0].lowercased() }

        struct Found { var label: PaperLogLabel; var range: Range<String.Index> }
        var found: [Found] = []
        var i = 0
        while i < tokens.count {
            guard let (label, next) = longestPhrase(at: i, words) else { i += 1; continue }
            let range = tokens[i].lowerBound..<tokens[next - 1].upperBound
            let after = next < words.count ? words[next] : ""
            let gapSinceLast = found.last.map { String(text[$0.range.upperBound..<range.lowerBound]) }
            let isFirst = gapSinceLast == nil && words[..<i].allSatisfy { unitWords.contains($0) || !$0.contains(where: \.isLetter) && !$0.contains(where: \.isNumber) }
            let followsLabel = gapSinceLast.map { splitHint($0).rest.isEmpty } ?? false
            let isCapitalised = text[range.lowerBound].isUppercase
            let accepted = isFirst || followsLabel || [":", "="].contains(after)
                || (!label.takesWords && (after.first?.isNumber ?? false) && !found.isEmpty)
                || (!label.takesWords && (after.first?.isNumber ?? false) && isCapitalised)
                || (!found.isEmpty && isCapitalised && [.date, .buddy, .guide, .location, .country, .site].contains(label))
            if accepted { found.append(Found(label: label, range: range)); i = next } else { i += 1 }
        }

        var hits: [PaperLogLabelHit] = []
        for (n, f) in found.enumerated() {
            let end = n + 1 < found.count ? found[n + 1].range.lowerBound : text.endIndex
            let rest = String(text[f.range.upperBound..<end])
            let (hint, inline) = splitHint(rest)
            let hasColon = V.match(#"^[\s.()\[\]\p{L}°/]{0,12}[:=]"#, in: rest) != nil && V.match(#"^\s*[.]?\s*(?:[(\[][^)\]]*[)\]])?\s*[:=]"#, in: rest) != nil
            let isWhole = found.count == 1 && inline.isEmpty
            if !hasColon, !inline.isEmpty, !reads(inline, as: f.label, currentYear: currentYear) { continue }
            let from = text.distance(from: text.startIndex, to: f.range.lowerBound), length = text.distance(from: f.range.lowerBound, to: f.range.upperBound)
            let unit = item.width / Double(max(1, text.count))
            var box = item
            box.text = String(text[f.range])
            box.x = item.x + Double(from) * unit
            box.width = Double(length) * unit
            // A unit printed before the label: "BAR/PSI START".
            let ahead = n == 0 ? String(text[..<f.range.lowerBound]) : ""
            hits.append(PaperLogLabelHit(label: f.label, box: box, inline: inline, hint: hint.isEmpty ? splitHint(ahead).hint : hint, isFormal: hasColon || isWhole))
        }
        guard let first = hits.first, let offset = found.first(where: { text[$0.range] == first.box.text[...] })?.range.lowerBound else { return (text, []) }
        return (String(text[..<offset]), hits)
    }

    private typealias V = PaperLogValues

    private static func longestPhrase(at i: Int, _ words: [String]) -> (PaperLogLabel, Int)? {
        for (phrase, label) in PaperLogLabel.index {
            var at = i
            var matched = true
            for (n, word) in phrase.enumerated() {
                // "Max. Depth", "Buddy's name", "Divemaster/Instructor".
                if n > 0 { while at < words.count, word != words[at], [".", "'", "’", "-", "/"].contains(words[at]) { at += 1 } }
                guard at < words.count, words[at] == word else { matched = false; break }
                at += 1
            }
            if matched { return (label, at) }
        }
        return nil
    }

    /// Without a colon, the words after a label must look like its value, or
    /// the "label" is just a word in a sentence ("Depth was great").
    private static func reads(_ inline: String, as label: PaperLogLabel, currentYear: Int) -> Bool {
        let words = inline.split(whereSeparator: \.isWhitespace)
        if label.takesWords {
            guard label != .notes, label != .ignored else { return true }
            let startsCapitalised = inline.first(where: \.isLetter)?.isUppercase ?? false
            return startsCapitalised ? words.count <= 8 : words.count <= 2
        }
        guard label.values(in: inline, currentYear: currentYear) != nil else { return false }
        let plainWords = words.filter { word in
            let lower = word.lowercased().trimmingCharacters(in: .punctuationCharacters)
            return lower.count > 2 && lower.allSatisfy(\.isLetter) && !unitWords.contains(lower)
        }
        return label == .date || plainWords.count <= 2
    }

    /// Takes a unit off the front of what follows a label ("(ft) 60" gives
    /// "ft" and "60"), or all of it when there is nothing but a unit
    /// ("______ m"). Two units ("m/ft") say nothing, so the hint is empty.
    static func splitHint(_ text: String) -> (hint: String, rest: String) {
        let units = #"(?:mtrs?|met(?:er|re)s?|m|ft|feet|bars?|psi|min(?:ute)?s?|hrs|kgs?|lbs?|[°º]\s?[cf]?|[cf]|%)"#
        let list = units + #"(?:\s*(?:/|or|\|)\s*"# + units + #")*"#
        var rest = text
        var hint = ""
        if let m = V.match(#"^[\s.:]*[(\[]\s*("# + list + #")\s*[)\]]\s*[:.=]?"#, in: text) ?? V.match(#"^[\s:.=_…\-]*("# + list + #")[\s:.=_…\-)]*$"#, in: text) ?? V.match(#"^\s*("# + list + #")\s*:"#, in: text) {
            hint = m.groups[1] ?? ""
            rest = String(text[m.range.upperBound...])
        }
        if hint.contains("/") || hint.contains("|") || hint.contains(" or ") { hint = "" }
        rest = rest.replacingOccurrences(of: #"^[\s:.=_…()\[\]]+|[\s_…]+$"#, with: "", options: .regularExpression)
        return (hint, rest)
    }
}
