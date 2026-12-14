import SwiftUI
import PelagicKit

/// The weight calculator (Serge, 2026-12-14): a starting weight from body
/// weight, suit, tank and water, with each part shown, and what the
/// diver's own matching dives say. Opened from Gear Settings and from the
/// log form, where "Use" fills the dive's weight.
struct WeightCalculatorView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var setup: WeightCalculator.Setup
    let history: [DiveLog]
    /// Set on the log form: fills the dive's weight and closes.
    var use: ((Double) -> Void)?

    init(setup: WeightCalculator.Setup, history: [DiveLog], use: ((Double) -> Void)? = nil) {
        _setup = State(initialValue: setup)
        self.history = history
        self.use = use
    }

    private var units: UnitPreferences { env.preferences.units }
    private var body_: Double? { env.preferences.gear.bodyWeightKilograms }
    private var estimate: WeightCalculator.Estimate { WeightCalculator.estimate(for: setup, bodyWeightKilograms: body_) }
    private var fromDives: WeightCalculator.Suggestion? {
        WeightCalculator.suggestion(for: setup, history: history, bodyWeightKilograms: body_, estimateWithoutHistory: false)
    }

    var body: some View {
        @Bindable var preferences = env.preferences
        Form {
            Section {
                MeasureField(title: "My body weight", value: $preferences.gear.bodyWeightKilograms, kind: .weight, units: units)
                OptionalPicker(title: "Exposure suit", selection: suitKind, label: Labels.suit)
                if let kind = setup.suit?.kind, [ExposureSuit.Kind.shorty, .wetsuit, .semiDry].contains(kind) {
                    NumberField(title: "Thickness", value: Binding(get: { setup.suit?.thicknessMillimeters }, set: { setup.suit?.thicknessMillimeters = $0 }), suffix: "mm")
                }
                Picker("Water", selection: $setup.water) {
                    ForEach(WaterType.allCases, id: \.self) { Text(Labels.water($0)).tag($0) }
                }
                OptionalPicker(title: "Tank", selection: $setup.tankMaterial, label: Labels.material)
                if setup.tankMaterial != nil {
                    Toggle("Doubles", isOn: $setup.isDoubles)
                }
            } footer: {
                if body_ == nil {
                    Text("Add your body weight for a closer estimate. Until then it assumes \(Formatting.measure(WeightCalculator.assumedBodyWeightKilograms, .weight, units)).")
                }
            }

            if let fromDives {
                Section("From Your Dives") {
                    LabeledContent(basis(fromDives.basis)) {
                        Text(Formatting.measure(fromDives.kilograms, .weight, units)).font(.headline)
                    }
                    if let use {
                        Button("Use \(Formatting.measure(fromDives.kilograms, .weight, units))") { use(fromDives.kilograms); dismiss() }
                    }
                }
            }

            Section {
                ForEach(Array(estimate.lines.enumerated()), id: \.offset) { _, line in
                    LabeledContent(title(line.item), value: signed(line.kilograms))
                }
                LabeledContent("Starting weight") {
                    Text(Formatting.measure(estimate.totalKilograms, .weight, units)).font(.headline)
                }
                if let use {
                    Button("Use \(Formatting.measure(estimate.totalKilograms, .weight, units))") { use(estimate.totalKilograms); dismiss() }
                }
            } header: {
                Text("Rule of Thumb")
            } footer: {
                Text("A starting point from common rules of thumb, not a measured value: suit as a share of body weight, the tank near empty, and less weight in fresh water. Always do a weight check: with a near-empty tank and an empty BCD you should float at eye level.")
            }
        }
        .navigationTitle("Weight Calculator")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var suitKind: Binding<ExposureSuit.Kind?> {
        Binding(
            get: { setup.suit?.kind },
            set: { kind in setup.suit = kind.map { ExposureSuit(kind: $0, thicknessMillimeters: setup.suit?.thicknessMillimeters) } }
        )
    }

    private func title(_ item: WeightCalculator.Line.Item) -> LocalizedStringKey {
        switch item {
        case .suit: "Suit"
        case .tank: setup.isDoubles ? "Tanks (near empty)" : "Tank (near empty)"
        case .water: "Water"
        }
    }

    private func signed(_ kg: Double) -> String {
        let text = Formatting.measure(abs(kg), .weight, units)
        return kg < 0 ? "−\(text)" : "+\(text)"
    }

    private func basis(_ basis: WeightCalculator.Basis) -> String {
        switch basis {
        case .sameSetup(_, let date):
            String(localized: "Same setup, \(date.formatted(date: .abbreviated, time: .omitted))")
        case .waterAdjusted(_, let date, let from, _):
            String(localized: "\(Labels.water(from)) water dive, \(date.formatted(date: .abbreviated, time: .omitted)), corrected")
        case .estimated:
            String(localized: "Estimate")
        }
    }
}

#Preview("Calculator") {
    NavigationStack {
        WeightCalculatorView(setup: .init(suit: ExposureSuit(kind: .wetsuit, thicknessMillimeters: 5), water: .salt, tankMaterial: .aluminum), history: SampleDives.all)
    }
    .environment(AppEnvironment.preview())
}

#Preview("Calculator, no dives, dark") {
    NavigationStack {
        WeightCalculatorView(setup: .init(), history: []) { _ in }
    }
    .environment(AppEnvironment.preview(units: .imperial))
    .preferredColorScheme(.dark)
}
