import Foundation

/// Realistic-looking sample dives for Xcode Previews and tests.
/// Sites, people and operators are invented placeholders, not real places.
public enum SampleDives {
    /// Three dives over two days, oldest first: a boat dive, a repeat dive
    /// at the same site later that day, and a shore night dive.
    public static let all: [DiveLog] = [morningReef, afternoonReef, nightShore]

    public static let morningReef = DiveLog(
        id: UUID(uuidString: "00000000-0000-0000-0000-00000000D001")!,
        startTime: date("2026-03-14T01:30:00Z"),
        timeZoneIdentifier: zone,
        details: DiveDetails(
            durationSeconds: 52 * 60,
            bottomTimeSeconds: 44 * 60,
            maxDepthMeters: 24.3,
            averageDepthMeters: 14.8,
            diveTypes: [.boat, .reef],
            safetyStop: SafetyStop(depthMeters: 5, durationSeconds: 180)
        ),
        gas: DiveGas(tanks: [
            TankUse(tank: TankPreset.preset(id: "al80")!.spec, mix: .nitrox(32), startPressureBar: 200, endPressureBar: 60),
        ]),
        environment: DiveEnvironment(
            water: .salt, surfaceTemperatureCelsius: 28, bottomTemperatureCelsius: 26, airTemperatureCelsius: 30, visibilityMeters: 20,
            current: .light, surge: Strength.none, waves: .light, weather: .sunny,
            // Invented sample readings, not a real lookup.
            measured: MeasuredConditions(
                time: date("2026-03-14T02:00:00Z"), coordinate: Coordinate(latitude: 10.0, longitude: 120.0), source: "sample",
                fetchedAt: date("2026-03-14T03:00:00Z"), airTemperatureCelsius: 29.4, weatherCode: 1, cloudCoverPercent: 22,
                precipitationMillimeters: 0, windSpeedMetersPerSecond: 4.2, windGustMetersPerSecond: 6.8, windDirectionDegrees: 60,
                seaSurfaceTemperatureCelsius: 28.3, waveHeightMeters: 0.6, wavePeriodSeconds: 6.5, waveDirectionDegrees: 70,
                swellHeightMeters: 0.4, swellPeriodSeconds: 9, swellDirectionDegrees: 95,
                currentSpeedMetersPerSecond: 0.2, currentDirectionDegrees: 250, seaLevelMeters: 0.3
            ),
            autoFilled: [.waves, .weather]
        ),
        gear: DiveGear(weightKilograms: 4, suit: ExposureSuit(kind: .wetsuit, thicknessMillimeters: 3), bcd: "Sample BCD", regulator: "Sample Regulator", computer: "Sample Computer"),
        location: DiveLocation(siteName: "Sample Reef (placeholder)", coordinate: Coordinate(latitude: 10.0, longitude: 120.0), country: "Sampleland (placeholder)", region: "Sample Bay (placeholder)", operatorName: "Sample Dive Shop (placeholder)"),
        people: DivePeople(buddies: ["Alex (sample)"], guide: "Sam (sample)"),
        notes: DiveNotes(text: "Placeholder notes: gentle drift along the wall, lots of fish life.", rating: 4, tags: ["sample"]),
        samples: profile(maxDepth: 24.3, durationMinutes: 52, startBar: 200, endBar: 60, temperature: 26),
        species: [
            SpeciesSighting(name: "Sea turtle (sample)", count: 2),
            SpeciesSighting(name: "Reef shark (sample)", count: 1, note: "Placeholder note: resting under a ledge."),
            SpeciesSighting(name: "Moray eel (sample)"),
        ]
    )

    public static let afternoonReef = DiveLog(
        id: UUID(uuidString: "00000000-0000-0000-0000-00000000D002")!,
        startTime: date("2026-03-14T05:10:00Z"),
        timeZoneIdentifier: zone,
        details: DiveDetails(durationSeconds: 58 * 60, maxDepthMeters: 16.1, averageDepthMeters: 10.2, diveTypes: [.boat, .reef], safetyStop: SafetyStop(depthMeters: 5, durationSeconds: 180)),
        gas: DiveGas(tanks: [
            TankUse(tank: TankPreset.preset(id: "al80")!.spec, mix: .nitrox(32), startPressureBar: 200, endPressureBar: 80),
        ]),
        environment: DiveEnvironment(water: .salt, surfaceTemperatureCelsius: 28, bottomTemperatureCelsius: 27, visibilityMeters: 18, current: Strength.none, weather: .partlyCloudy),
        gear: DiveGear(weightKilograms: 4, suit: ExposureSuit(kind: .wetsuit, thicknessMillimeters: 3), computer: "Sample Computer"),
        location: DiveLocation(siteName: "Sample Reef (placeholder)", coordinate: Coordinate(latitude: 10.0, longitude: 120.0), country: "Sampleland (placeholder)", region: "Sample Bay (placeholder)", operatorName: "Sample Dive Shop (placeholder)"),
        people: DivePeople(buddies: ["Alex (sample)"]),
        notes: DiveNotes(rating: 5),
        samples: profile(maxDepth: 16.1, durationMinutes: 58, startBar: 200, endBar: 80, temperature: 27),
        species: [SpeciesSighting(name: "Sea turtle (sample)", count: 1)]
    )

    public static let nightShore = DiveLog(
        id: UUID(uuidString: "00000000-0000-0000-0000-00000000D003")!,
        startTime: date("2026-03-15T11:00:00Z"),
        title: "First night dive",
        timeZoneIdentifier: zone,
        details: DiveDetails(durationSeconds: 45 * 60, maxDepthMeters: 12.0, averageDepthMeters: 7.5, diveTypes: [.shore, .night]),
        gas: DiveGas(tanks: [
            TankUse(tank: TankPreset.preset(id: "steel12-232")!.spec, mix: .air, startPressureBar: 210, endPressureBar: 90),
        ]),
        environment: DiveEnvironment(water: .salt, bottomTemperatureCelsius: 25, visibilityMeters: 10, current: Strength.none),
        gear: DiveGear(weightKilograms: 2, suit: ExposureSuit(kind: .wetsuit, thicknessMillimeters: 3), computer: "Sample Computer", other: ["Primary torch", "Backup torch"]),
        location: DiveLocation(siteName: "Sample Jetty (placeholder)", coordinate: Coordinate(latitude: 10.05, longitude: 120.02), country: "Sampleland (placeholder)"),
        people: DivePeople(buddies: ["Alex (sample)", "Jo (sample)"]),
        samples: []
    )

    /// A dive computer download with 10-second samples: a thermocline, a
    /// gas switch to a deco tank, a bookmark and one too-fast ascent. Not in
    /// `all`; for chart previews and profile tests. Synthetic data.
    public static let computerLogged: DiveLog = {
        var dive = DiveLog(
            id: UUID(uuidString: "00000000-0000-0000-0000-00000000D004")!,
            startTime: date("2026-03-16T01:00:00Z"),
            title: "Sample Wall (placeholder)",
            timeZoneIdentifier: zone,
            details: DiveDetails(durationSeconds: 48 * 60, maxDepthMeters: 32, averageDepthMeters: 18.5, diveTypes: [.boat, .wall, .deep], safetyStop: SafetyStop(depthMeters: 5, durationSeconds: 180)),
            gas: DiveGas(tanks: [
                TankUse(tank: TankPreset.preset(id: "al80")!.spec, mix: .nitrox(28), startPressureBar: 210, endPressureBar: 70),
                TankUse(tank: TankPreset.preset(id: "al80")!.spec, mix: .nitrox(50), startPressureBar: 200, endPressureBar: 150),
            ]),
            environment: DiveEnvironment(water: .salt, surfaceTemperatureCelsius: 27, bottomTemperatureCelsius: 21),
            location: DiveLocation(siteName: "Sample Wall (placeholder)", coordinate: Coordinate(latitude: 10.1, longitude: 120.1), country: "Sampleland (placeholder)"),
            source: .manual,
            samples: computerSamples()
        )
        dive.notes = DiveNotes(text: "Placeholder: synthetic dive computer profile for previews.", rating: 4)
        return dive
    }()

    /// A diver profile for previews. Placeholder name and card numbers.
    public static let diver = DiverProfile(
        name: "Sam Sample (placeholder)",
        tagline: "Placeholder tagline",
        certifications: [
            Certification(id: UUID(uuidString: "00000000-0000-0000-0000-0000000CE001")!, course: TrainingCourse(agency: .padi, name: "Open Water Diver"), number: "SAMPLE-0001", issuedOn: date("2019-06-01T00:00:00Z")),
            Certification(id: UUID(uuidString: "00000000-0000-0000-0000-0000000CE002")!, course: TrainingCourse(agency: .padi, name: "Advanced Open Water Diver"), number: "SAMPLE-0002", issuedOn: date("2020-03-14T00:00:00Z")),
            Certification(id: UUID(uuidString: "00000000-0000-0000-0000-0000000CE003")!, course: TrainingCourse(agency: .ssi, name: "Enriched Air Nitrox"), number: "SAMPLE-0003", issuedOn: date("2021-08-20T00:00:00Z")),
        ]
    )

    /// An empty manual dive, as the form starts.
    public static let blank = DiveLog(id: UUID(uuidString: "00000000-0000-0000-0000-00000000D000")!, startTime: date("2026-03-16T02:00:00Z"))

    // MARK: Helpers

    /// The samples are pinned in the western Pacific, so they keep local
    /// times there (a morning dive reads 9:30 AM wherever you view it).
    private static let zone = "Asia/Manila"

    private static func date(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso)!
    }

    private static func computerSamples() -> [DiveSample] {
        // (minute, depth) corners; linear in between, sampled every 10 s.
        let corners: [(Double, Double)] = [(0, 0), (2.5, 32), (12, 30), (20, 22), (30, 15), (34, 12),
                                           (34.6, 4), (36, 6), (38, 6), (41, 5), (44, 5), (48, 0)]
        var samples: [DiveSample] = []
        for t in stride(from: 0.0, through: 48 * 60, by: 10) {
            let minute = t / 60
            let i = max(0, (corners.lastIndex { $0.0 <= minute } ?? 0))
            let a = corners[i], b = corners[min(i + 1, corners.count - 1)]
            let f = b.0 > a.0 ? (minute - a.0) / (b.0 - a.0) : 0
            let depth = a.1 + (b.1 - a.1) * f
            // Thermocline: 27 °C above 12 m, 21 °C below 18 m.
            let temperature = depth < 12 ? 27 : (depth > 18 ? 21 : 27 - (depth - 12))
            var pressures: [Int: Double] = [0: 210 - 140 * min(1, minute / 36)]
            if minute >= 36 { pressures = [0: 70, 1: 200 - 50 * (minute - 36) / 12] }
            var sample = DiveSample(timeSeconds: t, depthMeters: depth, temperatureCelsius: temperature, tankPressuresBar: pressures)
            // Made-up channels so every overlay has something to draw.
            let oxygen = minute >= 36 ? 0.5 : 0.28
            sample.ppo2Bar = oxygen * (1.013 + depth / 10)
            sample.heartRateBPM = 78 + depth * 0.9 + (minute < 3 ? 12 : 0)
            if (14...19).contains(minute) {
                sample.ndlSeconds = 0
                sample.decoStopDepthMeters = 3
                sample.decoStopSeconds = 60
            } else {
                sample.ndlSeconds = max(0, (40 - depth) * 90 - minute * 20) + 60
            }
            if t == 36 * 60 { sample.events.append(.gasSwitch(tankIndex: 1)) }
            if t == 12 * 60 { sample.events.append(.bookmark) }
            if t == 2070 { sample.events.append(.ascentRateWarning) }
            samples.append(sample)
        }
        return samples
    }

    /// The estimated dive shape (see `DiveProfile.estimated`), sampled
    /// every 20 s with a steady pressure drop. Synthetic, for previews only.
    private static func profile(maxDepth: Double, durationMinutes: Int, startBar: Double, endBar: Double, temperature: Double) -> [DiveSample] {
        let total = Double(durationMinutes * 60)
        let summary = DiveLog(startTime: .distantPast, details: DiveDetails(durationSeconds: total, maxDepthMeters: maxDepth, safetyStop: SafetyStop(depthMeters: 5, durationSeconds: 180)))
        guard let shape = DiveProfile.estimated(for: summary) else { return [] }
        return stride(from: 0.0, through: total, by: 20).map { t in
            let depth = shape.point(at: t)?.depthMeters ?? 0
            let pressure = startBar - (startBar - endBar) * t / total
            return DiveSample(timeSeconds: t, depthMeters: depth, temperatureCelsius: temperature, tankPressuresBar: [0: pressure])
        }
    }
}
