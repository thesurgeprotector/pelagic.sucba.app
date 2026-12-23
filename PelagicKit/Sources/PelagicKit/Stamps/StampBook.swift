import Foundation

/// Works out every stamp from the logbook (Serge approved the list,
/// 2026-12-15; see docs/feature-plan.md). Pure: the same dives always give the
/// same stamps, on every platform.
///
/// Returns earned stamps first, oldest first (undated ones after the dated
/// ones), then the locked stamps in catalog order. Countries, list sites and
/// certifications only appear once earned; the rest show locked with progress.
///
/// Registry-list stamps (Top 100 and the others) are hidden for now (Serge,
/// 2026-12-15) until their own designs are made: `includeListStamps`.
public enum StampBook {
    public static let diveMilestones = [1, 10, 25, 50, 100, 250, 500, 1000]
    public static let depthMilestones: [(meters: Double, title: String)] = [(18, "Going Down"), (30, "Deep Blue"), (40, "Edge of the Blue")]
    public static let hourMilestones: [(hours: Double, title: String)] = [
        (10, "Ten Hours Wet"), (24, "Sunrise to Sunrise"), (50, "Fifty Hours Wet"), (100, "Hundred Hours Wet"), (168, "Seven Days Wet"),
    ]
    public static let countryMilestones: [(count: Int, title: String)] = [(5, "Tourist"), (10, "Explorer"), (25, "Adventurer")]
    public static let siteMilestones: [(count: Int, title: String)] = [(10, "Casual Diver"), (25, "Reef Roamer"), (50, "Ocean Explorer")]
    /// Each count stamp's own picture (Serge, 2026-12-15: every one unique).
    static let hourSymbols: [Double: String] = [10: "clock.fill", 24: "clock.arrow.circlepath", 50: "timer", 100: "stopwatch.fill", 168: "calendar.badge.clock"]
    static let countrySymbols: [Int: String] = [5: "suitcase.rolling.fill", 10: "map.fill", 25: "globe.americas.fill"]
    static let siteSymbols: [Int: String] = [10: "mappin.and.ellipse", 25: "fish.fill", 50: "location.north.line.fill"]
    public static let listMilestones = [5, 10, 25]
    public static let speciesMilestones = [1, 10, 50, 100, 250]
    /// Water this cold or colder (bottom temperature, else surface) earns Cold Blooded.
    public static let coldCelsius = 10.0
    /// Water this warm or warmer (surface temperature, else bottom) earns Bathwater.
    public static let warmCelsius = 29.0

    public static func stamps(
        dives: [DiveLog],
        certifications: [Certification] = [],
        registry: DiveSiteRegistry = .bundled,
        species database: SpeciesDatabase = .bundled,
        includeListStamps: Bool = false
    ) -> [Stamp] {
        let sorted = dives.sorted { $0.startTime < $1.startTime }
        var list: [Stamp] = []

        func first(_ test: (DiveLog) -> Bool) -> DiveLog? { sorted.first(where: test) }
        func once(_ id: String, _ title: String, _ requirement: StampRequirement, _ category: Stamp.Category, _ shape: Stamp.Shape, _ symbol: String, where test: (DiveLog) -> Bool) {
            let dive = first(test)
            list.append(Stamp(id: id, title: title, requirement: requirement, category: category, shape: shape, symbol: symbol,
                              isEarned: dive != nil, earnedOn: dive?.startTime, diveID: dive?.id))
        }
        /// The dive at which a running count first reaches `target`.
        func counting(_ id: String, _ title: String, _ requirement: StampRequirement, _ category: Stamp.Category, _ shape: Stamp.Shape, _ symbol: String, target: Int, matches: [DiveLog]) {
            let dive = matches.count >= target ? matches[target - 1] : nil
            list.append(Stamp(id: id, title: title, requirement: requirement, category: category, shape: shape, symbol: symbol,
                              isEarned: dive != nil, earnedOn: dive?.startTime, diveID: dive?.id,
                              progress: dive == nil ? StampProgress(current: Double(matches.count), target: Double(target)) : nil))
        }

        // Milestones: first dive, then 10, 25, 50, 100...
        for n in diveMilestones {
            counting("dives.\(n)", n == 1 ? "First Splash" : "Dive No. \(n)", .dives(n), .milestones, .circle,
                     "pelagic.tank", target: n, matches: sorted)
        }

        // Certifications (biggest) and specialties, from the profile's cards.
        for cert in certifications.sorted(by: { ($0.issuedOn ?? .distantFuture) < ($1.issuedOn ?? .distantFuture) }) {
            let specialty = cert.levelRank == 0
            let agency = cert.course.agency == .other ? cert.course.agencyName : cert.course.agency.shortName
            list.append(Stamp(id: "cert.\(cert.id.uuidString)", title: cert.course.displayName,
                              requirement: specialty ? .specialty(course: cert.course.displayName) : .certification(course: cert.course.displayName),
                              category: .certifications, size: specialty ? .medium : .large, shape: specialty ? .octagon : .rectangle,
                              symbol: specialty ? "seal" : "person.text.rectangle",
                              agency: agency.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }, isEarned: true, earnedOn: cert.issuedOn))
        }

        // Countries: an entry stamp for each, then counts.
        var countryFirst: [String: DiveLog] = [:]
        var countryOrder: [String] = []
        for dive in sorted {
            guard let code = dive.location.countryCode?.uppercased(), code.count == 2 else { continue }
            if countryFirst[code] == nil {
                countryFirst[code] = dive
                countryOrder.append(code)
            }
        }
        for code in countryOrder {
            let dive = countryFirst[code]!
            let name = Locale(identifier: "en_US").localizedString(forRegionCode: code) ?? code
            list.append(Stamp(id: "country.\(code)", title: name, requirement: .country(code: code), category: .countries,
                              size: .medium, shape: .oval, symbol: "globe", countryCode: code,
                              isEarned: true, earnedOn: dive.startTime, diveID: dive.id))
        }
        let countryDives = countryOrder.compactMap { countryFirst[$0] }
        for (count, title) in countryMilestones {
            counting("countries.\(count)", title, .countries(count), .places, .oval, countrySymbols[count] ?? "flag.2.crossed", target: count, matches: countryDives)
        }

        // Sites: distinct sites, by registry id or by name and country.
        var seenSites = Set<String>()
        var siteDives: [DiveLog] = []
        for dive in sorted {
            let name = DiveMediaMatching.fold(dive.location.siteName)
            let key = dive.location.siteID.map { "id:\($0.uuidString)" } ?? (name.isEmpty ? nil : "name:\(name)|\(dive.location.countryCode ?? "")")
            guard let key, seenSites.insert(key).inserted else { continue }
            siteDives.append(dive)
        }
        for (count, title) in siteMilestones {
            counting("sites.\(count)", title, .sites(count), .places, .oval, siteSymbols[count] ?? "mappin.and.ellipse", target: count, matches: siteDives)
        }

        // Curated list sites (Top 100 and the others): one stamp per site,
        // unique designs later (Serge, 2026-12-15); then list progress.
        var listSiteDives: [String: [DiveLog]] = [:]
        var stampedSites = Set<UUID>()
        for dive in sorted where includeListStamps {
            guard let id = dive.location.siteID, let site = registry.site(id: id), !site.lists.isEmpty else { continue }
            guard stampedSites.insert(id).inserted else { continue }
            list.append(Stamp(id: "site.\(id.uuidString)", title: site.name, requirement: .listSite(listID: site.lists[0]), category: .sites,
                              size: .medium, shape: .oval, symbol: "star.circle", countryCode: site.countryCode,
                              isEarned: true, earnedOn: dive.startTime, diveID: dive.id))
            for listID in site.lists { listSiteDives[listID, default: []].append(dive) }
        }
        for siteList in registry.lists where includeListStamps {
            for n in listMilestones {
                counting("list.\(siteList.id).\(n)", "\(siteList.shortTitle): \(n)", .listSites(listID: siteList.id, listTitle: siteList.shortTitle, count: n),
                         .sites, .oval, "list.star", target: n, matches: listSiteDives[siteList.id] ?? [])
            }
        }

        // Depth.
        for (meters, title) in depthMilestones {
            let dive = first { ($0.details.maxDepthMeters ?? 0) >= meters }
            let deepest = sorted.compactMap(\.details.maxDepthMeters).max() ?? 0
            list.append(Stamp(id: "depth.\(Int(meters))", title: title, requirement: .depth(meters: meters), category: .depth, shape: .octagon,
                              symbol: "arrow.down.to.line", isEarned: dive != nil, earnedOn: dive?.startTime, diveID: dive?.id,
                              progress: dive == nil ? StampProgress(current: deepest, target: meters) : nil))
        }

        // Time: an hour-long dive, then total hours underwater.
        once("time.hourDive", "Hour Glass", .diveMinutes(60), .time, .circle, "hourglass") { (duration(of: $0) ?? 0) >= 3600 }
        var runningHours = 0.0
        var hourDives: [Double: DiveLog] = [:]
        for dive in sorted {
            runningHours += (duration(of: dive) ?? 0) / 3600
            for (hours, _) in hourMilestones where hourDives[hours] == nil && runningHours >= hours { hourDives[hours] = dive }
        }
        for (hours, title) in hourMilestones {
            let dive = hourDives[hours]
            list.append(Stamp(id: "hours.\(Int(hours))", title: title, requirement: .hoursUnderwater(hours), category: .time, shape: .circle,
                              symbol: hourSymbols[hours] ?? "clock", isEarned: dive != nil, earnedOn: dive?.startTime, diveID: dive?.id,
                              progress: dive == nil ? StampProgress(current: runningHours, target: hours) : nil))
        }

        // Light (from the sun tags or ticked by hand).
        once("light.dawn", "First Light", .diveType(.dawn), .light, .circle, "sunrise") { $0.details.diveTypes.contains(.dawn) }
        once("light.night", "After Dark", .diveType(.night), .light, .circle, "moon.stars") { $0.details.diveTypes.contains(.night) }

        // Kinds of dive.
        once("type.wreck", "Shipwrecked", .diveType(.wreck), .diveTypes, .rectangle, "pelagic.wreck") { $0.details.diveTypes.contains(.wreck) }
        once("type.drift", "Along for the Ride", .diveType(.drift), .diveTypes, .rectangle, "wind") { $0.details.diveTypes.contains(.drift) }
        once("type.shore", "From the Beach", .diveType(.shore), .diveTypes, .rectangle, "beach.umbrella") { $0.details.diveTypes.contains(.shore) }
        once("type.boat", "Off the Back", .diveType(.boat), .diveTypes, .rectangle, "ferry.fill") { $0.details.diveTypes.contains(.boat) }
        once("type.cave", "Into the Overhead", .cave, .diveTypes, .rectangle, "pelagic.cave") {
            $0.details.diveTypes.contains(.cave) || $0.details.diveTypes.contains(.cavern)
        }
        once("type.altitude", "Thin Air", .diveType(.altitude), .diveTypes, .rectangle, "mountain.2.fill") { $0.details.diveTypes.contains(.altitude) }
        once("type.fresh", "Sweet Water", .freshWater, .diveTypes, .rectangle, "drop") { $0.environment.water == .fresh }

        // Water.
        once("water.cold", "Cold Blooded", .waterAtOrBelow(celsius: coldCelsius), .water, .octagon, "snowflake") {
            ($0.environment.bottomTemperatureCelsius ?? $0.environment.surfaceTemperatureCelsius).map { $0 <= coldCelsius } ?? false
        }
        once("water.warm", "Bathwater", .waterAtOrAbove(celsius: warmCelsius), .water, .octagon, "sun.max") {
            ($0.environment.surfaceTemperatureCelsius ?? $0.environment.bottomTemperatureCelsius).map { $0 >= warmCelsius } ?? false
        }
        once("water.current", "Against the Current", .strongCurrent, .water, .octagon, "water.waves") { $0.environment.current == .strong }

        // Gas.
        once("gas.nitrox", "Green Tank", .gas(.nitrox), .gas, .circle, "circle.hexagongrid") { $0.gas.tanks.contains { $0.mix.kind == .nitrox } }
        once("gas.trimix", "Mixed Bag", .gas(.trimix), .gas, .circle, "atom") { $0.gas.tanks.contains { $0.mix.kind == .trimix } }

        // Life: species on the life list, then a first for each animal group.
        let entries = LifeList.entries(from: sorted, database: database).sorted { $0.firstSeen < $1.firstSeen }
        let diveByID = Dictionary(sorted.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let entryDives = entries.compactMap { diveByID[$0.firstDiveID] }
        for n in speciesMilestones {
            counting("species.\(n)", n == 1 ? "First Sighting" : "Species No. \(n)", .species(n), .life, .circle, "binoculars",
                     target: n, matches: entryDives)
        }
        for category in database.categories where category.id != "other" {
            let entry = entries.first { database.profile(id: $0.speciesID)?.category == category.id }
            let dive = entry.flatMap { diveByID[$0.firstDiveID] }
            list.append(Stamp(id: "group.\(category.id)", title: category.name, requirement: .speciesGroup(categoryID: category.id, name: category.name),
                              category: .life, shape: .circle, symbol: category.systemImage,
                              isEarned: dive != nil, earnedOn: dive?.startTime, diveID: dive?.id))
        }

        // Streaks.
        let (threeDays, sevenDays, longestRun) = dayStreaks(sorted)
        for (days, dive, title) in [(3, threeDays, "Three in a Row"), (7, sevenDays, "Week Afloat")] {
            list.append(Stamp(id: "streak.\(days)", title: title, requirement: .daysInARow(days), category: .streaks, shape: .rectangle,
                              symbol: "calendar", isEarned: dive != nil, earnedOn: dive?.startTime, diveID: dive?.id,
                              progress: dive == nil ? StampProgress(current: Double(longestRun), target: Double(days)) : nil))
        }
        let (yearDive, bestMonths) = everyMonth(sorted)
        list.append(Stamp(id: "streak.everyMonth", title: "Twelve Months Wet", requirement: .everyMonthOfAYear, category: .streaks, shape: .rectangle,
                          symbol: "calendar.circle", isEarned: yearDive != nil, earnedOn: yearDive?.startTime, diveID: yearDive?.id,
                          progress: yearDive == nil ? StampProgress(current: Double(bestMonths), target: 12) : nil))

        // People.
        once("people.firstBuddy", "Two by Two", .firstBuddyDive, .people, .circle, "person.2") { dive in
            dive.people.buddies.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        }
        var buddyCounts: [String: Int] = [:]
        var trustedDive: DiveLog?
        for dive in sorted {
            for name in Set(dive.people.buddies.map(DiveMediaMatching.fold)) where !name.isEmpty {
                buddyCounts[name, default: 0] += 1
                if trustedDive == nil, buddyCounts[name] == 10 { trustedDive = dive }
            }
        }
        list.append(Stamp(id: "people.sameBuddy10", title: "Trusted Buddy", requirement: .divesWithSameBuddy(10), category: .people, shape: .circle,
                          symbol: "person.2.circle", isEarned: trustedDive != nil, earnedOn: trustedDive?.startTime, diveID: trustedDive?.id,
                          progress: trustedDive == nil ? StampProgress(current: Double(buddyCounts.values.max() ?? 0), target: 10) : nil))

        // Logbook care.
        counting("log.notes25", "Storyteller", .notes(25), .logbook, .rectangle, "text.quote", target: 25,
                 matches: sorted.filter { !$0.notes.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        counting("log.photos25", "Shutterbug", .photos(25), .logbook, .rectangle, "camera", target: 25,
                 matches: sorted.filter { !$0.photos.isEmpty })

        return ordered(list)
    }

    /// Earned first (dated, oldest first, then undated), then locked in catalog order.
    static func ordered(_ stamps: [Stamp]) -> [Stamp] {
        let earned = stamps.enumerated().filter { $0.element.isEarned }.sorted { a, b in
            switch (a.element.earnedOn, b.element.earnedOn) {
            case let (x?, y?) where x != y: return x < y
            case (nil, _?): return false
            case (_?, nil): return true
            default: return a.offset < b.offset
            }
        }.map(\.element)
        return earned + stamps.filter { !$0.isEarned }
    }

    static func duration(of dive: DiveLog) -> TimeInterval? {
        dive.details.durationSeconds ?? dive.details.bottomTimeSeconds
    }

    /// Days are calendar days where each dive happened (its own time zone).
    /// Returns the dives that first made a 3-day and a 7-day run, and the
    /// longest run in days.
    static func dayStreaks(_ sorted: [DiveLog]) -> (DiveLog?, DiveLog?, Int) {
        var firstOnDay: [Int: DiveLog] = [:]
        for dive in sorted {
            let day = dayNumber(dive)
            if firstOnDay[day] == nil { firstOnDay[day] = dive }
        }
        var three: DiveLog?
        var seven: DiveLog?
        var longest = 0
        var run = 0
        var previous: Int?
        for day in firstOnDay.keys.sorted() {
            run = (previous.map { day == $0 + 1 } ?? false) ? run + 1 : 1
            previous = day
            longest = max(longest, run)
            if run >= 3, three == nil { three = firstOnDay[day] }
            if run >= 7, seven == nil { seven = firstOnDay[day] }
        }
        return (three, seven, longest)
    }

    /// The dive that completed all twelve months of one calendar year, and
    /// the most months covered in any year.
    static func everyMonth(_ sorted: [DiveLog]) -> (DiveLog?, Int) {
        var months: [Int: Set<Int>] = [:]
        var done: DiveLog?
        for dive in sorted {
            let c = localCalendar(dive).dateComponents([.year, .month], from: dive.startTime)
            guard let year = c.year, let month = c.month else { continue }
            months[year, default: []].insert(month)
            if done == nil, months[year]?.count == 12 { done = dive }
        }
        return (done, months.values.map(\.count).max() ?? 0)
    }

    static func localCalendar(_ dive: DiveLog) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = dive.timeZone
        return calendar
    }

    /// Days since 1970-01-01 for the dive's local calendar date.
    static func dayNumber(_ dive: DiveLog) -> Int {
        let c = localCalendar(dive).dateComponents([.year, .month, .day], from: dive.startTime)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let date = utc.date(from: DateComponents(year: c.year, month: c.month, day: c.day)) ?? dive.startTime
        return Int((date.timeIntervalSince1970 / 86_400).rounded(.down))
    }
}
