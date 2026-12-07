import Foundation

/// Universal Dive Data Format (UDDF), the open XML format most dive
/// computers' desktop apps export, including Shearwater Cloud, MacDive and
/// Subsurface. UDDF values are SI: meters, kelvin, pascal, seconds, cubic
/// meters.
enum UDDFParser: DiveFileParser {
    static let format = ImportFormat.uddf

    static func canParse(_ data: Data, fileExtension: String) -> Bool {
        if fileExtension == "uddf" || fileExtension == "udcf" { return true }
        return DiveImport.head(data).contains("<uddf")
    }

    static func parse(_ data: Data, importedAt: Date) throws -> ImportResult {
        let root = try XElement.parse(data)
        guard root.name == "uddf" else { throw ImportError.unreadable("Not a UDDF file") }

        let mixes = Dictionary(root.descendants("mix").compactMap { mix -> (String, GasMix)? in
            guard let id = mix.attribute("id") else { return nil }
            let o2 = mix.number("o2").map(ImportParsing.fraction) ?? 0.21
            let he = mix.number("he").map(ImportParsing.fraction) ?? 0
            return (id, GasMix(oxygen: o2, helium: he))
        }, uniquingKeysWith: { first, _ in first })

        let sites = Dictionary(root.descendants("site").compactMap { site -> (String, DiveLocation)? in
            guard let id = site.attribute("id") else { return nil }
            var location = DiveLocation(siteName: site.string("name") ?? "")
            location.region = site.string("geography/location") ?? ""
            location.country = site.string("geography/address/country")
            location.stateOrRegion = site.string("geography/address/province")
            location.city = site.string("geography/address/city")
            if let lat = site.number("geography/latitude"), let lon = site.number("geography/longitude") {
                location.coordinate = Coordinate(latitude: lat, longitude: lon)
            }
            return (id, location)
        }, uniquingKeysWith: { first, _ in first })

        let people = Dictionary(root.descendants("buddy").compactMap { buddy -> (String, String)? in
            guard let id = buddy.attribute("id") else { return nil }
            let name = [buddy.string("personal/firstname"), buddy.string("personal/lastname")].compactMap { $0 }.joined(separator: " ")
            return name.isEmpty ? nil : (id, name)
        }, uniquingKeysWith: { first, _ in first })

        let computers = root.descendants("divecomputer").map { element -> (String?, DiveComputerInfo) in
            let info = DiveComputerInfo(
                vendor: element.string("manufacturer/name") ?? "",
                model: element.string("model") ?? element.string("name") ?? "",
                serialNumber: element.string("serialnumber")
            )
            return (element.attribute("id"), info)
        }

        let generator = root.string("generator/name")
        var warnings: [String] = []
        let dives = root.descendants("dive").compactMap { element -> DiveLog? in
            guard let dive = parseDive(element, mixes: mixes, sites: sites, people: people, computers: computers, importedAt: importedAt) else {
                warnings.append("Skipped a dive with no date.")
                return nil
            }
            return dive
        }
        if let generator { warnings.insert("Exported by \(generator).", at: 0) }
        return ImportResult(format: format, dives: dives, warnings: warnings)
    }

    private static func parseDive(
        _ element: XElement,
        mixes: [String: GasMix],
        sites: [String: DiveLocation],
        people: [String: String],
        computers: [(String?, DiveComputerInfo)],
        importedAt: Date
    ) -> DiveLog? {
        let before = element.child("informationbeforedive")
        let after = element.child("informationafterdive")
        guard let dateString = before?.string("datetime") ?? element.string("datetime"),
              let when = ImportParsing.localDate(dateString) else { return nil }

        var dive = DiveLog(startTime: when.date, timeZoneIdentifier: when.timeZoneIdentifier)
        if let number = before?.number("divenumber") { dive.manualNumber = Int(number) }

        // Links: site, buddies, computer.
        let linkElements = (before?.children("link") ?? []) + element.children("link")
            + (before?.child("equipmentused")?.children("link") ?? [])
            + (after?.child("equipmentused")?.children("link") ?? [])
        let links = linkElements.compactMap { $0.attribute("ref") }
        for ref in links {
            if let site = sites[ref] { dive.location = site }
            if let buddy = people[ref] { dive.people.buddies.append(buddy) }
        }
        let computer = computers.first { id, _ in id.map(links.contains) ?? false }?.1

        if let kelvin = before?.number("airtemperature") { dive.environment.airTemperatureCelsius = kelvin - 273.15 }
        if let interval = before?.number("surfaceintervalbeforedive/passedtime") { dive.details.surfaceIntervalOverrideSeconds = interval }
        if let lead = before?.number("equipmentused/leadquantity") { dive.gear.weightKilograms = lead }

        // Tanks, in file order; samples refer to them by id, or (Shearwater)
        // by "T1", "T2"… in file order. Exporters list empty slots for every
        // tank the computer could track, so tanks with no data are dropped
        // once the samples are read.
        let tankElements = element.children("tankdata") + (before?.children("tankdata") ?? [])
        var tankIndexByID: [String: Int] = [:]
        var tanks: [TankUse] = tankElements.enumerated().map { index, tank in
            if let id = tank.attribute("id") { tankIndexByID[id] = index }
            let mixRef = tank.children("link").compactMap { $0.attribute("ref") }.first { mixes[$0] != nil }
            var spec = TankSpec()
            if let volume = tank.number("tankvolume"), volume > 0 {
                // Spec says m³; some exporters write liters.
                spec.waterCapacityLiters = volume < 1 ? volume * 1000 : volume
            }
            if let preset = TankPreset.matching(spec) { spec = preset.spec }
            return TankUse(
                tank: spec,
                mix: mixRef.flatMap { mixes[$0] } ?? .air,
                startPressureBar: tank.number("tankpressurebegin").flatMap(Self.plausibleBar),
                endPressureBar: tank.number("tankpressureend").flatMap(Self.plausibleBar)
            )
        }
        let linkedMix = Set(tankElements.indices.filter { index in
            tankElements[index].children("link").contains { $0.attribute("ref").map { mixes[$0] != nil } ?? false }
        })
        func tankIndex(_ ref: String?) -> Int {
            guard let ref else { return 0 }
            if let index = tankIndexByID[ref] { return index }
            if ref.hasPrefix("T"), let number = Int(ref.dropFirst()), number >= 1 { return number - 1 }
            return 0
        }

        // Profile.
        var samples: [DiveSample] = element.descendants("waypoint").compactMap { point in
            guard let time = point.number("divetime"), let depth = point.number("depth") else { return nil }
            var sample = DiveSample(timeSeconds: time, depthMeters: depth)
            sample.temperatureCelsius = point.number("temperature").map { $0 - 273.15 }
            for pressure in point.children("tankpressure") {
                guard let pascal = pressure.value.flatMap(XElement.parseNumber),
                      let bar = Self.plausibleBar(pascal) else { continue }
                sample.tankPressuresBar[tankIndex(pressure.attribute("ref"))] = bar
            }
            sample.heartRateBPM = point.number("heartrate").flatMap { $0 > 0 ? $0 : nil }
            // ppO2: bar in practice (Shearwater writes 0.29); Pa per the spec.
            if let po2 = point.number("measuredpo2") ?? point.number("calculatedpo2"), po2 > 0 {
                sample.ppo2Bar = po2 > 100 ? po2 / 100_000 : po2
            }
            sample.ndlSeconds = point.number("nodecotime")
            if let stop = point.child("decostop"), stop.attribute("kind") != "safety",
               let depth = stop.attribute("decodepth").flatMap(XElement.parseNumber), depth > 0 {
                sample.decoStopDepthMeters = depth
                sample.decoStopSeconds = stop.attribute("duration").flatMap(XElement.parseNumber)
            }
            // Resolved to a tank below, once empty tanks are dropped.
            if let ref = point.child("switchmix")?.attribute("ref"), mixes[ref] != nil {
                sample.events.append(.other("switchmix:\(ref)"))
            }
            return sample
        }

        // Keep tanks that have data; renumber what the samples point to.
        let sampled = Set(samples.flatMap(\.tankPressuresBar.keys))
        if let highest = sampled.max(), highest >= tanks.count {
            // Readings for tanks the file never described.
            let mix = mixes.count == 1 ? mixes.values.first! : .air
            tanks += Array(repeating: TankUse(mix: mix), count: highest + 1 - tanks.count)
        }
        let kept = tanks.indices.filter { index in
            let tank = tanks[index]
            return tank.startPressureBar != nil || tank.endPressureBar != nil
                || tank.tank.waterCapacityLiters != nil || linkedMix.contains(index) || sampled.contains(index)
        }
        let newIndex = Dictionary(uniqueKeysWithValues: kept.enumerated().map { ($1, $0) })
        tanks = kept.map { tanks[$0] }
        for i in samples.indices {
            var renumbered: [Int: Double] = [:]
            for (old, bar) in samples[i].tankPressuresBar {
                if let new = newIndex[old] { renumbered[new] = bar }
            }
            samples[i].tankPressuresBar = renumbered
        }
        if tanks.isEmpty, mixes.count == 1, let mix = mixes.values.first {
            tanks = [TankUse(mix: mix)]
        }
        // Gas switches, now that tank numbers are final.
        for i in samples.indices {
            samples[i].events = samples[i].events.compactMap { event in
                guard case .other(let text) = event, text.hasPrefix("switchmix:") else { return event }
                let ref = String(text.dropFirst("switchmix:".count))
                guard let mix = mixes[ref], let index = tanks.firstIndex(where: { $0.mix == mix }) else { return nil }
                return .gasSwitch(tankIndex: index)
            }
        }
        dive.gas.tanks = tanks
        dive.samples = samples

        // Summary.
        if let after {
            dive.details.maxDepthMeters = after.number("greatestdepth")
            dive.details.averageDepthMeters = after.number("averagedepth")
            dive.details.durationSeconds = after.number("diveduration")
            dive.environment.bottomTemperatureCelsius = after.number("lowesttemperature").map { $0 - 273.15 }
            dive.environment.visibilityMeters = after.number("visibility")
            let paragraphs = after.child("notes")?.children("para").compactMap(\.value) ?? []
            dive.notes.text = ImportParsing.cleanNotes(paragraphs.isEmpty ? (after.string("notes") ?? "") : paragraphs.joined(separator: "\n"))
            // UDDF ratings run 1...10.
            if let rating = after.number("rating/ratingvalue") {
                dive.notes = DiveNotes(text: dive.notes.text, rating: Int((rating / 2).rounded()), tags: dive.notes.tags)
            }
        }
        ImportParsing.completeFromSamples(&dive)

        dive.source = .file(FileImportInfo(format: .uddf, sourceDiveID: element.attribute("id"), importedAt: importedAt, computer: computer))
        if let computer { dive.gear.computer = [computer.vendor, computer.model].filter { !$0.isEmpty }.joined(separator: " ") }
        return dive
    }

    /// Tank pressure in bar from pascal, or nil for 0 and for impossible
    /// readings. Shearwater writes about 562 bar for a transmitter that
    /// isn't paired.
    static func plausibleBar(_ pascal: Double) -> Double? {
        let bar = pascal / 100_000
        return bar > 0 && bar <= maximumTankPressureBar ? bar : nil
    }

    /// Higher than any scuba cylinder's working pressure (300 bar), with room
    /// for an overfill.
    static let maximumTankPressureBar = 400.0
}
