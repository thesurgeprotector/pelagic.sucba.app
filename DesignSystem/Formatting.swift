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

    /// A record depth (Serge, 2026-12-19): whole feet, or meters to a tenth.
    static func depth(_ meters: Double, _ units: UnitPreferences) -> String {
        let value = units.display(meters, as: .length)
        let digits = units.depth == .metric ? 1 : 0
        return value.formatted(.number.precision(.fractionLength(0...digits))) + " " + units.symbol(for: .length)
    }

    /// A depth not to go past: rounded down, so it never reads deeper than it is.
    static func depthLimit(_ meters: Double, _ units: UnitPreferences) -> String {
        let scale = units.depth == .metric ? 10.0 : 1
        let value = (units.display(meters, as: .length) * scale + 1e-6).rounded(.down) / scale
        return value.formatted(.number.precision(.fractionLength(0...1))) + " " + units.symbol(for: .length)
    }

    /// A tank's rated pressure, e.g. "3,000 psi" or "207 bar".
    static func ratedPressure(_ bar: Double, _ units: UnitPreferences) -> String {
        units.displayRatedPressure(bar).formatted(.number.precision(.fractionLength(0))) + " " + units.pressureSymbol
    }

    /// Vertical speed, e.g. "10 m/min" or "30 ft/min".
    static func rate(_ metersPerMinute: Double, _ units: UnitPreferences) -> String {
        units.displayLength(metersPerMinute).formatted(.number.precision(.fractionLength(0))) + " " + units.lengthSymbol + "/min"
    }

    /// Chart axis clock, e.g. "42:05" (minutes:seconds into the dive).
    static func elapsed(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// "1 h 12 min", or "3 days" once it is over 36 hours.
    static func surfaceInterval(_ seconds: TimeInterval) -> String {
        switch SurfaceInterval.display(seconds) {
        case .duration(let s): duration(s)
        case .days(let days): days == 1 ? String(localized: "1 day") : String(localized: "\(days) days")
        }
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
