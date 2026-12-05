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
        environment: DiveEnvironment(water: .salt, surfaceTemperatureCelsius: 28, bottomTemperatureCelsius: 26, airTemperatureCelsius: 30, visibilityMeters: 20, current: .light, surge: Strength.none, waves: .light, weather: .sunny),
        gear: DiveGear(weightKilograms: 4, suit: ExposureSuit(kind: .wetsuit, thicknessMillimeters: 3), bcd: "Sample BCD", regulator: "Sample Regulator", computer: "Sample Computer"),
        location: DiveLocation(siteName: "Sample Reef (placeholder)", coordinate: Coordinate(latitude: 10.0, longitude: 120.0), country: "Sampleland (placeholder)", region: "Sample Bay (placeholder)", operatorName: "Sample Dive Shop (placeholder)"),
        people: DivePeople(buddies: ["Alex (sample)"], guide: "Sam (sample)"),
        notes: DiveNotes(text: "Placeholder notes: gentle drift along the wall, lots of fish life.", rating: 4, tags: ["sample"]),
        samples: profile(maxDepth: 24.3, durationMinutes: 52, startBar: 200, endBar: 60, temperature: 26)
    )

    public static let afternoonReef = DiveLog(
        id: UUID(uuidString: "00000000-0000-0000-0000-00000000D002")!,
        startTime: date("2026-03-14T05:10:00Z"),
        details: DiveDetails(durationSeconds: 58 * 60, maxDepthMeters: 16.1, averageDepthMeters: 10.2, diveTypes: [.boat, .reef], safetyStop: SafetyStop(depthMeters: 5, durationSeconds: 180)),
        gas: DiveGas(tanks: [
            TankUse(tank: TankPreset.preset(id: "al80")!.spec, mix: .nitrox(32), startPressureBar: 200, endPressureBar: 80),
        ]),
        environment: DiveEnvironment(water: .salt, surfaceTemperatureCelsius: 28, bottomTemperatureCelsius: 27, visibilityMeters: 18, current: Strength.none, weather: .partlyCloudy),
        gear: DiveGear(weightKilograms: 4, suit: ExposureSuit(kind: .wetsuit, thicknessMillimeters: 3), computer: "Sample Computer"),
        location: DiveLocation(siteName: "Sample Reef (placeholder)", coordinate: Coordinate(latitude: 10.0, longitude: 120.0), country: "Sampleland (placeholder)", region: "Sample Bay (placeholder)", operatorName: "Sample Dive Shop (placeholder)"),
        people: DivePeople(buddies: ["Alex (sample)"]),
        notes: DiveNotes(rating: 5),
        samples: profile(maxDepth: 16.1, durationMinutes: 58, startBar: 200, endBar: 80, temperature: 27)
    )

    public static let nightShore = DiveLog(
        id: UUID(uuidString: "00000000-0000-0000-0000-00000000D003")!,
        startTime: date("2026-03-15T11:00:00Z"),
        title: "First night dive",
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

    /// An empty manual dive, as the form starts.
    public static let blank = DiveLog(id: UUID(uuidString: "00000000-0000-0000-0000-00000000D000")!, startTime: date("2026-03-16T02:00:00Z"))

    // MARK: Helpers

    private static func date(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso)!
    }

    /// A simple square-ish profile: descent, bottom, ascent, safety stop.
    /// Synthetic, for chart previews only.
    private static func profile(maxDepth: Double, durationMinutes: Int, startBar: Double, endBar: Double, temperature: Double) -> [DiveSample] {
        let total = Double(durationMinutes * 60)
        let step: TimeInterval = 60
        return stride(from: 0.0, through: total, by: step).map { t in
            let f = t / total
            let depth: Double
            switch f {
            case ..<0.1: depth = maxDepth * f / 0.1
            case ..<0.7: depth = maxDepth * (1 - 0.35 * (f - 0.1) / 0.6)
            case ..<0.85: depth = maxDepth * 0.65 - (maxDepth * 0.65 - 5) * (f - 0.7) / 0.15
            case ..<1: depth = 5 * (1 - max(0, f - 0.95) / 0.05)
            default: depth = 0
            }
            let pressure = startBar - (startBar - endBar) * f
            return DiveSample(timeSeconds: t, depthMeters: max(0, depth), temperatureCelsius: temperature, tankPressuresBar: [0: pressure])
        }
    }
}
