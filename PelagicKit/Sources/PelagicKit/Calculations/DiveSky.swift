import Foundation

/// Sun, moon and tide for a dive, as the dive page shows them. Each part
/// follows its switch in `LogAutomationSettings`; nil when nothing is on
/// or nothing is known.
public struct DiveSky: Sendable, Equatable {
    /// Sunrise and sunset on the dive's day; nil without a place or with the switch off.
    public var sun: SunTimes.Day?
    /// When in the day the dive started.
    public var period: DaylightPeriod?
    public var moon: MoonPhase?
    /// From the conditions lookup, if it found one.
    public var tide: TideStage?
    /// The hour the tide stage describes.
    public var tideTime: Date?

    public static func make(for dive: DiveLog, settings: LogAutomationSettings, registry: DiveSiteRegistry = .bundled) -> DiveSky? {
        var sky = DiveSky()
        if settings.sunTags, let coordinate = ConditionsAutofill.coordinate(for: dive, registry: registry) {
            sky.sun = SunTimes.day(containing: dive.startTime, at: coordinate)
            sky.period = DaylightPeriod.at(dive.startTime, coordinate: coordinate)
        }
        if settings.moonPhase { sky.moon = MoonPhase.at(dive.startTime) }
        if settings.tideStage, let measured = dive.environment.measured, let tide = measured.tide {
            sky.tide = tide
            sky.tideTime = measured.time
        }
        return sky == DiveSky() ? nil : sky
    }
}
