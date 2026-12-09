import Foundation

/// A tank's gas, in percent by volume. Each gas is nil until the diver
/// types it. Nitrox uses oxygen only (nitrogen is the balance); the tech
/// rows add helium, argon and hydrogen.
public struct TankGas: Codable, Sendable, Equatable, Hashable {
    public var oxygen: Double?
    public var nitrogen: Double?
    public var helium: Double?
    public var argon: Double?
    public var hydrogen: Double?

    /// The usual ppO2 limit for the working part of a dive, in bar.
    public static let defaultMaxPPO2 = 1.4
    /// ppO2 limits offered in the editor, in bar.
    public static let maxPPO2Choices = [1.2, 1.3, 1.4, 1.5, 1.6]
    /// Oxygen percentage a new nitrox tank starts with (EAN32).
    public static let defaultNitroxOxygen = 32.0

    public init(oxygen: Double? = nil, nitrogen: Double? = nil, helium: Double? = nil, argon: Double? = nil, hydrogen: Double? = nil) {
        self.oxygen = oxygen
        self.nitrogen = nitrogen
        self.helium = helium
        self.argon = argon
        self.hydrogen = hydrogen
    }

    /// The sum of the gases typed so far.
    public var total: Double {
        [oxygen, nitrogen, helium, argon, hydrogen].compactMap { $0 }.reduce(0, +)
    }

    /// What is left for nitrogen once the other gases are counted, never below 0.
    public var nitrogenBalance: Double {
        max(0, 100 - [oxygen, helium, argon, hydrogen].compactMap { $0 }.reduce(0, +))
    }

    /// True when the gases typed add up to 100% (within 0.05%).
    public var addsUp: Bool { abs(total - 100) < 0.05 }

    /// Maximum operating depth in meters for an oxygen percentage and a
    /// ppO2 limit: (ppO2 ÷ FO2 − 1) × 10, taking 10 m of sea water as
    /// 1 bar, the rule nitrox courses teach. Nil for an oxygen percentage
    /// outside 1–100. Never below 0.
    public static func maxOperatingDepthMeters(oxygenPercent: Double, maxPPO2: Double = defaultMaxPPO2) -> Double? {
        guard oxygenPercent >= 1, oxygenPercent <= 100, maxPPO2 > 0 else { return nil }
        return max(0, (maxPPO2 / (oxygenPercent / 100) - 1) * 10)
    }
}

extension GearSpecs {
    /// The tank's maximum operating depth in meters: worked out from the
    /// oxygen percentage when the tank is marked nitrox or has tech gas,
    /// else what the diver typed (nil when neither).
    public var maxOperatingDepthMeters: Double? {
        if nitrox || techGas, let oxygen = gas.oxygen {
            return TankGas.maxOperatingDepthMeters(oxygenPercent: oxygen, maxPPO2: maxPPO2Bar)
        }
        return manualMaxDepthMeters
    }

    /// True when the depth comes from the gas rather than being typed.
    public var maxOperatingDepthIsCalculated: Bool {
        (nitrox || techGas) && gas.oxygen != nil
    }

    /// The icon's color: the diver's choice, else green for a nitrox tank,
    /// else nil (the app's default tint).
    public var iconColor: GearColor? {
        color ?? (nitrox ? .green : nil)
    }

    /// Turns nitrox on or off. Turning it on with no oxygen yet starts at
    /// EAN32.
    public mutating func setNitrox(_ on: Bool) {
        nitrox = on
        if on, gas.oxygen == nil { gas.oxygen = TankGas.defaultNitroxOxygen }
    }

    /// Turns the tech gas rows on or off. Turning them on keeps a nitrox
    /// mix whole: an empty nitrogen row gets the balance.
    public mutating func setTechGas(_ on: Bool) {
        techGas = on
        if on, gas.oxygen != nil, gas.nitrogen == nil { gas.nitrogen = gas.nitrogenBalance }
    }

    /// A short label for the gas, e.g. "EAN32", "Tx 18/45" or "Air"; nil
    /// when nothing is set.
    public var gasLabel: String? {
        guard nitrox || techGas, let oxygen = gas.oxygen else { return nil }
        let o2 = oxygen.formatted(.number.precision(.fractionLength(0...1)))
        if let helium = gas.helium, helium > 0 {
            return "Tx \(o2)/\(helium.formatted(.number.precision(.fractionLength(0...1))))"
        }
        if abs(oxygen - 21) < 0.5 { return String(localized: "Air") }
        return "EAN\(o2)"
    }
}
