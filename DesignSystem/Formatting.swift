import SwiftUI
import PelagicKit

extension EnvironmentValues {
    /// The diver's clock and date format, set once at the app root.
    @Entry var dateTimePreferences = DateTimePreferences()
}

/// Display strings for stored metric values. Presentation only.
enum Formatting {
    static func measure(_ stored: Double, _ kind: MeasureKind, _ units: UnitPreferences) -> String {
        let value = units.display(stored, as: kind)
        let digits = (kind == .pressure) ? 0 : 1
        return value.formatted(.number.precision(.fractionLength(0...digits))) + " " + units.symbol(for: kind)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    static func gas(_ mix: GasMix) -> String {
        switch mix.kind {
        case .air: String(localized: "Air")
        case .oxygen: String(localized: "Oxygen")
        case .nitrox: String(localized: "EANx \(Int((mix.oxygen * 100).rounded()))")
        case .trimix, .heliox: "\(Int((mix.oxygen * 100).rounded()))/\(Int((mix.helium * 100).rounded()))"
        }
    }

    static func tank(_ spec: TankSpec, _ units: UnitPreferences) -> String {
        var name: String
        if let preset = TankPreset.matching(spec) {
            name = preset.name
        } else if units.volume == .cubicFeet, let free = spec.nominalGasVolumeLiters {
            name = UnitConversion.cubicFeet(fromLiters: free).formatted(.number.precision(.fractionLength(0))) + " " + units.volumeSymbol
        } else if let liters = spec.waterCapacityLiters {
            name = liters.formatted(.number.precision(.fractionLength(0...1))) + " L"
        } else {
            name = String(localized: "Tank")
        }
        if spec.isDoubles { name = String(localized: "Twin \(name)") }
        return name
    }
}
