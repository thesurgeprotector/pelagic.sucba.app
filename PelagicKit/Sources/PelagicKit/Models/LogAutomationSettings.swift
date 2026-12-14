import Foundation

/// Which details the app works out for each dive by itself (Serge,
/// 2026-12-14: every one can be switched off in Settings). All start on.
///
/// Each switch only changes what the app fills in or shows. Turning one off
/// never deletes anything the diver typed.
public struct LogAutomationSettings: Codable, Sendable, Equatable {
    /// Number dives in date order from the first dive number. Off: only
    /// numbers the diver typed are shown.
    public var diveNumbers: Bool
    /// Work out the surface interval from the previous dive. Off: only a
    /// typed surface interval is shown.
    public var surfaceInterval: Bool
    /// Gas used, SAC and RMV from the tank, pressures, time and depth.
    public var gasConsumption: Bool
    /// Tag dives as night or early morning (dawn) dives from sunrise and sunset at
    /// the dive's place, and show the sun times on the dive page.
    public var sunTags: Bool
    /// Show the moon phase on the dive page.
    public var moonPhase: Bool
    /// Show the tide stage (rising, falling, high, low) from the conditions
    /// lookup on the dive page.
    public var tideStage: Bool
    /// Show the species likely at the dive's place this month on the dive
    /// page, to tick off what was seen.
    public var likelySpecies: Bool

    public init(
        diveNumbers: Bool = true,
        surfaceInterval: Bool = true,
        gasConsumption: Bool = true,
        sunTags: Bool = true,
        moonPhase: Bool = true,
        tideStage: Bool = true,
        likelySpecies: Bool = true
    ) {
        self.diveNumbers = diveNumbers
        self.surfaceInterval = surfaceInterval
        self.gasConsumption = gasConsumption
        self.sunTags = sunTags
        self.moonPhase = moonPhase
        self.tideStage = tideStage
        self.likelySpecies = likelySpecies
    }

    enum CodingKeys: String, CodingKey {
        case diveNumbers, surfaceInterval, gasConsumption, sunTags, moonPhase, tideStage, likelySpecies
    }

    /// Lenient: a switch added in a later version starts on.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read(_ key: CodingKeys) throws -> Bool { try c.decodeIfPresent(Bool.self, forKey: key) ?? true }
        self.init(
            diveNumbers: try read(.diveNumbers),
            surfaceInterval: try read(.surfaceInterval),
            gasConsumption: try read(.gasConsumption),
            sunTags: try read(.sunTags),
            moonPhase: try read(.moonPhase),
            tideStage: try read(.tideStage),
            likelySpecies: try read(.likelySpecies)
        )
    }
}
