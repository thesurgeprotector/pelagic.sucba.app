import Foundation

/// Weight suggestion and the weight calculator (Serge, 2026-12-14).
///
/// The suggestion comes from the diver's own past dives in the same suit
/// and tank, corrected for salt or fresh water with physics. Without such
/// a dive, the calculator gives a starting estimate from common rules of
/// thumb. Both are starting points: the diver should always do a weight
/// check (float at eye level with a near-empty tank and empty BCD).
/// Everything is in kilograms.
public enum WeightCalculator {
    /// What the weight depends on.
    public struct Setup: Sendable, Equatable {
        public var suit: ExposureSuit?
        public var water: WaterType
        public var tankMaterial: TankMaterial?
        public var isDoubles: Bool

        public init(suit: ExposureSuit? = nil, water: WaterType = .salt, tankMaterial: TankMaterial? = nil, isDoubles: Bool = false) {
            self.suit = suit
            self.water = water
            self.tankMaterial = tankMaterial
            self.isDoubles = isDoubles
        }

        /// The setup of a logged (or draft) dive: suit, water (salt when
        /// not set) and the first tank.
        public init(dive: DiveLog) {
            let tank = dive.gas.primary?.tank
            self.init(suit: dive.gear.suit, water: dive.environment.water ?? .salt, tankMaterial: tank?.material, isDoubles: tank?.isDoubles ?? false)
        }
    }

    public struct Suggestion: Sendable, Equatable {
        public var kilograms: Double
        public var basis: Basis
    }

    public enum Basis: Sendable, Equatable {
        /// What the diver wore on a dive with the same suit, tank and water.
        case sameSetup(diveID: UUID, date: Date)
        /// A dive with the same suit and tank in other water, corrected
        /// for the water's density.
        case waterAdjusted(diveID: UUID, date: Date, from: WaterType, byKilograms: Double)
        /// No matching dive: the calculator's rule-of-thumb estimate.
        case estimated
    }

    /// Mass of gear and suit counted on top of body weight when working out
    /// how much water the diver displaces (BCD, regulator, cylinder, suit).
    /// A round figure; the water correction is small, so this is close enough.
    public static let gearMassAllowanceKilograms = 20.0
    /// Body weight assumed when the diver hasn't entered theirs.
    public static let assumedBodyWeightKilograms = 75.0

    // MARK: Suggestion

    /// The weight to suggest for `setup`, or nil when there's nothing to go
    /// on (no matching dive and `estimateWithoutHistory` is false).
    /// Prefers the most recent dive with the same suit (thickness within
    /// 1 mm), tank material and doubles, and the same water; then one in
    /// other water, corrected; then the estimate.
    public static func suggestion(for setup: Setup, history: [DiveLog], bodyWeightKilograms: Double?, estimateWithoutHistory: Bool = true) -> Suggestion? {
        let logged = history
            .filter { $0.gear.weightKilograms != nil && matches(Setup(dive: $0), setup) }
            .sorted { $0.startTime > $1.startTime }
        if let same = logged.first(where: { ($0.environment.water ?? .salt) == setup.water }), let kg = same.gear.weightKilograms {
            return Suggestion(kilograms: kg, basis: .sameSetup(diveID: same.id, date: same.startTime))
        }
        if let other = logged.first, let kg = other.gear.weightKilograms {
            let from = other.environment.water ?? .salt
            let change = waterCorrection(from: from, to: setup.water, bodyWeightKilograms: bodyWeightKilograms)
            return Suggestion(kilograms: rounded(max(0, kg + change)), basis: .waterAdjusted(diveID: other.id, date: other.startTime, from: from, byKilograms: change))
        }
        guard estimateWithoutHistory else { return nil }
        return Suggestion(kilograms: estimate(for: setup, bodyWeightKilograms: bodyWeightKilograms).totalKilograms, basis: .estimated)
    }

    /// Weight to add (negative: take off) moving from one water to another.
    /// Physics: buoyancy changes by the density difference times the
    /// volume displaced, and a neutral diver displaces about their own mass
    /// plus gear. Salt (1025 kg/m³) to fresh (1000) is about 2.4 kg less
    /// for a 75 kg diver.
    public static func waterCorrection(from: WaterType, to: WaterType, bodyWeightKilograms: Double?) -> Double {
        let mass = (bodyWeightKilograms ?? assumedBodyWeightKilograms) + gearMassAllowanceKilograms
        return (to.densityKgPerCubicMeter - from.densityKgPerCubicMeter) / 1000 * mass
    }

    // MARK: Calculator

    /// One line of the estimate.
    public struct Line: Sendable, Equatable {
        public enum Item: Sendable, Equatable { case suit, tank, water }
        public var item: Item
        public var kilograms: Double
    }

    public struct Estimate: Sendable, Equatable {
        public var lines: [Line]
        /// Sum of the lines, rounded to the nearest 0.5 kg, never below 0.
        public var totalKilograms: Double
    }

    /// A rule-of-thumb starting weight. Not measured and not from any maker:
    /// - Suit, as a share of body weight in salt water: none or rash guard
    ///   0 %, shorty 3 %, wetsuit about 5 % at 3 mm, 8 % at 5 mm and 10 %
    ///   at 7 mm (in between by thickness), semi-dry 10 %, drysuit 10 %
    ///   (undergarments change it a lot).
    /// - Tank, for the end of the dive when it's lightest: aluminum +1.5 kg,
    ///   steel -1 kg, carbon composite +2.5 kg; twice that for doubles.
    /// - Water: the density correction from salt (`waterCorrection`).
    public static func estimate(for setup: Setup, bodyWeightKilograms: Double?) -> Estimate {
        let body = bodyWeightKilograms ?? assumedBodyWeightKilograms
        var lines = [Line(item: .suit, kilograms: body * suitShare(setup.suit))]
        if let material = setup.tankMaterial {
            let one: Double = switch material {
            case .aluminum: 1.5
            case .steel: -1
            case .carbon: 2.5
            }
            lines.append(Line(item: .tank, kilograms: setup.isDoubles ? one * 2 : one))
        }
        if setup.water != .salt {
            lines.append(Line(item: .water, kilograms: waterCorrection(from: .salt, to: setup.water, bodyWeightKilograms: bodyWeightKilograms)))
        }
        let total = lines.reduce(0) { $0 + $1.kilograms }
        return Estimate(lines: lines, totalKilograms: rounded(max(0, total)))
    }

    /// The suit's share of body weight (see `estimate`).
    public static func suitShare(_ suit: ExposureSuit?) -> Double {
        guard let suit else { return 0 }
        switch suit.kind {
        case .none, .rashGuard: return 0
        case .shorty: return 0.03
        case .drysuit: return 0.10
        case .semiDry: return max(0.10, wetsuitShare(suit.thicknessMillimeters ?? 7))
        case .wetsuit: return wetsuitShare(suit.thicknessMillimeters ?? 5)
        }
    }

    /// To the nearest 0.5 kg.
    public static func rounded(_ kilograms: Double) -> Double {
        (kilograms * 2).rounded() / 2
    }

    // MARK: Private

    /// 0 % at 0 mm, 5 % at 3 mm, 8 % at 5 mm, 10 % at 7 mm; flat past 7 mm.
    private static func wetsuitShare(_ mm: Double) -> Double {
        let points: [(Double, Double)] = [(0, 0), (3, 0.05), (5, 0.08), (7, 0.10)]
        let t = min(max(mm, 0), 7)
        for (a, b) in zip(points, points.dropFirst()) where t <= b.0 {
            return a.1 + (b.1 - a.1) * (t - a.0) / (b.0 - a.0)
        }
        return 0.10
    }

    /// Same suit (kind, and thickness within 1 mm when both have one), and
    /// the same tank material and doubles when the target has a tank set.
    private static func matches(_ past: Setup, _ target: Setup) -> Bool {
        guard past.suit?.kind == target.suit?.kind else { return false }
        if let a = past.suit?.thicknessMillimeters, let b = target.suit?.thicknessMillimeters, abs(a - b) > 1 { return false }
        if let material = target.tankMaterial {
            guard past.tankMaterial == material, past.isDoubles == target.isDoubles else { return false }
        }
        return true
    }
}
