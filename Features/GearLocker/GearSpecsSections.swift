import SwiftUI
import PelagicKit

// Gear editor sections for the fields only some kinds use (Serge,
// 2026-12-09): icon color for all gear; valve, DIN or yoke, sizes and gas
// for tanks; DIN or yoke for regulators; air integration for computers and
// regulators; the type of a gauge. Logic lives in PelagicKit (`GearSpecs`,
// `TankGas`, `AirIntegration`); these views only show and edit it.

extension GearColor {
    /// Slightly muted next to the system colors, so icons show their color
    /// without shouting (Serge, 2026-12-10). Black is pure black.
    var color: Color {
        switch self {
        case .blue: Color(red: 0.22, green: 0.46, blue: 0.82)
        case .teal: Color(red: 0.24, green: 0.60, blue: 0.64)
        case .green: Color(red: 0.30, green: 0.62, blue: 0.38)
        case .yellow: Color(red: 0.86, green: 0.71, blue: 0.24)
        case .orange: Color(red: 0.88, green: 0.54, blue: 0.24)
        case .red: Color(red: 0.80, green: 0.33, blue: 0.30)
        case .pink: Color(red: 0.84, green: 0.42, blue: 0.56)
        case .purple: Color(red: 0.56, green: 0.41, blue: 0.76)
        case .gray: Color(red: 0.55, green: 0.57, blue: 0.60)
        case .black: .black
        }
    }

    /// The tile behind an icon: a light wash of the color. Black gets a light
    /// gray tile so a black icon still shows in dark mode.
    var tile: Color {
        self == .black ? Color(white: 0.86) : color.opacity(0.14)
    }

    var title: LocalizedStringKey {
        switch self {
        case .blue: "Blue"
        case .teal: "Teal"
        case .green: "Green"
        case .yellow: "Yellow"
        case .orange: "Orange"
        case .red: "Red"
        case .pink: "Pink"
        case .purple: "Purple"
        case .gray: "Gray"
        case .black: "Black"
        }
    }
}

/// Swatches for the icon color. The first swatch is the default color.
struct GearColorRow: View {
    @Binding var color: GearColor?
    /// The color shown when none is chosen (green for a nitrox tank).
    var automatic: GearColor?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Icon Color").font(.subheadline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    swatch(nil, fill: automatic?.color ?? .accentColor, label: "Default")
                    ForEach(GearColor.allCases, id: \.self) { option in
                        swatch(option, fill: option.color, label: option.title)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func swatch(_ option: GearColor?, fill: Color, label: LocalizedStringKey) -> some View {
        Button {
            withAnimation(.snappy) { color = option }
        } label: {
            ZStack {
                Circle().fill(fill).frame(width: 30, height: 30)
                    .overlay { if option == .black { Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1) } }
                if option == nil {
                    Image(systemName: "wand.and.stars").font(.caption.weight(.bold)).foregroundStyle(.white)
                }
                if color == option {
                    Circle().strokeBorder(.primary, lineWidth: 2.5).frame(width: 38, height: 38)
                }
            }
            .frame(width: 40, height: 40)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .accessibilityAddTraits(color == option ? .isSelected : [])
    }
}

extension ValveConnection {
    var title: LocalizedStringKey {
        switch self {
        case .yoke: "Yoke"
        case .din: "DIN"
        }
    }

    /// DIN in the EU, yoke elsewhere, from the phone's region.
    static var phoneRegionDefault: ValveConnection {
        regionalDefault(region: Locale.current.region?.identifier)
    }
}

extension TankValve {
    var title: LocalizedStringKey {
        switch self {
        case .k: "K valve"
        case .h: "H valve"
        case .y: "Y valve"
        }
    }
}

extension GaugeType {
    var name: String {
        switch self {
        case .depth: String(localized: "Depth gauge")
        case .pressure: String(localized: "Pressure gauge")
        case .depthAndPressure: String(localized: "Depth and pressure combo")
        case .transmitter: String(localized: "AI transmitter")
        case .other: String(localized: "Other")
        }
    }
}

/// DIN or yoke, and whether there's an adaptor. Tanks and regulators.
struct ValveConnectionRows: View {
    @Binding var specs: GearSpecs

    var body: some View {
        Picker("Connection", selection: Binding(
            get: { specs.valveConnection ?? .phoneRegionDefault },
            set: { specs.valveConnection = $0 }
        )) {
            ForEach(ValveConnection.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        Toggle("DIN/Yoke Adaptor", isOn: $specs.hasAdaptor)
    }
}

/// Tank: valve, connection, sizes and markings.
struct TankDetailsSection: View {
    @Binding var specs: GearSpecs
    let units: UnitPreferences

    var body: some View {
        Section {
            Picker("Valve", selection: Binding(
                get: { specs.valve ?? .k },
                set: { specs.valve = $0 }
            )) {
                ForEach(TankValve.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            ValveConnectionRows(specs: $specs)
            MeasureField(title: "Working pressure", value: $specs.workingPressureBar, kind: .pressure, units: units, ratedPressure: true)
            NumberField(title: "Water capacity", value: $specs.waterCapacityLiters, suffix: "L")
            TextField("Alloy code", text: $specs.alloyCode)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            TextField("Hydrostatic test number", text: $specs.hydroTestNumber)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
        } header: {
            Text("Tank")
        } footer: {
            Text("Working pressure and size come with the model you pick. Check them against the markings on your tank.")
        }
    }
}

/// Tank: label, nitrox, tech gas rows and maximum operating depth.
struct TankGasSection: View {
    @Binding var specs: GearSpecs
    let units: UnitPreferences
    /// Tech gas is part of the tech diving feature.
    let techAccess: FeatureAccess

    var body: some View {
        Section {
            LabeledContent("Label") {
                TextField("e.g. 7 or EAN32", text: $specs.tankLabel)
                    .multilineTextAlignment(.trailing)
            }
            Toggle(isOn: Binding(get: { specs.nitrox }, set: { on in withAnimation { specs.setNitrox(on) } })) {
                Label("Nitrox", systemImage: "leaf.fill").foregroundStyle(specs.nitrox ? Color.green : Color.primary)
            }
            if specs.nitrox, !specs.techGas {
                percentRow("Oxygen", \.oxygen)
                LabeledContent("Nitrogen", value: percent(specs.gas.nitrogenBalance))
            }
            Toggle("Tech Gas", isOn: Binding(get: { specs.techGas }, set: { on in
                withAnimation { specs.setTechGas(on) }
            }))
            .disabled(!techAccess.canEdit)
            if specs.techGas {
                percentRow("Oxygen", \.oxygen)
                percentRow("Nitrogen", \.nitrogen)
                percentRow("Helium", \.helium)
                percentRow("Argon", \.argon)
                percentRow("Hydrogen", \.hydrogen)
                LabeledContent("Total") {
                    Text(percent(specs.gas.total))
                        .foregroundStyle(specs.gas.addsUp ? Color.secondary : Color.orange)
                        .monospacedDigit()
                }
                if !specs.gas.addsUp, specs.gas.total > 0 {
                    Button("Fill Nitrogen as the Balance") { specs.gas.nitrogen = specs.gas.nitrogenBalance }
                        .font(.subheadline)
                }
            }
            if specs.nitrox || specs.techGas {
                Picker("ppO2 limit", selection: $specs.maxPPO2Bar) {
                    ForEach(TankGas.maxPPO2Choices, id: \.self) { Text(String(format: "%.1f bar", $0)).tag($0) }
                }
            }
            if specs.maxOperatingDepthIsCalculated {
                LabeledContent("Max operating depth") {
                    Text(specs.maxOperatingDepthMeters.map { Formatting.measure($0, .length, units) } ?? "–").monospacedDigit()
                }
            } else {
                MeasureField(title: "Max operating depth", value: $specs.manualMaxDepthMeters, kind: .length, units: units)
            }
        } header: {
            Text("Gas")
        } footer: {
            if specs.maxOperatingDepthIsCalculated {
                Text("Worked out from the oxygen and the ppO2 limit, taking 10 m of sea water as 1 bar. Always check your own analysis and your training's limits.")
            } else {
                Text("Mark the tank nitrox or add tech gas to work out the max operating depth, or type it yourself.")
            }
        }
    }

    private func percentRow(_ title: LocalizedStringKey, _ path: WritableKeyPath<TankGas, Double?>) -> some View {
        NumberField(title: title, value: Binding(
            get: { specs.gas[keyPath: path] },
            set: { specs.gas[keyPath: path] = $0.map { min(100, max(0, $0)) } }
        ), suffix: "%")
    }

    private func percent(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1))) + " %"
    }
}

/// Regulator: DIN or yoke, and adaptor.
/// Regulator: which part it is; DIN or yoke for a first stage or set; and
/// for a second stage or octopus, the first stage or set it's attached to.
struct RegulatorSection: View {
    @Binding var item: GearLockerItem
    let locker: [GearLockerItem]

    private var part: RegulatorPart? { item.specs.regulatorPart }

    var body: some View {
        Section {
            OptionalPicker(title: "Part", selection: $item.specs.regulatorPart, label: \.name)
            if item.meetsTheValve {
                ValveConnectionRows(specs: $item.specs)
            }
            if part?.attaches == true {
                AttachedToPicker(item: $item, locker: locker)
            }
            if part == .firstStage || part == .set {
                ForEach(GearLockerItem.attached(to: item, in: locker)) { child in
                    LabeledContent(child.specs.regulatorPart?.name ?? String(localized: "Attached"), value: child.name)
                }
            }
        } header: {
            Text("Regulator")
        } footer: {
            if part?.attaches == true {
                Text(GearLockerItem.attachTargets(for: item, in: locker).isEmpty
                     ? "Add a first stage or set to your Gear Locker to attach this to it."
                     : "Attached gear counts every dive its first stage or set is on.")
            } else if part == .firstStage || part == .set, !GearLockerItem.attached(to: item, in: locker).isEmpty {
                Text("Second stages and octopuses attached to this.")
            }
        }
        .onChange(of: item.specs.regulatorPart) { _, new in
            if !(new?.attaches ?? false) { item.specs.attachedToID = nil }
            if !RegulatorPart.meetsTheValve(new) {
                item.specs.valveConnection = nil
                item.specs.hasAdaptor = false
                item.specs.airIntegration = false
                item.specs.airIntegrationPartnerID = nil
            }
        }
    }
}

/// BCD: which kind it is, and for a wing or backplate the other half of
/// its kit (Serge, 2026-12-10). Gear attached to it is listed.
struct BCDSection: View {
    @Binding var item: GearLockerItem
    let locker: [GearLockerItem]

    private var part: BCDPart? { item.specs.bcdPart }

    var body: some View {
        Section {
            OptionalPicker(title: "Type", selection: $item.specs.bcdPart, label: \.name)
            if let partner = part?.kitsWith {
                AttachedToPicker(item: $item, locker: locker, title: partner == .backplate ? "Kit with backplate" : "Kit with wing")
            }
            ForEach(GearLockerItem.attached(to: item, in: locker)) { child in
                LabeledContent(child.kind == .bcd ? String(localized: "In kit") : String(localized: "Attached"), value: child.name)
            }
        } header: {
            Text("BCD")
        } footer: {
            if let partner = part?.kitsWith {
                Text(GearLockerItem.attachTargets(for: item, in: locker).isEmpty
                     ? (partner == .backplate ? "Add your backplate to the Gear Locker to make a kit." : "Add your wing to the Gear Locker to make a kit.")
                     : "A kit dives together: this counts every dive the other half is on.")
            } else if !GearLockerItem.attached(to: item, in: locker).isEmpty {
                Text("Gear attached to this counts every dive it's on.")
            }
        }
        .onChange(of: item.specs.bcdPart) { _, new in
            if new?.kitsWith == nil { item.specs.attachedToID = nil }
        }
    }
}

/// Other gear kept on a BCD (Serge, 2026-12-10): a light, knife or SMB
/// clipped on dives with it.
struct OtherAttachSection: View {
    @Binding var item: GearLockerItem
    let locker: [GearLockerItem]

    var body: some View {
        Section {
            AttachedToPicker(item: $item, locker: locker, title: "Attached to BCD")
        } footer: {
            Text(GearLockerItem.attachTargets(for: item, in: locker).isEmpty
                 ? "Add a BCD, wing or backplate to the Gear Locker to attach this to it."
                 : "Attached gear counts every dive its BCD is on.")
        }
    }
}

/// "Attached to": the locker items this one can be kept with.
struct AttachedToPicker: View {
    @Binding var item: GearLockerItem
    let locker: [GearLockerItem]
    var title: LocalizedStringKey = "Attached to"

    var body: some View {
        let targets = GearLockerItem.attachTargets(for: item, in: locker)
        Picker(title, selection: Binding(
            get: { targets.contains { $0.id == item.specs.attachedToID } ? item.specs.attachedToID : nil },
            set: { item.specs.attachedToID = $0 }
        )) {
            Text("Not attached").tag(UUID?.none)
            ForEach(targets) { Text($0.name).tag(Optional($0.id)) }
        }
    }
}

extension BCDPart {
    var name: String {
        switch self {
        case .bcd: String(localized: "BCD (all-in-one)")
        case .wing: String(localized: "Wing")
        case .backplate: String(localized: "Backplate and harness")
        case .other: String(localized: "Other")
        }
    }
}

extension RegulatorPart {
    var name: String {
        switch self {
        case .set: String(localized: "Set (first + second stage)")
        case .firstStage: String(localized: "First stage")
        case .secondStage: String(localized: "Second stage")
        case .octopus: String(localized: "Octopus")
        }
    }
}

/// Computer or regulator: air integration, and the gear on the other end
/// of the transmitter. Saving adds the transmitter under Gauges.
struct AirIntegrationSection: View {
    @Binding var item: GearLockerItem
    let locker: [GearLockerItem]
    /// The catalog model, if picked: says whether the maker lists air integration.
    let model: GearCatalogItem?

    private var partnerKind: GearKind { item.kind == .computer ? .regulator : .computer }
    private var partners: [GearLockerItem] {
        locker.filter { $0.kind == partnerKind && $0.id != item.id && ($0.kind != .regulator || $0.meetsTheValve) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Shown for every regulator, for computers the maker lists as air
    /// integrated, and for computers we know nothing about.
    static func applies(to item: GearLockerItem, model: GearCatalogItem?) -> Bool {
        switch item.kind {
        case .regulator: item.meetsTheValve
        case .computer: model?.airIntegration ?? true || item.specs.airIntegration
        default: false
        }
    }

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { item.specs.airIntegration }, set: { on in withAnimation { item.specs.airIntegration = on } })) {
                Label("Air Integration", systemImage: "antenna.radiowaves.left.and.right")
            }
            if item.specs.airIntegration {
                Picker(item.kind == .computer ? "Transmitter on" : "Sends to", selection: $item.specs.airIntegrationPartnerID) {
                    Text("Not set").tag(UUID?.none)
                    ForEach(partners) { Text($0.name).tag(Optional($0.id)) }
                }
                if let transmitter = AirIntegration.transmitter(for: item, in: locker) {
                    LabeledContent("Transmitter", value: transmitter.name)
                }
            }
        } header: {
            Text("Air Integration")
        } footer: {
            if item.specs.airIntegration {
                Text(item.kind == .computer
                     ? "Saving adds the transmitter to your Gear Locker under Gauges. Picking a regulator is optional; it's linked to this computer too."
                     : "Saving adds the transmitter to your Gear Locker under Gauges. Picking a computer is optional; it's linked to this regulator too.")
            } else if item.kind == .computer, model?.airIntegration == true {
                Text("\(model?.manufacturer ?? "") lists this model as working with a wireless tank transmitter.")
            }
        }
    }
}

/// Gauge: its type, and for a transmitter what it's linked to.
struct GaugeSection: View {
    @Binding var specs: GearSpecs
    let locker: [GearLockerItem]

    var body: some View {
        Section {
            OptionalPicker(title: "Type", selection: $specs.gaugeType, label: \.name)
            if specs.gaugeType == .transmitter {
                LabeledContent("Sends to", value: name(specs.transmitterComputerID))
                LabeledContent("On regulator", value: name(specs.transmitterRegulatorID))
            }
        } header: {
            Text("Gauge")
        } footer: {
            if specs.gaugeType == .transmitter {
                Text("Change these from the computer or the regulator.")
            }
        }
    }

    private func name(_ id: UUID?) -> String {
        id.flatMap { id in locker.first { $0.id == id }?.name } ?? String(localized: "Not set")
    }
}

extension SuitType {
    var name: String {
        switch self {
        case .wetsuit: String(localized: "Wetsuit")
        case .semiDry: String(localized: "Semi-dry")
        case .drysuit: String(localized: "Drysuit")
        case .shorty: String(localized: "Shorty or skin")
        }
    }
}

extension DrysuitShell {
    var name: String {
        switch self {
        case .trilaminate: String(localized: "Trilaminate")
        case .neoprene: String(localized: "Neoprene")
        case .crushedNeoprene: String(localized: "Crushed neoprene")
        case .rubber: String(localized: "Vulcanized rubber")
        case .other: String(localized: "Other")
        }
    }
}

extension DrysuitSeals {
    var name: String {
        switch self {
        case .latex: String(localized: "Latex")
        case .silicone: String(localized: "Silicone")
        case .neoprene: String(localized: "Neoprene")
        case .mixed: String(localized: "Mixed")
        }
    }
}

/// Suit: type, thickness and size; shell and seals for a drysuit.
struct SuitSection: View {
    @Binding var specs: GearSpecs

    var body: some View {
        Section("Suit") {
            OptionalPicker(title: "Type", selection: $specs.suitType, label: \.name)
            if specs.suitType != .drysuit || !specs.suitThickness.isEmpty {
                LabeledContent("Thickness") {
                    HStack(spacing: 4) {
                        TextField("e.g. 7/5", text: $specs.suitThickness)
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                        Text("mm").foregroundStyle(.secondary)
                    }
                }
            }
            LabeledContent("Size") {
                TextField("e.g. MT", text: $specs.suitSize)
                    .multilineTextAlignment(.trailing)
            }
            if specs.suitType == .drysuit {
                OptionalPicker(title: "Shell", selection: $specs.drysuitShell, label: \.name)
                OptionalPicker(title: "Seals", selection: $specs.drysuitSeals, label: \.name)
            }
        }
    }
}

extension CameraGearType {
    var name: String {
        switch self {
        case .actionCamera: String(localized: "Action camera")
        case .camera: String(localized: "Camera")
        case .smartphone: String(localized: "Smartphone")
        case .housing: String(localized: "Housing")
        case .lighting: String(localized: "Strobe or video light")
        case .accessory: String(localized: "Accessory")
        }
    }
}

/// Camera gear: its type. A housing, light or accessory can be linked to a
/// camera (optional); a camera lists what's linked to it, its rig.
struct CameraSection: View {
    @Binding var item: GearLockerItem
    let locker: [GearLockerItem]

    /// Cameras, action cameras and phones in the locker (and untyped camera gear).
    private var cameras: [GearLockerItem] {
        locker.filter { $0.kind == .camera && $0.id != item.id && ($0.specs.cameraType?.takesPictures ?? true) }
    }

    private var rig: [GearLockerItem] {
        locker.filter { $0.kind == .camera && $0.id != item.id && $0.specs.cameraID == item.id }
    }

    private var takesPictures: Bool { item.specs.cameraType?.takesPictures ?? false }

    var body: some View {
        Section {
            OptionalPicker(title: "Type", selection: $item.specs.cameraType, label: \.name)
            if let type = item.specs.cameraType, !type.takesPictures {
                // A camera deleted since reads as "No camera".
                Picker("Used with", selection: Binding(
                    get: { cameras.contains { $0.id == item.specs.cameraID } ? item.specs.cameraID : nil },
                    set: { item.specs.cameraID = $0 }
                )) {
                    Text("No camera").tag(UUID?.none)
                    ForEach(cameras) { Text($0.name).tag(Optional($0.id)) }
                }
            }
            if takesPictures, !rig.isEmpty {
                ForEach(rig) { part in
                    LabeledContent(part.specs.cameraType?.name ?? String(localized: "Camera gear"), value: part.name)
                }
            }
        } header: {
            Text("Camera Gear")
        } footer: {
            if let type = item.specs.cameraType, !type.takesPictures {
                Text(cameras.isEmpty
                     ? "Add a camera to your Gear Locker to link this to it. Linking is optional."
                     : "Optional. The camera lists everything linked to it.")
            } else if takesPictures, !rig.isEmpty {
                Text("Housings, lights and accessories linked to this camera.")
            }
        }
        .onChange(of: item.specs.cameraType) { _, type in
            if type?.takesPictures ?? true { item.specs.cameraID = nil }
        }
    }
}

/// Mask: an optional snorkel kept with it, typed by hand (Serge, 2026-12-10).
struct SnorkelSection: View {
    @Binding var specs: GearSpecs

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { specs.hasSnorkel }, set: { on in withAnimation { specs.hasSnorkel = on } })) {
                Label("Snorkel", systemImage: "plus.circle")
            }
            if specs.hasSnorkel {
                TextField("Snorkel maker", text: $specs.snorkelMaker)
                    .textInputAutocapitalization(.words)
                TextField("Snorkel model", text: $specs.snorkelModel)
                    .textInputAutocapitalization(.words)
            }
        } header: {
            Text("Snorkel")
        } footer: {
            Text("Add the snorkel you keep with this mask.")
        }
    }
}

extension OtherGearCategory {
    var name: String {
        switch self {
        case .protection: String(localized: "Protection")
        case .lights: String(localized: "Dive Lights")
        case .safety: String(localized: "Safety")
        case .tools: String(localized: "Tools")
        case .scooters: String(localized: "Scooters")
        case .bags: String(localized: "Bags & Travel")
        case .other: String(localized: "Other")
        }
    }

    var examples: String {
        switch self {
        case .protection: String(localized: "Boots, hoods, gloves")
        case .lights: String(localized: "Primary, backup and canister lights")
        case .safety: String(localized: "SMBs, reels and spools, compass, first aid")
        case .tools: String(localized: "Knives, cutters, repair kits")
        case .scooters: String(localized: "Diver propulsion vehicles (DPVs)")
        case .bags: String(localized: "Gear bags and travel cases")
        case .other: String(localized: "Anything else")
        }
    }

    /// The name to show for a stored sub-category: built-in ones in the
    /// diver's language, the diver's own as typed.
    static func displayName(_ key: String) -> String {
        OtherGearCategory(rawValue: key)?.name ?? key
    }
}

/// Other gear: which sub-category it goes under. The diver can add their own.
struct OtherCategorySection: View {
    @Binding var specs: GearSpecs
    let locker: [GearLockerItem]
    @State private var adding = false
    @State private var newName = ""
    @FocusState private var typing: Bool

    private var choices: [String] {
        var all = OtherGearCategory.all(in: locker)
        let current = specs.otherCategory.trimmingCharacters(in: .whitespacesAndNewlines)
        if !current.isEmpty, !all.contains(where: { $0.lowercased() == current.lowercased() }) {
            all.insert(current, at: all.count - 1)
        }
        return all
    }

    private var selection: Binding<String> {
        Binding(
            get: {
                let current = specs.otherCategory.trimmingCharacters(in: .whitespacesAndNewlines)
                return choices.first { $0.lowercased() == current.lowercased() } ?? OtherGearCategory.other.rawValue
            },
            set: { specs.otherCategory = $0 == OtherGearCategory.other.rawValue ? "" : $0 }
        )
    }

    var body: some View {
        Section {
            Picker("Category", selection: selection) {
                ForEach(choices, id: \.self) { key in
                    Text(OtherGearCategory.displayName(key)).tag(key)
                }
            }
            if adding {
                HStack {
                    TextField("New category, e.g. Spares", text: $newName)
                        .textInputAutocapitalization(.words)
                        .focused($typing)
                        .submitLabel(.done)
                        .onSubmit(addCategory)
                    Button("Add", action: addCategory)
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                        .buttonStyle(.borderless)
                }
            } else {
                Button("New Category", systemImage: "plus") {
                    withAnimation { adding = true }
                    typing = true
                }
            }
        } header: {
            Text("Category")
        } footer: {
            if let builtIn = OtherGearCategory(rawValue: selection.wrappedValue) {
                Text(builtIn.examples)
            }
        }
    }

    private func addCategory() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        // A name that matches an existing category (any case) picks that one.
        specs.otherCategory = choices.first { $0.lowercased() == name.lowercased() || OtherGearCategory.displayName($0).lowercased() == name.lowercased() } ?? name
        if specs.otherCategory == OtherGearCategory.other.rawValue { specs.otherCategory = "" }
        newName = ""
        withAnimation { adding = false }
    }
}
