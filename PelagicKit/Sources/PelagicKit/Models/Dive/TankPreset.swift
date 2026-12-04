import Foundation

/// Common cylinders, so the form offers a short list instead of size and
/// material fields.
///
/// Water capacities and working pressures are nominal, rounded values for
/// each class of tank. Real cylinders vary by manufacturer; the diver can
/// always choose "Other" and type the size.
public struct TankPreset: Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    /// Display name. Tank class names are the same in every language.
    public let name: String
    public let spec: TankSpec

    public init(id: String, name: String, waterCapacityLiters: Double, workingPressureBar: Double, material: TankMaterial) {
        self.id = id
        self.name = name
        self.spec = TankSpec(waterCapacityLiters: waterCapacityLiters, workingPressureBar: workingPressureBar, material: material, presetID: id)
    }

    /// Imperial-rated tanks (named by free gas in cubic feet), then metric
    /// ones (named by water capacity in liters).
    public static let all: [TankPreset] = [
        TankPreset(id: "al40", name: "Aluminum 40", waterCapacityLiters: 5.7, workingPressureBar: 207, material: .aluminum),
        TankPreset(id: "al63", name: "Aluminum 63", waterCapacityLiters: 9.0, workingPressureBar: 207, material: .aluminum),
        TankPreset(id: "al80", name: "Aluminum 80", waterCapacityLiters: 11.1, workingPressureBar: 207, material: .aluminum),
        TankPreset(id: "al100", name: "Aluminum 100", waterCapacityLiters: 13.0, workingPressureBar: 228, material: .aluminum),
        TankPreset(id: "hp80", name: "Steel HP80", waterCapacityLiters: 10.1, workingPressureBar: 237, material: .steel),
        TankPreset(id: "hp100", name: "Steel HP100", waterCapacityLiters: 12.9, workingPressureBar: 237, material: .steel),
        TankPreset(id: "hp120", name: "Steel HP120", waterCapacityLiters: 15.3, workingPressureBar: 237, material: .steel),
        TankPreset(id: "lp85", name: "Steel LP85", waterCapacityLiters: 13.4, workingPressureBar: 182, material: .steel),
        TankPreset(id: "steel7-232", name: "Steel 7 L (232 bar)", waterCapacityLiters: 7, workingPressureBar: 232, material: .steel),
        TankPreset(id: "steel10-232", name: "Steel 10 L (232 bar)", waterCapacityLiters: 10, workingPressureBar: 232, material: .steel),
        TankPreset(id: "steel12-200", name: "Steel 12 L (200 bar)", waterCapacityLiters: 12, workingPressureBar: 200, material: .steel),
        TankPreset(id: "steel12-232", name: "Steel 12 L (232 bar)", waterCapacityLiters: 12, workingPressureBar: 232, material: .steel),
        TankPreset(id: "steel15-232", name: "Steel 15 L (232 bar)", waterCapacityLiters: 15, workingPressureBar: 232, material: .steel),
    ]

    public static func preset(id: String?) -> TankPreset? {
        guard let id else { return nil }
        return all.first { $0.id == id }
    }

    /// The preset a spec came from, or one with the same size and pressure
    /// (and material, when known), for dives imported without a preset id.
    public static func matching(_ spec: TankSpec) -> TankPreset? {
        if let preset = preset(id: spec.presetID) { return preset }
        return all.first {
            $0.spec.waterCapacityLiters == spec.waterCapacityLiters
                && $0.spec.workingPressureBar == spec.workingPressureBar
                && (spec.material == nil || $0.spec.material == spec.material)
        }
    }
}
