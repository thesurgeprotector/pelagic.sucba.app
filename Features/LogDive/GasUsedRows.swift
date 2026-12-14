import SwiftUI
import PelagicKit

/// "Gas used" and SAC / RMV, worked out from the tank, pressures, time and
/// average depth (Settings > Automatic Details > Gas and SAC).
struct GasUsedRows: View {
    let result: GasConsumption.Result
    let units: UnitPreferences

    var body: some View {
        CardRow("Gas used", used)
        CardRow("SAC", "\(Formatting.measure(result.sacBarPerMinute, .pressure, units))/min")
        CardRow("RMV", result.rmvLitersPerMinute.map { "\(Self.volume($0, units))/min" })
    }

    /// "1,890 L (180 bar)", or just the pressure when the tank size is unknown.
    private var used: String {
        let pressure = Formatting.measure(result.usedBar, .pressure, units)
        guard let liters = result.usedLiters else { return pressure }
        return "\(Self.volume(liters, units, digits: units.volume == .liters ? 0 : 1)) (\(pressure))"
    }

    static func volume(_ liters: Double, _ units: UnitPreferences, digits: Int? = nil) -> String {
        let places = digits ?? (units.volume == .liters ? 0 : 2)
        return units.displayVolume(liters).formatted(.number.precision(.fractionLength(places))) + " " + units.volumeSymbol
    }
}

#Preview("Gas used") {
    Form {
        Section { GasUsedRows(result: GasConsumption.forDive(SampleDives.morningReef)!, units: .metric) }
        Section { GasUsedRows(result: GasConsumption.forDive(SampleDives.morningReef)!, units: .imperial) }
    }
}

#Preview("Gas used, dark") {
    Form {
        Section { GasUsedRows(result: GasConsumption.forDive(SampleDives.morningReef)!, units: .metric) }
    }
    .preferredColorScheme(.dark)
}
