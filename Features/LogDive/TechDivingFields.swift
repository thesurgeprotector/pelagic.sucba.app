import SwiftUI
import PelagicKit

/// Tech Diving section (Pro): trimix, doubles, stage and deco tanks, deco
/// stops, gradient factors and tech equipment. Without Pro the values stay
/// visible but read-only.
struct TechDivingFields: View {
    @Binding var dive: DiveLog
    let units: UnitPreferences
    let access: FeatureAccess

    var body: some View {
        if !access.canEdit {
            Label("Tech diving is part of \(Brand.proName).", systemImage: "lock.fill")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        Group {
            Toggle("Doubles (twinset)", isOn: primary.tank.isDoubles)
            MixFields(mix: primary.mix)

            ForEach(stageIndices, id: \.self) { index in
                StageTankFields(number: index, tank: $dive.gas.tanks[index], units: units) {
                    dive.gas.tanks.remove(at: index)
                }
            }
            Button("Add stage or deco tank", systemImage: "plus.circle") {
                if dive.gas.tanks.isEmpty { dive.gas.tanks = [TankUse()] }
                dive.gas.tanks.append(TankUse(tank: TankPreset.preset(id: "al40")?.spec ?? TankSpec(), mix: .nitrox(50)))
            }

            DecoStopsEditor(stops: $dive.details.decoStops, units: units)

            LabeledContent("Gradient factors") {
                HStack(spacing: 4) {
                    TextField("Low", value: $dive.tech.gradientFactorLow, format: .number)
                        .frame(maxWidth: 44)
                    Text("/").foregroundStyle(.secondary)
                    TextField("High", value: $dive.tech.gradientFactorHigh, format: .number)
                        .frame(maxWidth: 44)
                }
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
            }
            ListEditor(title: "Tech equipment", items: $dive.tech.equipment, placeholder: "Add item (reel, spare mask, scooter…)")
        }
        .disabled(!access.canEdit)
    }

    private var primary: Binding<TankUse> {
        Binding(get: { dive.gas.primary ?? TankUse() }, set: { dive.gas.primary = $0 })
    }

    /// Tanks after the first (back gas).
    private var stageIndices: [Int] {
        dive.gas.tanks.count > 1 ? Array(1..<dive.gas.tanks.count) : []
    }
}

/// Oxygen and helium percentages for any mix.
private struct MixFields: View {
    @Binding var mix: GasMix

    var body: some View {
        NumberField(title: "Oxygen", value: percent(\.oxygen), suffix: "%", placeholder: "21", fractionDigits: 0)
        NumberField(title: "Helium", value: percent(\.helium), suffix: "%", placeholder: "0", fractionDigits: 0)
    }

    private func percent(_ keyPath: WritableKeyPath<GasMix, Double>) -> Binding<Double?> {
        Binding(
            get: { mix[keyPath: keyPath] * 100 },
            set: { if let v = $0 { mix[keyPath: keyPath] = min(100, max(0, v)) / 100 } }
        )
    }
}

private struct StageTankFields: View {
    let number: Int
    @Binding var tank: TankUse
    let units: UnitPreferences
    let remove: () -> Void

    var body: some View {
        HStack {
            Text("Stage \(number)").font(.subheadline.bold())
            Spacer()
            Button("Remove", role: .destructive, action: remove)
                .font(.subheadline)
                .buttonStyle(.borderless)
        }
        TankPicker(spec: $tank.tank, units: units)
        MixFields(mix: $tank.mix)
        MeasureField(title: "Start pressure", value: $tank.startPressureBar, kind: .pressure, units: units)
        MeasureField(title: "End pressure", value: $tank.endPressureBar, kind: .pressure, units: units)
    }
}

private struct DecoStopsEditor: View {
    @Binding var stops: [DecoStop]
    let units: UnitPreferences

    var body: some View {
        Text("Deco stops").font(.subheadline.bold())
        ForEach(stops.indices, id: \.self) { index in
            HStack {
                MeasureField(title: "Depth", value: depth(index), kind: .length, units: units)
                MinutesField(title: "Time", seconds: time(index))
                Button {
                    stops.remove(at: index)
                } label: {
                    Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("Remove stop"))
            }
        }
        Button("Add deco stop", systemImage: "plus.circle") {
            let next = (stops.last?.depthMeters).map { max(3, $0 - 3) } ?? 6
            stops.append(DecoStop(depthMeters: next, durationSeconds: 60))
        }
    }

    private func depth(_ index: Int) -> Binding<Double?> {
        Binding(get: { stops.indices.contains(index) ? stops[index].depthMeters : nil },
                set: { if let v = $0, stops.indices.contains(index) { stops[index].depthMeters = v } })
    }

    private func time(_ index: Int) -> Binding<TimeInterval?> {
        Binding(get: { stops.indices.contains(index) ? stops[index].durationSeconds : nil },
                set: { if let v = $0, stops.indices.contains(index) { stops[index].durationSeconds = v } })
    }
}

#Preview("Tech, Pro") {
    @Previewable @State var dive = SampleDives.morningReef
    Form { TechDivingFields(dive: $dive, units: .metric, access: .full) }
}

#Preview("Tech, read-only, dark") {
    @Previewable @State var dive = SampleDives.morningReef
    Form { TechDivingFields(dive: $dive, units: .metric, access: .readOnly) }
        .preferredColorScheme(.dark)
}
