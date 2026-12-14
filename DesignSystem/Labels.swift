import Foundation
import PelagicKit

/// User-facing names for model enums. Localizable.
enum Labels {
    static func diveType(_ type: DiveType) -> String {
        switch type {
        case .boat: String(localized: "Boat")
        case .shore: String(localized: "Shore")
        case .night: String(localized: "Night")
        case .drift: String(localized: "Drift")
        case .wreck: String(localized: "Wreck")
        case .deep: String(localized: "Deep")
        case .cave: String(localized: "Cave")
        case .cavern: String(localized: "Cavern")
        case .reef: String(localized: "Reef")
        case .wall: String(localized: "Wall")
        case .muck: String(localized: "Muck")
        case .ice: String(localized: "Ice")
        case .altitude: String(localized: "Altitude")
        case .training: String(localized: "Training")
        case .photo: String(localized: "Photo")
        case .freedive: String(localized: "Freedive")
        case .pool: String(localized: "Pool")
        case .dawn: String(localized: "Early Morning")
        case .dusk: String(localized: "Dusk")
        }
    }

    static func water(_ water: WaterType) -> String {
        switch water {
        case .salt: String(localized: "Salt")
        case .fresh: String(localized: "Fresh")
        case .brackish: String(localized: "Brackish")
        }
    }

    static func strength(_ strength: Strength) -> String {
        switch strength {
        case .none: String(localized: "None")
        case .light: String(localized: "Light")
        case .moderate: String(localized: "Moderate")
        case .strong: String(localized: "Strong")
        }
    }

    static func weather(_ weather: Weather) -> String {
        switch weather {
        case .sunny: String(localized: "Sunny")
        case .partlyCloudy: String(localized: "Partly cloudy")
        case .overcast: String(localized: "Overcast")
        case .rain: String(localized: "Rain")
        case .windy: String(localized: "Windy")
        case .storm: String(localized: "Storm")
        }
    }

    static func suit(_ kind: ExposureSuit.Kind) -> String {
        switch kind {
        case .none: String(localized: "No suit")
        case .rashGuard: String(localized: "Rash guard")
        case .shorty: String(localized: "Shorty")
        case .wetsuit: String(localized: "Wetsuit")
        case .semiDry: String(localized: "Semi-dry")
        case .drysuit: String(localized: "Drysuit")
        }
    }

    static func suit(_ suit: ExposureSuit, units: UnitPreferences) -> String {
        guard let mm = suit.thicknessMillimeters else { return self.suit(suit.kind) }
        return "\(mm.formatted(.number.precision(.fractionLength(0...1)))) mm \(self.suit(suit.kind).lowercased())"
    }

    static func material(_ material: TankMaterial) -> String {
        switch material {
        case .aluminum: String(localized: "aluminum")
        case .steel: String(localized: "steel")
        case .carbon: String(localized: "carbon")
        }
    }

    static func warning(_ warning: DiveValidation.Warning) -> String {
        switch warning {
        case .averageDeeperThanMax: String(localized: "Average depth is deeper than max depth.")
        case .bottomTimeLongerThanDuration: String(localized: "Bottom time is longer than the whole dive.")
        case .endPressureAboveStart: String(localized: "End pressure is higher than start pressure.")
        case .startInFuture: String(localized: "This dive is in the future.")
        case .unusuallyDeep: String(localized: "That's deeper than 100 m. Double-check the units.")
        case .unusuallyLong: String(localized: "That's longer than 6 hours. Double-check the duration.")
        case .safetyStopDeeperThanMax: String(localized: "Safety stop is deeper than max depth.")
        }
    }
}
