import Foundation

/// A made-up forecast for previews and tests: calm mornings, a sea breeze
/// after noon, one rough day. Never shown as a real place's forecast.
public enum SampleForecast {
    public static func forecast(at coordinate: Coordinate, timeZone: TimeZone? = nil, includesSea: Bool = true, now: Date = .now) -> SiteForecast {
        // The place's rough zone, so its sun and hours make sense.
        let timeZone = timeZone ?? SiteForecast(coordinate: coordinate, hours: []).timeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let start = calendar.startOfDay(for: now).addingTimeInterval(-86_400)
        let hours = (0..<(24 * (PlanOutlook.forecastDays + 1))).map { i -> MeasuredConditions in
            let time = start.addingTimeInterval(Double(i) * 3_600)
            let day = i / 24, clock = i % 24
            let rough = day == 4
            let breeze = clock >= 12 && clock <= 18 ? 4.0 : 0
            return MeasuredConditions(
                time: time, coordinate: coordinate, source: "sample", fetchedAt: now,
                airTemperatureCelsius: 25 + (breeze > 0 ? 3 : 0),
                weatherCode: rough ? 63 : (clock > 14 ? 2 : 1),
                cloudCoverPercent: rough ? 90 : 25,
                precipitationMillimeters: rough ? 2 : 0,
                windSpeedMetersPerSecond: (rough ? 11 : 3 + Double(day % 3)) + breeze,
                windDirectionDegrees: 60,
                seaSurfaceTemperatureCelsius: includesSea ? 26 : nil,
                waveHeightMeters: includesSea ? (rough ? 2.1 : 0.4 + Double(day % 3) * 0.3) : nil,
                wavePeriodSeconds: includesSea ? 6 : nil,
                currentSpeedMetersPerSecond: includesSea ? 0.2 + 0.2 * abs(sin(Double(i) / 12.42 * 2 * .pi)) : nil,
                seaLevelMeters: includesSea ? 0.6 * sin(Double(i) / 12.42 * 2 * .pi) : nil
            )
        }
        return SiteForecast(coordinate: coordinate, fetchedAt: now, timeZoneIdentifier: timeZone.identifier, includesSea: includesSea, hours: hours)
    }

    /// A clearly labelled sample warning.
    public static func alert(now: Date = .now) -> MarineAlert {
        MarineAlert(id: "sample", event: "Small Craft Advisory", headline: "Sample advisory (placeholder)", level: .advisory, starts: now, ends: now.addingTimeInterval(3 * 86_400))
    }

    /// Two plans at made-up places.
    public static func plans(now: Date = .now) -> [DivePlan] {
        let gear = DiveGear(weightKilograms: 4, suit: ExposureSuit(kind: .wetsuit, thicknessMillimeters: 5), bcd: "Sample BCD", regulator: "Sample Regulator", computers: ["Sample Computer"])
        var soon = DivePlan.new(at: DiveLocation(siteName: "Sample Reef (placeholder)", coordinate: Coordinate(latitude: 9.5, longitude: 123.25)), history: [], gear: gear, now: now)
        soon.maxDepthMeters = 18
        soon.averageDepthMeters = 11
        soon.tank = TankUse(tank: TankPreset.preset(id: "al80")?.spec ?? TankSpec(waterCapacityLiters: 11.1), mix: .nitrox(32), startPressureBar: 200)
        soon.rmvLitersPerMinute = 15
        soon.addDive()
        soon.moreDives[0].maxDepthMeters = 14
        soon.moreDives[0].averageDepthMeters = 9
        soon.buddies = ["Sample Buddy"]
        soon.extraItems = ["Sunscreen"]
        soon.packed = ["tank"]
        var later = DivePlan.new(at: DiveLocation(siteName: "Sample Wall (placeholder)"), history: [], gear: nil, now: now)
        later.startTime = later.startTime.addingTimeInterval(20 * 86_400)
        return [soon, later]
    }

    /// Two dives past what their mix allows, for that warning.
    public static func tooDeepPlan(now: Date = .now) -> DivePlan {
        var plan = plans(now: now)[0]
        plan.maxDepthMeters = 36
        plan.averageDepthMeters = 20
        plan.tank.mix = .nitrox(36)
        plan.moreDives[0].maxDepthMeters = 30
        plan.moreDives[0].averageDepthMeters = 16
        plan.moreDives[0].tank.mix = .nitrox(40)
        return plan
    }
}
