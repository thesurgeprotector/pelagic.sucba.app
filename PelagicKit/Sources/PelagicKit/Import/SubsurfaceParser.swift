import Foundation

/// Subsurface's own XML log (.ssrf / .xml). Values carry their unit in the
/// text, e.g. "24.3 m", "207.0 bar", "26.0 C", "45:30 min", "32.0%".
enum SubsurfaceParser: DiveFileParser {
    static let format = ImportFormat.subsurface

    static func canParse(_ data: Data, fileExtension: String) -> Bool {
        if fileExtension == "ssrf" { return true }
        let head = DiveImport.head(data)
        return head.contains("<divelog") && head.contains("subsurface")
    }

    static func parse(_ data: Data, importedAt: Date) throws -> ImportResult {
        let root = try XElement.parse(data)
        guard root.name == "divelog" else { throw ImportError.unreadable("Not a Subsurface log") }

        var sites: [String: DiveLocation] = [:]
        for site in root.descendants("site") {
            guard let id = site.attribute("uuid") else { continue }
            var location = DiveLocation(siteName: site.attribute("name") ?? "")
            location.coordinate = coordinate(site.attribute("gps"))
            location.region = site.descendants("geo").compactMap { $0.attribute("value") }.joined(separator: ", ")
            sites[id] = location
        }

        var warnings: [String] = []
        let dives = root.descendants("dive").compactMap { element -> DiveLog? in
            guard let dateString = element.attribute("date") else {
                warnings.append("Skipped a dive with no date.")
                return nil
            }
            let timeString = element.attribute("time") ?? "00:00:00"
            guard let when = ImportParsing.localDate("\(dateString) \(timeString)") else { return nil }
            var dive = DiveLog(startTime: when.date, timeZoneIdentifier: when.timeZoneIdentifier)
            dive.manualNumber = element.attribute("number").flatMap { Int($0) }
            dive.details.durationSeconds = element.attribute("duration").flatMap(ImportParsing.valueAndUnit).map(\.0)
            if let rating = element.attribute("rating").flatMap({ Int($0) }), rating > 0 {
                dive.notes = DiveNotes(rating: rating)
            }
            dive.notes.tags = (element.attribute("tags") ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if let id = element.attribute("divesiteid"), let site = sites[id] { dive.location = site }
            if let gps = coordinate(element.attribute("gps")) { dive.location.coordinate = gps }
            if let name = element.string("location") ?? element.attribute("location") { dive.location.siteName = name }
            dive.people.buddies = (element.string("buddy") ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            dive.people.guide = element.string("divemaster") ?? ""
            dive.notes.text = element.string("notes") ?? ""
            if let suit = element.string("suit") { dive.gear.other.append(suit) }

            let weights = element.children("weightsystem").compactMap { $0.attribute("weight").flatMap(ImportParsing.valueAndUnit) }
            if !weights.isEmpty {
                dive.gear.weightKilograms = weights.reduce(0) { $0 + ($1.1.hasPrefix("lb") ? UnitConversion.kilograms(fromPounds: $1.0) : $1.0) }
            }

            dive.gas.tanks = element.children("cylinder").map { cylinder in
                var spec = TankSpec()
                if let size = cylinder.attribute("size").flatMap(ImportParsing.valueAndUnit), !size.1.hasPrefix("cuft") {
                    spec.waterCapacityLiters = size.0
                }
                spec.workingPressureBar = cylinder.attribute("workpressure").flatMap(ImportParsing.valueAndUnit).map { ImportParsing.bar($0.0, unit: $0.1) }
                if let preset = TankPreset.matching(spec) { spec = preset.spec }
                let o2 = cylinder.attribute("o2").flatMap(ImportParsing.valueAndUnit).map { $0.0 / 100 } ?? 0.21
                let he = cylinder.attribute("he").flatMap(ImportParsing.valueAndUnit).map { $0.0 / 100 } ?? 0
                return TankUse(
                    tank: spec,
                    mix: GasMix(oxygen: o2, helium: he),
                    startPressureBar: cylinder.attribute("start").flatMap(ImportParsing.valueAndUnit).map { ImportParsing.bar($0.0, unit: $0.1) },
                    endPressureBar: cylinder.attribute("end").flatMap(ImportParsing.valueAndUnit).map { ImportParsing.bar($0.0, unit: $0.1) }
                )
            }

            if let computer = element.child("divecomputer") {
                if let depth = computer.child("depth") {
                    dive.details.maxDepthMeters = depth.attribute("max").flatMap(ImportParsing.valueAndUnit).map { ImportParsing.meters($0.0, unit: $0.1) }
                    dive.details.averageDepthMeters = depth.attribute("mean").flatMap(ImportParsing.valueAndUnit).map { ImportParsing.meters($0.0, unit: $0.1) }
                }
                if let temperature = computer.child("temperature") {
                    dive.environment.bottomTemperatureCelsius = temperature.attribute("water").flatMap(ImportParsing.valueAndUnit).map { ImportParsing.celsius($0.0, unit: $0.1) }
                    dive.environment.airTemperatureCelsius = temperature.attribute("air").flatMap(ImportParsing.valueAndUnit).map { ImportParsing.celsius($0.0, unit: $0.1) }
                }
                if let salinity = computer.child("water")?.attribute("salinity").flatMap(ImportParsing.valueAndUnit)?.0 {
                    dive.environment.water = salinity >= 1010 ? .salt : .fresh
                }
                var lastPressure: [Int: Double] = [:]
                dive.samples = computer.children("sample").compactMap { sample in
                    guard let time = sample.attribute("time").flatMap(ImportParsing.valueAndUnit)?.0,
                          let depth = sample.attribute("depth").flatMap(ImportParsing.valueAndUnit) else { return nil }
                    var point = DiveSample(timeSeconds: time, depthMeters: ImportParsing.meters(depth.0, unit: depth.1))
                    point.temperatureCelsius = sample.attribute("temp").flatMap(ImportParsing.valueAndUnit).map { ImportParsing.celsius($0.0, unit: $0.1) }
                    for (index, key) in ["pressure", "pressure0", "pressure1", "pressure2"].enumerated() {
                        if let value = sample.attribute(key).flatMap(ImportParsing.valueAndUnit) {
                            lastPressure[max(0, index - 1)] = ImportParsing.bar(value.0, unit: value.1)
                        }
                    }
                    point.tankPressuresBar = lastPressure
                    return point
                }
                let info = DiveComputerInfo(vendor: "", model: computer.attribute("model") ?? "", serialNumber: computer.attribute("serial"), fingerprint: computer.attribute("diveid"))
                dive.source = .file(FileImportInfo(format: format, sourceDiveID: element.attribute("number"), importedAt: importedAt, computer: info.model.isEmpty ? nil : info))
                if !info.model.isEmpty { dive.gear.computer = info.model }
            } else {
                dive.source = .file(FileImportInfo(format: format, sourceDiveID: element.attribute("number"), importedAt: importedAt))
            }
            ImportParsing.completeFromSamples(&dive)
            return dive
        }
        return ImportResult(format: format, dives: dives, warnings: warnings)
    }

    /// "32.780110 -117.285420"
    private static func coordinate(_ gps: String?) -> Coordinate? {
        guard let parts = gps?.split(separator: " ").compactMap({ Double($0) }), parts.count == 2 else { return nil }
        return Coordinate(latitude: parts[0], longitude: parts[1])
    }
}
