import Foundation

/// Turns the text on scanned logbook pages into dives for the diver to check.
///
/// Rules (the spec other platforms follow):
/// - Everything is stored in metric. A written unit always wins; then the
///   unit printed on the page; then the one used elsewhere in the scan; then
///   what the number can only be (3000 is psi); then the diver's own units,
///   which marks the value as a guess.
/// - 03/04 is read in the order proved by another date in the scan (25/04),
///   or by a printed "DD/MM", else in the diver's usual order, marked.
/// - No time on the page: noon, or an hour after the dive before it on the
///   same day, marked. (Midnight would tag it as a night dive.)
/// - No date: the draft can't be added until the diver sets one.
/// - Clock times are kept as written, like in imported files (zone "UTC"
///   until the dive has a place, see `DiveTimeZone`).
public enum PaperLogParser {
    /// Deeper or longer than this is worth a second look, not wrong.
    static let unlikelyDepthMeters = 60.0
    static let unlikelyDuration: TimeInterval = 180 * 60

    /// - Parameters:
    ///   - units: the diver's own units, used when the pages don't say.
    ///   - dayFirst: whether the diver writes 3 April as 03/04.
    public static func drafts(from pages: [PaperPage], units: UnitPreferences, dayFirst: Bool, now: Date = .now) -> [PaperLogDraft] {
        let currentYear = utc.component(.year, from: now)
        let entries = pages.enumerated().flatMap { index, page in
            PaperLogForm.entries(on: page, currentYear: currentYear).filter(\.isDive).map { entry in
                var entry = entry
                entry.page = index
                return entry
            }
        }
        let context = Context(entries: entries, pages: pages, units: units, dayFirst: dayFirst, now: now, currentYear: currentYear)
        let dates = context.dates(entries)
        var drafts: [PaperLogDraft] = []
        for (entry, date) in zip(entries, dates) {
            drafts.append(context.draft(entry, date: date, after: drafts.last))
        }
        return drafts
    }

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// What the scan as a whole says about units and dates.
    private struct Context {
        typealias V = PaperLogValues
        let units: UnitPreferences
        let now: Date
        let currentYear: Int
        let length: V.LengthUnit?
        let pressure: V.PressureUnit?
        let temperature: V.TemperatureUnit?
        let weight: V.WeightUnit?
        let dayFirst: Bool
        /// Another date in the scan, or the form, proves the order.
        let isDateOrderKnown: Bool

        init(entries: [PaperLogEntry], pages: [PaperPage], units: UnitPreferences, dayFirst: Bool, now: Date, currentYear: Int) {
            self.units = units
            self.now = now
            self.currentYear = currentYear
            length = Self.only(entries.flatMap { [$0.maxDepth?.unit, $0.averageDepth?.unit, $0.visibility?.unit] })
            pressure = Self.only(entries.flatMap { [$0.startPressure?.unit, $0.endPressure?.unit] })
            temperature = Self.only(entries.flatMap { [$0.waterTemperature?.unit, $0.surfaceTemperature?.unit, $0.airTemperature?.unit] })
            weight = Self.only(entries.map { $0.weight?.unit })

            var orders: Set<Bool> = []
            for case .numeric(let first, let second, _)? in entries.map(\.date) {
                if first > 12 { orders.insert(true) }
                if second > 12 { orders.insert(false) }
            }
            if orders.isEmpty {
                for text in pages.flatMap(\.texts).map(\.text) {
                    if V.match(#"\bd{1,2}\s*[/.\-]?\s*m{1,2}\s*[/.\-]?\s*y{1,4}\b"#, in: text) != nil { orders.insert(true) }
                    if V.match(#"\bm{1,2}\s*[/.\-]?\s*d{1,2}\s*[/.\-]?\s*y{1,4}\b"#, in: text) != nil { orders.insert(false) }
                }
            }
            isDateOrderKnown = orders.count == 1
            self.dayFirst = orders.count == 1 ? orders.contains(true) : dayFirst
        }

        /// The one unit the scan uses, or nil when there is none or a mix.
        private static func only<U: Hashable>(_ found: [U?]) -> U? {
            let all = Set(found.compactMap { $0 })
            return all.count == 1 ? all.first : nil
        }

        // MARK: Dates

        struct ResolvedDate {
            var date: Date
            var doubt: PaperLogDraft.Doubt?
        }

        func dates(_ entries: [PaperLogEntry]) -> [ResolvedDate?] {
            let parts = entries.map { $0.date.flatMap(dayAndMonth) }
            return parts.indices.map { i in
                guard let part = parts[i] else { return nil }
                var doubt: PaperLogDraft.Doubt? = part.isUnsure ? .dayOrMonth : nil
                var year = part.year
                if year == nil {
                    doubt = .yearAssumed
                    year = parts[..<i].reversed().lazy.compactMap { $0?.year }.first ?? parts[i...].lazy.compactMap { $0?.year }.first
                }
                if year == nil, let date = Self.date(currentYear, part.month, part.day) {
                    year = date > now ? currentYear - 1 : currentYear
                }
                guard let year, let date = Self.date(year, part.month, part.day) else { return nil }
                if date > now.addingTimeInterval(86_400) || year < 1940 { doubt = .unlikely }
                return ResolvedDate(date: date, doubt: doubt)
            }
        }

        private func dayAndMonth(_ date: V.PaperDate) -> (day: Int, month: Int, year: Int?, isUnsure: Bool)? {
            switch date {
            case .known(let year, let month, let day): return (day, month, year, false)
            case .numeric(let first, let second, let year):
                if first > 12 { return (first, second, year, false) }
                if second > 12 { return (second, first, year, false) }
                return (dayFirst ? first : second, dayFirst ? second : first, year, !isDateOrderKnown && first != second)
            }
        }

        /// Midnight UTC, or nil for dates that don't exist (31 February).
        private static func date(_ year: Int, _ month: Int, _ day: Int) -> Date? {
            let parts = DateComponents(year: year, month: month, day: day)
            guard let date = utc.date(from: parts), utc.component(.day, from: date) == day else { return nil }
            return date
        }

        // MARK: One dive

        func draft(_ entry: PaperLogEntry, date: ResolvedDate?, after previous: PaperLogDraft?) -> PaperLogDraft {
            var doubts: [PaperLogDraft.Field: PaperLogDraft.Doubt] = [:]
            func doubt(_ field: PaperLogDraft.Field, _ reason: PaperLogDraft.Doubt?) {
                if let reason, doubts[field] == nil { doubts[field] = reason }
            }

            // Date and time.
            let day = date?.date ?? previous.map { utc.startOfDay(for: $0.dive.startTime) } ?? utc.startOfDay(for: now)
            doubt(.date, date == nil ? .missing : date?.doubt)
            let timing = timing(entry)
            var start: Date
            if let minutes = timing.startMinutes {
                start = day.addingTimeInterval(Double(minutes) * 60)
                doubt(.time, timing.startDoubt)
            } else {
                start = day.addingTimeInterval(12 * 3600)
                if let before = previous?.dive.startTime, utc.isDate(before, inSameDayAs: day), date != nil {
                    start = max(start, before.addingTimeInterval(3600))
                    if !utc.isDate(start, inSameDayAs: day) { start = before }
                }
                doubt(.time, .missing)
            }

            var dive = DiveLog(startTime: start, manualNumber: entry.number, timeZoneIdentifier: "UTC")
            dive.source = .file(FileImportInfo(format: .paperLog, importedAt: now))
            dive.details.durationSeconds = timing.duration
            dive.details.bottomTimeSeconds = entry.bottomTime
            doubt(.duration, timing.durationDoubt)
            dive.details.surfaceIntervalOverrideSeconds = entry.surfaceInterval

            // Depth and distance.
            func meters(_ measure: V.Measure<V.LengthUnit>?, _ field: PaperLogDraft.Field) -> Double? {
                guard let measure else { return nil }
                let unit = measure.unit ?? length
                // 80 is a depth in feet for nearly everyone.
                let guess: V.LengthUnit = units.depth == .imperial || (field == .maxDepth && measure.value > PaperLogParser.unlikelyDepthMeters) ? .feet : .meters
                if unit == nil { doubt(field, .unitAssumed) }
                return (unit ?? guess) == .feet ? UnitConversion.meters(fromFeet: measure.value) : measure.value
            }
            dive.details.maxDepthMeters = meters(entry.maxDepth, .maxDepth)
            dive.details.averageDepthMeters = meters(entry.averageDepth, .averageDepth)
            dive.environment.visibilityMeters = meters(entry.visibility, .visibility)
            if let depth = dive.details.maxDepthMeters {
                if depth > PaperLogParser.unlikelyDepthMeters || depth <= 0 { doubts[.maxDepth] = .unlikely }
                if let average = dive.details.averageDepthMeters, average > depth { doubts[.averageDepth] = .unlikely }
            } else {
                doubt(.maxDepth, .missing)
            }

            // Tank.
            let isPSI = isPSI(entry)
            func bar(_ value: Double?) -> Double? { value.map { isPSI.value ? UnitConversion.bar(fromPSI: $0) : $0 } }
            let startBar = bar(entry.startPressure?.value), endBar = bar(entry.endPressure?.value)
            if startBar != nil || endBar != nil || entry.gas != nil {
                dive.gas.tanks = [TankUse(mix: entry.gas ?? .air, startPressureBar: startBar, endPressureBar: endBar)]
            }
            if isPSI.isGuess {
                if startBar != nil { doubt(.startPressure, .unitAssumed) }
                if endBar != nil { doubt(.endPressure, .unitAssumed) }
            }
            if let startBar, !(20...350).contains(startBar) { doubts[.startPressure] = .unlikely }
            if let endBar, endBar > startBar ?? 350 { doubts[.endPressure] = .unlikely }

            // Water and air.
            func celsius(_ measure: V.Measure<V.TemperatureUnit>?, _ field: PaperLogDraft.Field) -> Double? {
                guard let measure else { return nil }
                let isFahrenheit: Bool
                if let unit = measure.unit ?? temperature {
                    isFahrenheit = unit == .fahrenheit
                } else if measure.value > 45 {
                    isFahrenheit = true
                } else if measure.value < 34 {
                    isFahrenheit = false // sea water is never this cold in °F
                } else {
                    isFahrenheit = units.temperature == .fahrenheit
                    doubt(field, .unitAssumed)
                }
                let result = isFahrenheit ? UnitConversion.celsius(fromFahrenheit: measure.value) : measure.value
                if !(-3...45).contains(result) { doubts[field] = .unlikely }
                return result
            }
            dive.environment.bottomTemperatureCelsius = celsius(entry.waterTemperature, .waterTemperature)
            dive.environment.surfaceTemperatureCelsius = celsius(entry.surfaceTemperature, .surfaceTemperature)
            dive.environment.airTemperatureCelsius = celsius(entry.airTemperature, .airTemperature)

            if let lead = entry.weight {
                let unit = lead.unit ?? weight
                if unit == nil { doubt(.weight, .unitAssumed) }
                let isPounds = (unit ?? (units.weight == .pounds ? .pounds : .kilograms)) == .pounds
                dive.gear.weightKilograms = isPounds ? UnitConversion.kilograms(fromPounds: lead.value) : lead.value
                if dive.gear.weightKilograms ?? 0 > 25 { doubts[.weight] = .unlikely }
            }

            // Place and people. A "Location" with no site is the site.
            dive.location.siteName = entry.site ?? entry.location ?? ""
            dive.location.region = entry.site == nil ? "" : entry.location ?? ""
            dive.location.country = entry.country
            if dive.location.siteName.isEmpty { doubt(.site, .missing) }
            if let fixed = PaperLogNames.fixingSiteWords(dive.location.siteName) {
                dive.location.siteName = fixed
                doubt(.site, .corrected)
            }
            dive.people.buddies = entry.buddies
            dive.people.guide = entry.guide ?? ""
            dive.notes.text = entry.notes.joined(separator: "\n")

            for field in entry.unclear { doubt(field, .unclear) }
            for field in entry.inferred { doubt(field, .inferred) }
            return PaperLogDraft(dive: dive, page: entry.page, doubts: doubts, leftover: entry.leftover)
        }

        /// Both ends of a tank are in one unit. Over 350 can only be psi.
        private func isPSI(_ entry: PaperLogEntry) -> (value: Bool, isGuess: Bool) {
            if let unit = entry.startPressure?.unit ?? entry.endPressure?.unit { return (unit == .psi, false) }
            let highest = max(entry.startPressure?.value ?? 0, entry.endPressure?.value ?? 0)
            if highest > 350 { return (true, false) }
            // A start this low can only be bar.
            if entry.startPressure != nil { return (false, false) }
            if let pressure { return (pressure == .psi, false) }
            return (units.pressure == .psi, true)
        }

        private struct Timing {
            var startMinutes: Int?
            var startDoubt: PaperLogDraft.Doubt?
            var duration: TimeInterval?
            var durationDoubt: PaperLogDraft.Doubt?
        }

        private func timing(_ entry: PaperLogEntry) -> Timing {
            var result = Timing(duration: entry.duration)
            if let clock = entry.timeIn {
                var minutes = clock.minutes
                if clock.halfOfDayUnknown {
                    // "2:30" is the afternoon; nobody dives at that hour of the night.
                    if (1...5).contains(clock.hour) { minutes += 12 * 60 }
                    if (1...7).contains(clock.hour) { result.startDoubt = .amOrPm }
                }
                result.startMinutes = minutes
                if let out = entry.timeOut {
                    let cycle = clock.halfOfDayUnknown || out.halfOfDayUnknown ? 12 * 60 : 24 * 60
                    let between = Double(((out.minutes - clock.minutes) % cycle + cycle) % cycle) * 60
                    if result.duration == nil {
                        result.duration = between > 0 ? between : nil
                    } else if abs(between - (result.duration ?? 0)) > 5 * 60 {
                        result.durationDoubt = .unlikely
                    }
                }
            }
            if result.duration == nil, let bottom = entry.bottomTime {
                result.duration = bottom
                result.durationDoubt = .inferred
            }
            if result.startMinutes == nil, let out = entry.timeOut, let duration = result.duration {
                var minutes = out.minutes - Int(duration / 60)
                if out.halfOfDayUnknown, (1...5).contains(out.hour) { minutes += 12 * 60 }
                if minutes >= 0 {
                    result.startMinutes = minutes
                    result.startDoubt = .inferred
                }
            }
            if let duration = result.duration {
                if duration > PaperLogParser.unlikelyDuration { result.durationDoubt = .unlikely }
            } else {
                result.durationDoubt = .missing
            }
            return result
        }
    }
}
