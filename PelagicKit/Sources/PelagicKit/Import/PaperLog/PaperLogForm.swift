import Foundation

/// What one dive's part of a page says, before units, dates and gaps are
/// settled (`PaperLogParser` does that with the whole scan in view).
struct PaperLogEntry {
    var number: Int?
    var date: PaperLogValues.PaperDate?
    var timeIn: PaperLogValues.Clock?
    var timeOut: PaperLogValues.Clock?
    var duration: TimeInterval?
    var bottomTime: TimeInterval?
    var surfaceInterval: TimeInterval?
    var maxDepth: PaperLogValues.Measure<PaperLogValues.LengthUnit>?
    var averageDepth: PaperLogValues.Measure<PaperLogValues.LengthUnit>?
    var visibility: PaperLogValues.Measure<PaperLogValues.LengthUnit>?
    var startPressure: PaperLogValues.Measure<PaperLogValues.PressureUnit>?
    var endPressure: PaperLogValues.Measure<PaperLogValues.PressureUnit>?
    var waterTemperature: PaperLogValues.Measure<PaperLogValues.TemperatureUnit>?
    var surfaceTemperature: PaperLogValues.Measure<PaperLogValues.TemperatureUnit>?
    var airTemperature: PaperLogValues.Measure<PaperLogValues.TemperatureUnit>?
    var weight: PaperLogValues.Measure<PaperLogValues.WeightUnit>?
    var gas: GasMix?
    var site: String?
    var location: String?
    var country: String?
    var guide: String?
    var buddies: [String] = []
    var notes: [String] = []

    var page = 0
    var unclear: Set<PaperLogDraft.Field> = []
    var inferred: Set<PaperLogDraft.Field> = []
    var leftover: [String] = []

    /// Below this the reader is guessing (handwriting often reads at 0.3).
    static let sureConfidence = 0.5

    /// Something only a dive would have; a cover or a photo page has none.
    var isDive: Bool {
        let measures = [maxDepth != nil, duration != nil || bottomTime != nil || (timeIn != nil && timeOut != nil), startPressure != nil && endPressure != nil]
        return measures.contains(true) || (date != nil && (site != nil || location != nil || number != nil || timeIn != nil))
    }

    /// Keeps a value unless the page already gave one. Returns whether it was kept.
    @discardableResult
    mutating func take(_ value: PaperLogValue, confidence: Double, inferred isInferred: Bool = false) -> Bool {
        func keep<T>(_ path: WritableKeyPath<PaperLogEntry, T?>, _ new: T, _ field: PaperLogDraft.Field?) -> Bool {
            guard self[keyPath: path] == nil else { return false }
            self[keyPath: path] = new
            if let field {
                if confidence < Self.sureConfidence { unclear.insert(field) }
                if isInferred { inferred.insert(field) }
            }
            return true
        }
        switch value {
        case .number(let n): return keep(\.number, n, nil)
        case .date(let d): return keep(\.date, d, .date)
        case .timeIn(let c): return keep(\.timeIn, c, .time)
        case .timeOut(let c): return keep(\.timeOut, c, timeIn == nil ? .time : .duration)
        case .duration(let s): return keep(\.duration, s, .duration)
        case .bottomTime(let s): return keep(\.bottomTime, s, .duration)
        case .surfaceInterval(let s): return keep(\.surfaceInterval, s, .surfaceInterval)
        case .maxDepth(let m): return keep(\.maxDepth, m, .maxDepth)
        case .averageDepth(let m): return keep(\.averageDepth, m, .averageDepth)
        case .visibility(let m): return keep(\.visibility, m, .visibility)
        case .startPressure(let m): return keep(\.startPressure, m, .startPressure)
        case .endPressure(let m): return keep(\.endPressure, m, .endPressure)
        case .waterTemperature(let m): return keep(\.waterTemperature, m, .waterTemperature)
        case .surfaceTemperature(let m): return keep(\.surfaceTemperature, m, .surfaceTemperature)
        case .airTemperature(let m): return keep(\.airTemperature, m, .airTemperature)
        case .weight(let m): return keep(\.weight, m, .weight)
        case .gas(let g): return keep(\.gas, g, .gas)
        case .site(let s): return keep(\.site, s, .site)
        case .location(let s): return keep(\.location, s, .site)
        case .country(let s): return keep(\.country, s, .site)
        case .guide(let s): return keep(\.guide, s, .guide)
        case .buddies(let names):
            guard buddies.isEmpty else { return false }
            buddies = names
            if confidence < Self.sureConfidence { unclear.insert(.buddies) }
            return true
        case .notes(let s):
            notes.append(s)
            if confidence < Self.sureConfidence { unclear.insert(.notes) }
            return true
        case .ignored: return true
        }
    }
}

/// Reads one page: finds the labels, works out which value belongs to which
/// label, and splits pages that hold several dives.
///
/// Rules (the spec other platforms follow):
/// - Pages are read by position. A value sits to the right of its label, or
///   below it, or (last choice) above it, and must be the right kind of value.
/// - A header row with two or more rows of values under it is a table, one
///   dive per row. A row whose date can't be read still counts. A name that
///   runs under the next heading is put back in its own column.
/// - When the "Date" (or "Dive No.") label repeats, each repeat is a dive,
///   and the page is cut at the same distance the labels repeat.
/// - Without labels, each written date starts a dive, and values are told
///   apart by their units only.
enum PaperLogForm {
    static func entries(on page: PaperPage, currentYear: Int) -> [PaperLogEntry] {
        let texts = page.texts.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }.map { item in
            var item = item
            item.text = PaperLogValues.bestReading(item.text, alternatives: item.alternatives, currentYear: currentYear)
            return item
        }
        var hits: [PaperLogLabelHit] = []
        var free: [PaperText] = []
        for item in texts {
            let (before, found) = PaperLogLabelHit.find(in: item, currentYear: currentYear)
            hits += found
            if found.isEmpty {
                free.append(item)
            } else if before.contains(where: \.isNumber) || PaperLogValues.words(before).map({ $0.count > 6 }) == true {
                var rest = item
                rest.text = before
                rest.width = item.width * Double(before.count) / Double(max(1, item.text.count))
                free.append(rest)
            }
        }
        if let rows = table(hits: hits, free: free, currentYear: currentYear) { return rows }
        return split(hits: hits, free: free, currentYear: currentYear)
            .map { read(hits: $0.hits, free: $0.free, aspect: page.aspect, currentYear: currentYear) }
    }

    // MARK: Several dives on a page

    private typealias Part = (hits: [PaperLogLabelHit], free: [PaperText])

    private static func split(hits: [PaperLogLabelHit], free: [PaperText], currentYear: Int) -> [Part] {
        let dates = hits.filter { $0.label == .date }.map(\.box)
        let numbers = hits.filter { $0.label == .number && ($0.isFormal || !$0.inline.isEmpty) }.map(\.box)
        let anchors = dates.count >= numbers.count ? dates : numbers
        if anchors.count > 1 { return cut(hits: hits, free: free, anchors: anchors, others: hits.map(\.box)) }
        guard dates.isEmpty else { return [(hits, free)] }
        // Nothing but handwriting: every full date starts a dive.
        let written = free.filter { PaperLogValues.date($0.text, labelled: false, currentYear: currentYear) != nil }
        guard written.count > 1 else { return [(hits, free)] }
        return cut(hits: hits, free: free, anchors: written, others: written)
    }

    /// Cuts the page into columns and rows of dives. Printed forms repeat at
    /// a fixed distance, so every cut keeps the first form's margin above
    /// (and to the left of) its anchor.
    private static func cut(hits: [PaperLogLabelHit], free: [PaperText], anchors: [PaperText], others: [PaperText]) -> [Part] {
        var columns: [[PaperText]] = []
        for anchor in anchors.sorted(by: { $0.x < $1.x }) {
            if let last = columns.last?.last, anchor.x - last.x < 0.25 { columns[columns.count - 1].append(anchor) } else { columns.append([anchor]) }
        }
        let left = others.map(\.x).min() ?? 0
        let firstX = columns.first?.map(\.x).min() ?? 0
        let columnStarts = columns.map { max(0, ($0.map(\.x).min() ?? 0) - (firstX - left) - 0.02) }
        func column(_ box: PaperText) -> Int { max(0, columnStarts.lastIndex { box.x >= $0 } ?? 0) }

        var parts: [Part] = []
        for (c, columnAnchors) in columns.enumerated() {
            let rows = columnAnchors.sorted { $0.y < $1.y }
            let top = others.filter { column($0) == c }.map(\.y).min() ?? 0
            let margin = rows[0].y - top
            let starts = rows.map { $0.y - margin - $0.height * 0.6 }
            func row(_ box: PaperText) -> Int { max(0, starts.lastIndex { box.midY >= $0 } ?? 0) }
            for r in rows.indices {
                parts.append((hits.filter { column($0.box) == c && row($0.box) == r }, free.filter { column($0) == c && row($0) == r }))
            }
        }
        return parts
    }

    // MARK: Tables

    /// One dive per row under a header row, or nil when the page isn't a table.
    private static func table(hits: [PaperLogLabelHit], free: [PaperText], currentYear: Int) -> [PaperLogEntry]? {
        guard let date = hits.first(where: { $0.label == .date && $0.inline.isEmpty }) else { return nil }
        let header = hits.filter { $0.inline.isEmpty && abs($0.box.midY - date.box.midY) < date.box.height * 1.2 }.sorted { $0.box.x < $1.box.x }
        guard header.count >= 4, let position = header.firstIndex(where: { $0.label == .date }) else { return nil }
        // Column edges: halfway between one heading's end and the next one's start.
        let edges = zip(header, header.dropFirst()).map { ($0.box.right + $1.box.x) / 2 }

        // Every word goes to the column it is in: readers often join cells.
        struct Cell { var text: PaperText; var column: Int }
        /// A long name can reach under the next heading. When the number there
        /// can't be read because of it ("East 31" as a depth), the words that
        /// ran on from the name go back to it.
        func returningSpill(_ words: [Cell]) -> [Cell] {
            var words = words
            for c in header.indices.dropFirst() where !header[c].label.takesWords && header[c - 1].label.takesWords {
                guard let first = words.firstIndex(where: { $0.column == c }), first > 0, words[first - 1].column == c - 1 else { continue }
                let text = words.filter { $0.column == c }.map(\.text.text).joined(separator: " ")
                guard header[c].label.values(in: text, hint: header[c].hint, currentYear: currentYear) == nil else { continue }
                for i in words.indices[first...].prefix(while: { words[$0].column == c && words[$0].text.text.allSatisfy(\.isLetter) }) {
                    words[i].column = c - 1
                }
            }
            return words
        }
        let below = date.box.bottom - date.box.height * 0.2
        let cells = (free + hits.filter { !$0.inline.isEmpty }.map(\.box)).filter { $0.midY > below }.flatMap { item -> [Cell] in
            let unit = item.width / Double(max(1, item.text.count))
            var offset = 0
            let words = item.text.split(separator: " ", omittingEmptySubsequences: false).compactMap { word -> Cell? in
                defer { offset += word.count + 1 }
                guard !word.isEmpty else { return nil }
                var box = item
                box.text = String(word)
                box.x = item.x + Double(offset) * unit
                box.width = Double(word.count) * unit
                return Cell(text: box, column: edges.firstIndex { box.midX < $0 } ?? header.count - 1)
            }
            return returningSpill(words)
        }
        func joined(_ cells: [Cell]) -> String { cells.sorted { $0.text.x < $1.text.x }.map(\.text.text).joined(separator: " ") }

        // A row starts at each line with a date in the date column, or with
        // two or more numbers where they belong (its date may be unreadable).
        // Other lines carry on the row above.
        func isDated(_ line: [Cell]) -> Bool {
            PaperLogValues.date(joined(line.filter { $0.column == position }), labelled: true, currentYear: currentYear) != nil
        }
        func numbers(in line: [Cell]) -> Int {
            header.indices.count { c in
                let text = joined(line.filter { $0.column == c })
                return !header[c].label.takesWords && !text.isEmpty && header[c].label.values(in: text, hint: header[c].hint, currentYear: currentYear) != nil
            }
        }
        var lines: [[Cell]] = []
        for cell in cells.sorted(by: { $0.text.midY < $1.text.midY }) {
            if let y = lines.last?.first?.text.midY, cell.text.midY - y < cell.text.height * 0.6 { lines[lines.count - 1].append(cell) } else { lines.append([cell]) }
        }
        var rows: [[[Cell]]] = []
        for line in lines {
            if isDated(line) || numbers(in: line) >= 2 { rows.append([line]) } else if !rows.isEmpty { rows[rows.count - 1].append(line) }
        }
        guard rows.count >= 2, rows.contains(where: { $0.contains(where: isDated) }) else { return nil }

        return rows.map { row in
            var entry = PaperLogEntry()
            for (c, heading) in header.enumerated() {
                let inColumn = row.map { $0.filter { $0.column == c } }.filter { !$0.isEmpty }
                guard !inColumn.isEmpty else { continue }
                let text = inColumn.map(joined).joined(separator: " ")
                let confidence = inColumn.joined().map(\.text.confidence).min() ?? 1
                if let values = heading.label.values(in: text, hint: heading.hint, currentYear: currentYear) {
                    values.forEach { entry.take($0, confidence: confidence) }
                } else if let words = PaperLogValues.words(text) {
                    entry.leftover.append(words)
                }
            }
            return entry
        }
    }

    // MARK: One dive

    private static func read(hits: [PaperLogLabelHit], free: [PaperText], aspect: Double, currentYear: Int) -> PaperLogEntry {
        var entry = PaperLogEntry()
        var free = free
        takeNotes(hits: hits, free: &free, into: &entry)

        var waiting: [PaperLogLabelHit] = []
        for hit in hits where hit.label != .notes {
            if hit.inline.isEmpty {
                waiting.append(hit)
            } else if let values = hit.label.values(in: hit.inline, hint: hit.hint, currentYear: currentYear) {
                values.forEach { entry.take($0, confidence: hit.box.confidence) }
            } else if let words = PaperLogValues.words(hit.inline) {
                entry.leftover.append("\(hit.box.text): \(words)")
            }
        }

        // Pair the closest label and value first.
        var pairs: [(hit: Int, item: Int, cost: Double)] = []
        for (h, hit) in waiting.enumerated() {
            for (i, item) in free.enumerated() {
                guard let cost = distance(from: hit.box, to: item, labels: hits.map(\.box), aspect: aspect),
                      hit.label.values(in: item.text, hint: hit.hint, currentYear: currentYear) != nil else { continue }
                pairs.append((h, i, cost))
            }
        }
        var usedHits: Set<Int> = [], usedItems: Set<Int> = []
        for pair in pairs.sorted(by: { $0.cost < $1.cost }) where !usedHits.contains(pair.hit) && !usedItems.contains(pair.item) {
            usedHits.insert(pair.hit)
            usedItems.insert(pair.item)
            let hit = waiting[pair.hit]
            var item = free[pair.item]
            if hit.label.takesWords {
                // A name read as separate words.
                while let next = free.indices.first(where: { !usedItems.contains($0) && follows(free[$0], item, labels: hits.map(\.box), aspect: aspect) }) {
                    usedItems.insert(next)
                    item.text += " " + free[next].text
                    item.width = free[next].right - item.x
                    item.confidence = min(item.confidence, free[next].confidence)
                }
            }
            hit.label.values(in: item.text, hint: hit.hint, currentYear: currentYear)?.forEach { entry.take($0, confidence: item.confidence) }
        }

        let hasSiteLabel = hits.contains { [.site, .location].contains($0.label) }
        for (i, item) in free.enumerated().sorted(by: { ($0.element.y, $0.element.x) < ($1.element.y, $1.element.x) }) where !usedItems.contains(i) {
            takeUnlabelled(item, guessSite: !hasSiteLabel, into: &entry, currentYear: currentYear)
        }
        return entry
    }

    /// Notes run from their label down to the next label.
    private static func takeNotes(hits: [PaperLogLabelHit], free: inout [PaperText], into entry: inout PaperLogEntry) {
        for hit in hits.filter({ $0.label == .notes }).sorted(by: { $0.box.y < $1.box.y }) {
            let box = hit.box
            if let words = PaperLogValues.words(hit.inline) { entry.take(.notes(words), confidence: box.confidence) }
            let others = hits.map(\.box).filter { $0 != box }
            let rightEdge = others.filter { $0.x > box.right && abs($0.midY - box.midY) < box.height }.map(\.x).min() ?? 1.1
            let end = others.filter { $0.midY > box.bottom && $0.x < rightEdge && $0.right > box.x - 0.02 }.map(\.y).min() ?? 1.1
            func belongs(_ item: PaperText) -> Bool {
                item.midY > box.y - box.height * 0.3 && item.midY < end && item.midX > box.x - 0.02 && item.x < rightEdge
                    && (item.midY > box.bottom || item.x >= box.right - 0.01)
            }
            var lines: [[PaperText]] = []
            for item in free.filter(belongs).sorted(by: { $0.midY < $1.midY }) {
                if let y = lines.last?.first?.midY, item.midY - y < item.height * 0.5 { lines[lines.count - 1].append(item) } else { lines.append([item]) }
            }
            for line in lines {
                let text = line.sorted { $0.x < $1.x }.map(\.text).joined(separator: " ")
                if let words = PaperLogValues.words(text) { entry.take(.notes(words), confidence: line.map(\.confidence).min() ?? 1) }
            }
            free.removeAll(where: belongs)
        }
    }

    /// How far a value is from a label, in label heights, or nil when it
    /// can't belong to it. Right is best, then below, then above.
    private static func distance(from label: PaperText, to item: PaperText, labels: [PaperText], aspect: Double) -> Double? {
        let h = max(label.height, 0.004)
        let others = labels.filter { $0 != label }
        let sharedHeight = min(label.bottom, item.bottom) - max(label.y, item.y)
        if sharedHeight >= 0.4 * min(label.height, item.height), item.midX > label.right {
            let gap = max(0, item.x - label.right) * aspect / h
            let blocked = others.contains { abs($0.midY - label.midY) < h && $0.midX > label.right && $0.midX < item.midX }
            if gap <= 16, !blocked { return gap }
        }
        // The value's box runs to the next label on the row.
        let boxEnd = others.filter { abs($0.midY - label.midY) < h && $0.x > label.right }.map(\.x).min() ?? label.right + 0.15
        let isInBox = item.right > label.x - 0.01 && item.x < max(label.right, boxEnd - 0.005) && item.midX < boxEnd
        guard isInBox else { return nil }
        let sideways = abs(item.midX - label.midX) * aspect / h * 0.2
        func blocked(_ from: Double, _ to: Double) -> Bool {
            others.contains { $0.midY > from && $0.midY < to && $0.right > min(label.x, item.x) && $0.x < max(label.right, item.right) }
        }
        let below = (item.y - label.bottom) / h
        if item.midY > label.bottom, below <= 3, !blocked(label.bottom, item.midY) { return 2 + max(0, below) + sideways }
        let above = (label.y - item.bottom) / h
        if item.midY < label.y, above <= 1.5, !blocked(item.midY, label.y) { return 8 + max(0, above) + sideways }
        return nil
    }

    private static func follows(_ next: PaperText, _ item: PaperText, labels: [PaperText], aspect: Double) -> Bool {
        guard abs(next.midY - item.midY) < 0.5 * max(item.height, next.height), next.x >= item.right - 0.01 else { return false }
        return (next.x - item.right) * aspect <= 1.5 * item.height && !labels.contains { abs($0.midY - item.midY) < item.height && $0.midX > item.right && $0.midX < next.midX }
    }

    /// Printed headings that say nothing about a dive.
    private static let titles: Set<String> = ["dive log", "divelog", "dive logbook", "logbook", "log book", "dive record", "dive details", "conditions"]

    /// A value with no label next to it, told by its unit ("18 m", "45 min").
    private static func takeUnlabelled(_ item: PaperText, guessSite: Bool, into entry: inout PaperLogEntry, currentYear: Int) {
        typealias V = PaperLogValues
        var rest = V.repairDigits(item.text)
        var found = false
        func cut(_ range: Range<String.Index>) { rest.replaceSubrange(range, with: " "); found = true }

        let hadDate = entry.date != nil
        if !hadDate, let date = V.date(rest, labelled: false, currentYear: currentYear) {
            rest = date.text
            entry.take(.date(date.date), confidence: item.confidence)
            cut(date.range)
        }
        func take(_ pattern: String, _ values: (String) -> [PaperLogValue]?) {
            guard let m = V.match(pattern, in: rest), let text = m.groups[0], let values = values(text) else { return }
            let kept = values.map { entry.take($0, confidence: item.confidence, inferred: true) }
            if kept.contains(true) { cut(m.range) }
        }
        take(#"(?:#|\bdive\s*(?:no\.?|#)?)\s*\d{1,5}(?![\d.,:]|\s*(?:m|ft|min))"#) { text in Int(text.filter(\.isNumber)).map { [.number($0)] } }
        take(#"\d{1,2}[:.h]\d{2}\s*(?:[ap]m)?\s*(?:-|–|—|to|→)\s*\d{1,2}[:.h]\d{2}\s*(?:[ap]m)?"#) { V.clockPair($0).map { [.timeIn($0.from), .timeOut($0.to)] } }
        take(#"\b\d[\d,.]{1,4}\s*(?:bar|psi)?\s*(?:-|–|—|/|→|>|to)+\s*\d[\d,.]{1,4}\s*(?:bar|psi)\b"#) { PaperLogLabel.pressures.values(in: $0, currentYear: currentYear) }
        take(#"\b\d{1,2}(?::\d{2}\s*(?:[ap]\.?m\b)?|\s*[ap]m\b)"#) { V.clock($0).map { [.timeIn($0)] } }
        take(#"\b\d{1,3}\s*min(?:ute)?s?\b"#) { V.duration($0).map { [.duration($0)] } }
        take(#"\b\d{1,3}(?:[.,]\d)?\s*(?:m|mtrs?|met(?:er|re)s?|ft|feet)\b"#) { V.length($0).map { [.maxDepth($0)] } }
        take(#"\b\d{1,3}\s*(?:[°º]\s*[CF]?\b|[°º]|[CF]\b)"#) { V.temperature($0).map { [.waterTemperature($0)] } }
        take(#"\b\d{1,2}(?:[.,]\d)?\s*(?:kgs?|lbs?)\b"#) { V.weight($0).map { [.weight($0)] } }
        take(#"\b(?:ean\s?x?|nitrox)\s*\d{2}\b|\b\d{2}\s*%"#) { V.gas($0, labelled: false).map { [.gas($0)] } }

        guard let words = V.words(rest), words.contains(where: \.isLetter) || !found else { return }
        if found, !hadDate, entry.date != nil, guessSite, entry.site == nil, words.count > 2 {
            entry.take(.site(words), confidence: item.confidence, inferred: true)
        } else if !PaperLogLabelHit.unitWords.contains(words.lowercased()), !titles.contains(words.lowercased()) {
            entry.leftover.append(words)
        }
    }
}
