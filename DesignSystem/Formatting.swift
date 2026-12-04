import Foundation
import PelagicKit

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
        var parts: [String] = []
        if units.system == .imperial, let free = spec.nominalGasVolumeLiters {
            let cubicFeet = UnitConversion.cubicFeet(fromLiters: free)
            parts.append(cubicFeet.formatted(.number.precision(.fractionLength(0))) + " " + units.volumeSymbol)
        } else if let liters = spec.totalWaterCapacityLiters {
            parts.append(liters.formatted(.number.precision(.fractionLength(0...1))) + " L")
        }
        if let material = spec.material { parts.append(Labels.material(material)) }
        if spec.isDoubles { parts.append(String(localized: "doubles")) }
        return parts.joined(separator: " ")
    }
}
