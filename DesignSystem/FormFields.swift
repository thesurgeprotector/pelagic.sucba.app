import SwiftUI
import PelagicKit

/// A numeric field that shows and accepts the user's units and writes the
/// metric value back. Empty means "not logged".
struct MeasureField: View {
    let title: LocalizedStringKey
    @Binding var value: Double?
    let kind: MeasureKind
    let units: UnitPreferences
    /// One-tap "most used" value, shown as a chip when the field is empty
    /// or different.
    var suggestion: Double? = nil
    /// A tank's rated pressure: psi shows to the nearest 100. The stored
    /// value only changes when the diver types.
    var ratedPressure = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            LabeledContent(title) {
                HStack(spacing: 4) {
                    TextField("–", value: displayBinding, format: .number.precision(.fractionLength(0...(kind == .pressure ? 0 : 1))))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                    Text(units.symbol(for: kind))
                        .foregroundStyle(.secondary)
                }
            }
            if let suggestion, value != suggestion {
                SuggestionChip(label: Text(Formatting.measure(suggestion, kind, units))) {
                    value = suggestion
                }
            }
        }
    }

    private var displayBinding: Binding<Double?> {
        Binding(
            get: { value.map { ratedPressure && kind == .pressure ? units.displayRatedPressure($0) : units.display($0, as: kind) } },
            set: { value = $0.map { units.stored($0, as: kind) } }
        )
    }
}

/// Minutes entry for durations stored in seconds.
struct MinutesField: View {
    let title: LocalizedStringKey
    @Binding var seconds: TimeInterval?
    /// Shown while empty, such as a time that will be worked out.
    var placeholder: String? = nil

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField(placeholder ?? "–", value: minutes, format: .number.precision(.fractionLength(0)))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                Text("min").foregroundStyle(.secondary)
            }
        }
    }

    private var minutes: Binding<Double?> {
        Binding(get: { seconds.map { $0 / 60 } }, set: { seconds = $0.map { $0 * 60 } })
    }
}

/// A picker over an optional enum, with a "Not set" option.
struct OptionalPicker<Value: Hashable & CaseIterable>: View where Value.AllCases: RandomAccessCollection {
    let title: LocalizedStringKey
    @Binding var selection: Value?
    let label: (Value) -> String

    var body: some View {
        Picker(title, selection: $selection) {
            Text("Not set").tag(Value?.none)
            ForEach(Value.allCases, id: \.self) { value in
                Text(label(value)).tag(Value?.some(value))
            }
        }
    }
}

/// Small capsule button: "Most used: 4 kg".
struct SuggestionChip: View {
    let label: Text
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "sparkles")
                Text("Most used:")
                label
            }
            .font(.caption)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.tint.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.tint)
        .accessibilityHint("Fills in your most used value")
    }
}

#Preview("Fields") {
    @Previewable @State var depth: Double? = 18.3
    @Previewable @State var weight: Double? = nil
    @Previewable @State var minutes: TimeInterval? = 3000
    Form {
        MeasureField(title: "Max depth", value: $depth, kind: .length, units: .metric)
        MeasureField(title: "Weight", value: $weight, kind: .weight, units: .imperial, suggestion: 4)
        MinutesField(title: "Duration", seconds: $minutes)
    }
}

#Preview("Fields, dark") {
    @Previewable @State var weight: Double? = nil
    Form {
        MeasureField(title: "Weight", value: $weight, kind: .weight, units: .metric, suggestion: 4)
    }
    .preferredColorScheme(.dark)
}

/// A plain number with a fixed suffix (L, mm, %), for values that do not
/// change with the user's units.
struct NumberField: View {
    let title: LocalizedStringKey
    @Binding var value: Double?
    let suffix: String
    var placeholder: String = "–"
    var fractionDigits = 1

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField(placeholder, value: $value, format: .number.precision(.fractionLength(0...fractionDigits)))
                    .keyboardType(fractionDigits == 0 ? .numberPad : .decimalPad)
                    .multilineTextAlignment(.trailing)
                Text(suffix).foregroundStyle(.secondary)
            }
        }
    }
}
