import Foundation

/// MacDive's XML export (File > Export > XML). Units for the whole file
/// come from `<units>` (Metric or Imperial). Element names are matched
/// case-insensitively.
///
/// Built from MacDive's published element names; check against real
/// exports when changing it.
enum MacDiveParser: DiveFileParser {
    static let format = ImportFormat.macDive

    static func canParse(_ data: Data, fileExtension: String) -> Bool {
        let head = DiveImport.head(data)
        return head.contains("<dives") && head.contains("<units>") && !head.contains("<uddf")
    }

    static func parse(_ data: Data, importedAt: Date) throws -> ImportResult {
        let root = try XElement.parse(data)
        guard root.name == "dives" else { throw ImportError.unreadable("Not a MacDive XML file") }
        let imperial = root.string("units")?.lowercased() == "imperial"
        var warnings: [String] = []

        let dives = root.children("dive").compactMap { element -> DiveLog? in
            guard let dateString = element.string("date"), let when = ImportParsing.localDate(dateString) else {
                warnings.append("Skipped a dive with no date.")
                return nil
            }
            func length(_ path: String) -> Double? { element.number(path).map { imperial ? UnitConversion.meters(fromFeet: $0) : $0 } }
            func temperature(_ path: String) -> Double? { element.number(path).map { imperial ? UnitConversion.celsius(fromFahrenheit: $0) : $0 } }
            func pressure(_ value: Double?) -> Double? { value.map { imperial ? UnitConversion.bar(fromPSI: $0) : $0 } }

            var dive = DiveLog(startTime: when.date, timeZoneIdentifier: when.timeZoneIdentifier)
            dive.manualNumber = element.number("diveNumber").map { Int($0) }
            dive.details.maxDepthMeters = length("maxDepth")
            dive.details.averageDepthMeters = length("averageDepth")
            dive.details.durationSeconds = element.number("duration")
            dive.environment.airTemperatureCelsius = temperature("tempAir") ?? temperature("airTemp")
            dive.environment.bottomTemperatureCelsius = temperature("tempLow")
            dive.environment.surfaceTemperatureCelsius = temperature("tempHigh")
            dive.environment.visibilityMeters = length("visibility")
            dive.gear.weightKilograms = element.number("weight").map { imperial ? UnitConversion.kilograms(fromPounds: $0) : $0 }
            dive.notes = DiveNotes(text: element.string("notes") ?? "", rating: element.number("rating").map { Int($0) }.flatMap { $0 > 0 ? $0 : nil },
                                   tags: element.child("tags")?.children("tag").compactMap(\.value) ?? [])
            dive.people.buddies = element.child("buddies")?.children("buddy").compactMap(\.value) ?? []
            dive.people.guide = element.string("diveMaster") ?? ""
            dive.location.operatorName = [element.string("diveOperator"), element.string("boat")].compactMap { $0 }.joined(separator: ", ")

            if let site = element.child("site") {
                dive.location.siteName = site.string("name") ?? ""
                dive.location.region = site.string("location") ?? ""
                dive.location.country = site.string("country")
                if let lat = site.number("lat"), let lon = site.number("lon"), lat != 0 || lon != 0 {
                    dive.location.coordinate = Coordinate(latitude: lat, longitude: lon)
                }
                switch site.string("waterType")?.lowercased() {
                case let type? where type.contains("salt"): dive.environment.water = .salt
                case let type? where type.contains("fresh"): dive.environment.water = .fresh
                case let type? where type.contains("brack"): dive.environment.water = .brackish
                default: break
                }
            }

            for type in element.child("types")?.children("type").compactMap(\.value) ?? [] {
                if let match = DiveType(rawValue: type.lowercased().trimmingCharacters(in: .whitespaces)) {
                    dive.details.diveTypes.insert(match)
                }
            }
            dive.gear.other = element.child("gear")?.children("item").compactMap { item in
                [item.string("manufacturer"), item.string("name")].compactMap { $0 }.joined(separator: " ").nilIfEmpty
            } ?? []

            dive.gas.tanks = element.child("gases")?.children("gas").map { gas in
                var spec = TankSpec(isDoubles: (gas.number("double") ?? 0) > 0)
                if let size = gas.number("tankSize"), let working = pressure(gas.number("workingPressure")) {
                    spec.workingPressureBar = working
                    // Imperial sizes are free gas in cubic feet at working pressure.
                    spec.waterCapacityLiters = imperial
                        ? UnitConversion.liters(fromCubicFeet: size) * GasConsumption.surfacePressureBar / working
                        : size
                } else if let size = gas.number("tankSize"), !imperial {
                    spec.waterCapacityLiters = size
                }
                if let name = gas.string("tankName"), let preset = TankPreset.all.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                    spec = preset.spec
                } else if let preset = TankPreset.matching(spec) {
                    spec = preset.spec
                }
                return TankUse(
                    tank: spec,
                    mix: GasMix(oxygen: ImportParsing.fraction(gas.number("oxygen") ?? 21), helium: ImportParsing.fraction(gas.number("helium") ?? 0)),
                    startPressureBar: pressure(gas.number("pressureStart")),
                    endPressureBar: pressure(gas.number("pressureEnd"))
                )
            } ?? []

            dive.samples = element.child("samples")?.children("sample").compactMap { sample in
                guard let time = sample.number("time"), let depth = sample.number("depth") else { return nil }
                var point = DiveSample(timeSeconds: time, depthMeters: imperial ? UnitConversion.meters(fromFeet: depth) : depth)
                point.temperatureCelsius = sample.number("temperature").map { imperial ? UnitConversion.celsius(fromFahrenheit: $0) : $0 }
                if let value = pressure(sample.number("pressure")), value > 0 { point.tankPressuresBar[0] = value }
                return point
            } ?? []

            let computer = element.string("computer").map { DiveComputerInfo(vendor: "", model: $0, serialNumber: element.string("serial")) }
            if let computer { dive.gear.computer = computer.model }
            dive.source = .file(FileImportInfo(format: format, sourceDiveID: element.string("identifier"), importedAt: importedAt, computer: computer))
            ImportParsing.completeFromSamples(&dive)
            return dive
        }
        return ImportResult(format: format, dives: dives, warnings: warnings)
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
