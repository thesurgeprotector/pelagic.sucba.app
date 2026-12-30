import Foundation

/// Turns a dive downloaded from a dive computer into a log entry.
///
/// Rules (the spec other platforms follow):
/// - Clock time with no zone is kept as "UTC" clock time, like file
///   imports, and `DiveTimeZone` moves it once the dive has a place.
/// - Each tank the computer tracked becomes a tank. Its gas is the one the
///   computer names, else the gas breathed first.
/// - A gas that was breathed but belongs to no tank gets a tank of its own.
///   Gases only programmed into the computer are left out.
/// - Only a change of gas during the dive is marked on the profile, not the
///   gas the dive started on.
/// - Anything the computer left out is worked out from the samples.
public enum DownloadedDiveConversion {
    public static func diveLog(from download: DownloadedDive, computer: DiveComputerInfo) -> DiveLog? {
        guard let start = startTime(download.start) else { return nil }
        var dive = DiveLog(startTime: start.date, timeZoneIdentifier: start.timeZoneIdentifier)

        dive.details.durationSeconds = positive(download.durationSeconds)
        dive.details.maxDepthMeters = positive(download.maxDepthMeters)
        dive.details.averageDepthMeters = positive(download.averageDepthMeters)
        if download.isFreedive { dive.details.diveTypes.insert(.freedive) }
        dive.environment.bottomTemperatureCelsius = download.minTemperatureCelsius
        dive.environment.surfaceTemperatureCelsius = download.surfaceTemperatureCelsius
        dive.environment.water = download.water
        dive.tech.gradientFactorLow = download.gradientFactorLow
        dive.tech.gradientFactorHigh = download.gradientFactorHigh
        dive.location.coordinate = download.coordinate

        let tanks = tankPlan(download)
        dive.gas.tanks = tanks.uses
        dive.samples = samples(download, tankForGas: tanks.tankForGas)
        fillPressures(&dive)

        var info = computer
        info.fingerprint = download.fingerprint
        info.decoModel = download.decoModel ?? computer.decoModel
        dive.source = .diveComputer(info)
        let name = info.displayName
        if !name.isEmpty { dive.gear.computer = name }

        ImportParsing.completeFromSamples(&dive)
        return dive
    }

    // MARK: Time

    static func startTime(_ start: DownloadedDive.Start) -> (date: Date, timeZoneIdentifier: String?)? {
        switch start {
        case .moment(let date):
            return (date, nil)
        case .clockTime(let year, let month, let day, let hour, let minute, let second):
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC")!
            let parts = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
            // A computer with a flat clock battery can report month 0.
            guard parts.isValidDate(in: calendar), let date = calendar.date(from: parts) else { return nil }
            return (date, "UTC")
        }
    }

    // MARK: Gas

    /// The tanks to log, and which of them holds each breathed gas.
    static func tankPlan(_ download: DownloadedDive) -> (uses: [TankUse], tankForGas: [Int: Int]) {
        let gases = download.gases
        let switches = download.samples.compactMap(\.gasIndex).filter(gases.indices.contains)
        let firstGas = switches.first ?? (gases.isEmpty ? nil : 0)

        var uses: [TankUse] = []
        var tankForGas: [Int: Int] = [:]
        for (index, tank) in download.tanks.enumerated() {
            let gas = tank.gasIndex.flatMap { gases.indices.contains($0) ? $0 : nil } ?? firstGas
            var spec = TankSpec(waterCapacityLiters: positive(tank.waterCapacityLiters), workingPressureBar: positive(tank.workingPressureBar))
            if spec.waterCapacityLiters != nil, let preset = TankPreset.matching(spec) { spec = preset.spec }
            uses.append(TankUse(
                tank: spec,
                mix: gas.map { gases[$0] } ?? .air,
                startPressureBar: positive(tank.startPressureBar),
                endPressureBar: positive(tank.endPressureBar)
            ))
            if let gas, tankForGas[gas] == nil { tankForGas[gas] = index }
        }
        for gas in [firstGas].compactMap({ $0 }) + switches where tankForGas[gas] == nil {
            tankForGas[gas] = uses.count
            uses.append(TankUse(mix: gases[gas]))
        }
        return (uses, tankForGas)
    }

    // MARK: Samples

    static func samples(_ download: DownloadedDive, tankForGas: [Int: Int]) -> [DiveSample] {
        var currentGas: Int?
        var result: [DiveSample] = []
        for sample in download.samples {
            var events = sample.events
            if let gas = sample.gasIndex, let tank = tankForGas[gas] {
                if let currentGas, currentGas != gas { events.append(.gasSwitch(tankIndex: tank)) }
                currentGas = gas
            }
            guard let depth = sample.depthMeters else {
                // A point with no depth can't be drawn, but what happened there still counts.
                if !events.isEmpty, !result.isEmpty { result[result.count - 1].events += events }
                continue
            }
            result.append(DiveSample(
                timeSeconds: sample.timeSeconds,
                depthMeters: max(0, depth),
                temperatureCelsius: sample.temperatureCelsius,
                tankPressuresBar: sample.tankPressuresBar.filter { $0.value > 0 && download.tanks.indices.contains($0.key) },
                events: events,
                heartRateBPM: positive(sample.heartRateBPM),
                ppo2Bar: positive(sample.ppo2Bar),
                ndlSeconds: sample.ndlSeconds,
                decoStopDepthMeters: positive(sample.decoStopDepthMeters),
                decoStopSeconds: sample.decoStopSeconds
            ))
        }
        return result
    }

    /// Start and end pressure of every tank from the profile, where the
    /// computer gave none.
    private static func fillPressures(_ dive: inout DiveLog) {
        for index in dive.gas.tanks.indices {
            let readings = dive.samples.compactMap { $0.tankPressuresBar[index] }
            if dive.gas.tanks[index].startPressureBar == nil { dive.gas.tanks[index].startPressureBar = readings.first }
            if dive.gas.tanks[index].endPressureBar == nil { dive.gas.tanks[index].endPressureBar = readings.last }
        }
    }

    private static func positive(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value > 0 else { return nil }
        return value
    }
}

public extension DiveComputerInfo {
    /// "Shearwater Peregrine TX", without repeating a maker the model already names.
    var displayName: String {
        let vendor = vendor.trimmingCharacters(in: .whitespaces)
        let model = model.trimmingCharacters(in: .whitespaces)
        if vendor.isEmpty || model.lowercased().hasPrefix(vendor.lowercased()) { return model }
        return "\(vendor) \(model)".trimmingCharacters(in: .whitespaces)
    }
}
