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

        // Tanks, in file order; samples refer to them by id.
        let tankElements = element.children("tankdata") + (before?.children("tankdata") ?? [])
        var tankIndexByID: [String: Int] = [:]
        dive.gas.tanks = tankElements.enumerated().map { index, tank in
            if let id = tank.attribute("id") { tankIndexByID[id] = index }
            let mixRef = tank.children("link").compactMap { $0.attribute("ref") }.first { mixes[$0] != nil }
            var spec = TankSpec()
            if let volume = tank.number("tankvolume") {
                // Spec says m³; some exporters write liters.
                spec.waterCapacityLiters = volume < 1 ? volume * 1000 : volume
            }
            if let preset = TankPreset.matching(spec) { spec = preset.spec }
            return TankUse(
                tank: spec,
                mix: mixRef.flatMap { mixes[$0] } ?? .air,
                startPressureBar: tank.number("tankpressurebegin").map { $0 / 100_000 },
                endPressureBar: tank.number("tankpressureend").map { $0 / 100_000 }
            )
        }
        if dive.gas.tanks.isEmpty, let mix = mixes.values.first, mixes.count == 1 {
            dive.gas.tanks = [TankUse(mix: mix)]
        }

        // Profile.
        dive.samples = element.descendants("waypoint").compactMap { point in
            guard let time = point.number("divetime"), let depth = point.number("depth") else { return nil }
            var sample = DiveSample(timeSeconds: time, depthMeters: depth)
            sample.temperatureCelsius = point.number("temperature").map { $0 - 273.15 }
            for pressure in point.children("tankpressure") {
                guard let pascal = pressure.value.flatMap(XElement.parseNumber) else { continue }
                let index = pressure.attribute("ref").flatMap { tankIndexByID[$0] } ?? 0
                sample.tankPressuresBar[index] = pascal / 100_000
            }
            if let ref = point.child("switchmix")?.attribute("ref"), let mix = mixes[ref],
               let index = dive.gas.tanks.firstIndex(where: { $0.mix == mix }) {
                sample.events.append(.gasSwitch(tankIndex: index))
            }
            return sample
        }

        // Summary.
        if let after {
            dive.details.maxDepthMeters = after.number("greatestdepth")
            dive.details.averageDepthMeters = after.number("averagedepth")
            dive.details.durationSeconds = after.number("diveduration")
            dive.environment.bottomTemperatureCelsius = after.number("lowesttemperature").map { $0 - 273.15 }
            dive.environment.visibilityMeters = after.number("visibility")
            let paragraphs = after.child("notes")?.children("para").compactMap(\.value) ?? []
            dive.notes.text = paragraphs.isEmpty ? (after.string("notes") ?? "") : paragraphs.joined(separator: "\n")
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
}
