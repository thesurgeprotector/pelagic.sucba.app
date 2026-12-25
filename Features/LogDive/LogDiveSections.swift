import SwiftUI
import PelagicKit

// The fields inside each collapsible section of the log form. Each view only
// binds to its part of the dive; calculations come from PelagicKit.

struct DetailsFields: View {
    @Binding var details: DiveDetails
    let units: UnitPreferences
    let suggestedTypes: [DiveType]
    /// The diver's own safety stop from Settings, if set.
    var defaultStop: SafetyStop? = nil
    /// Worked out from the previous dive (Settings > Automatic Details),
    /// shown until the diver types their own.
    var autoSurfaceInterval: TimeInterval? = nil

    var body: some View {
        MinutesField(title: "Duration", seconds: $details.durationSeconds)
        MinutesField(title: "Bottom time", seconds: $details.bottomTimeSeconds)
        MeasureField(title: "Max depth", value: $details.maxDepthMeters, kind: .length, units: units)
        MeasureField(title: "Average depth", value: $details.averageDepthMeters, kind: .length, units: units)
        DiveTypePicker(selection: $details.diveTypes, suggested: suggestedTypes)
        if details.diveTypes.contains(.training) {
            CoursePicker(course: $details.course)
        }
        Toggle("Safety stop", isOn: safetyStopOn)
        if details.safetyStop != nil {
            MeasureField(title: "Stop depth", value: stopDepth, kind: .length, units: units)
            MinutesField(title: "Stop time", seconds: stopTime)
        }
        MinutesField(title: "Surface interval", seconds: $details.surfaceIntervalOverrideSeconds)
        if details.surfaceIntervalOverrideSeconds == nil, let autoSurfaceInterval {
            Text("Worked out from your previous dive: \(Formatting.surfaceInterval(autoSurfaceInterval)). Type a time to set it yourself.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var safetyStopOn: Binding<Bool> {
        Binding(
            get: { details.safetyStop != nil },
            set: { details.safetyStop = $0 ? (defaultStop ?? .standard(for: units)) : nil }
        )
    }

    private var stopDepth: Binding<Double?> {
        Binding(get: { details.safetyStop?.depthMeters }, set: { if let v = $0 { details.safetyStop?.depthMeters = v } })
    }

    private var stopTime: Binding<TimeInterval?> {
        Binding(get: { details.safetyStop?.durationSeconds }, set: { if let v = $0 { details.safetyStop?.durationSeconds = v } })
    }
}

/// Multi-select capsules for dive types. Most used types come first.
struct DiveTypePicker: View {
    @Binding var selection: Set<DiveType>
    let suggested: [DiveType]

    private var ordered: [DiveType] {
        suggested + DiveType.allCases.filter { !suggested.contains($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Dive type")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(ordered, id: \.self) { type in
                        let isOn = selection.contains(type)
                        Button(Labels.diveType(type)) {
                            if isOn { selection.remove(type) } else { selection.insert(type) }
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: Capsule())
                        .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
            }
        }
    }
}

struct GasFields: View {
    @Binding var dive: DiveLog
    let units: UnitPreferences
    let suggestions: DiveSuggestions
    /// Settings > Automatic Details > Gas and SAC.
    var showsConsumption = true

    var body: some View {
        if let setup = suggestions.tankSetup, setup != dive.gas.primary?.setup {
            SuggestionChip(label: Text("\(Formatting.tank(setup.tank, units)), \(Formatting.gas(setup.mix))")) {
                tank.wrappedValue.tank = setup.tank
                tank.wrappedValue.mix = setup.mix
            }
        }
        TankPicker(spec: tank.tank, units: units)
        AirNitroxFields(mix: tank.mix)
        MeasureField(title: "Start pressure", value: tank.startPressureBar, kind: .pressure, units: units, suggestion: suggestions.startPressureBar)
        MeasureField(title: "End pressure", value: tank.endPressureBar, kind: .pressure, units: units)
        if showsConsumption {
            ConsumptionRow(result: GasConsumption.forDive(dive), units: units)
        }
    }

    /// The first tank, created on first edit.
    private var tank: Binding<TankUse> {
        Binding(get: { dive.gas.primary ?? TankUse() }, set: { dive.gas.primary = $0 })
    }
}

/// Air or nitrox, and the oxygen share. Trimix shows but is edited under
/// Tech Diving.
struct AirNitroxFields: View {
    @Binding var mix: GasMix

    var body: some View {
        if mix.isRecreational {
            Picker("Gas", selection: isNitrox) {
                Text("Air").tag(false)
                Text("Nitrox (EAN)").tag(true)
            }
            .pickerStyle(.segmented)
            if isNitrox.wrappedValue {
                NumberField(title: "Oxygen", value: oxygenPercent, suffix: "%", placeholder: "32", fractionDigits: 0)
            }
        } else {
            LabeledContent("Gas", value: Formatting.gas(mix))
            Text("Trimix is edited under Tech Diving.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var isNitrox: Binding<Bool> {
        Binding(get: { mix.kind != .air }, set: { mix = $0 ? .nitrox(32) : .air })
    }

    private var oxygenPercent: Binding<Double?> {
        Binding(get: { mix.oxygen * 100 }, set: { if let v = $0 { mix.oxygen = min(100, max(0, v)) / 100 } })
    }
}

/// Pick a tank from the common list, or "Other" to type its size.
struct TankPicker: View {
    @Binding var spec: TankSpec
    let units: UnitPreferences
    var title: LocalizedStringKey = "Tank"
    @State private var typingSize = false

    private enum Choice: Hashable { case none, preset(String), other }

    var body: some View {
        Picker(title, selection: choice) {
            Text("Not set").tag(Choice.none)
            ForEach(TankPreset.all) { preset in
                Text(preset.name).tag(Choice.preset(preset.id))
            }
            Text("Other…").tag(Choice.other)
        }
        if choice.wrappedValue == .other {
            NumberField(title: "Size (water capacity)", value: $spec.waterCapacityLiters, suffix: "L")
            MeasureField(title: "Working pressure", value: $spec.workingPressureBar, kind: .pressure, units: units)
        }
    }

    private var choice: Binding<Choice> {
        Binding(
            get: {
                if typingSize { return .other }
                if let preset = TankPreset.matching(spec) { return .preset(preset.id) }
                if spec.waterCapacityLiters != nil || spec.workingPressureBar != nil { return .other }
                return .none
            },
            set: { newValue in
                let doubles = spec.isDoubles
                switch newValue {
                case .none:
                    typingSize = false
                    spec = TankSpec(isDoubles: doubles)
                case .preset(let id):
                    typingSize = false
                    if var preset = TankPreset.preset(id: id)?.spec {
                        preset.isDoubles = doubles
                        spec = preset
                    }
                case .other:
                    typingSize = true
                    spec.presetID = nil
                }
            }
        )
    }
}

struct ConsumptionRow: View {
    let result: GasConsumption.Result?
    let units: UnitPreferences

    var body: some View {
        if let result {
            LabeledContent("Gas used", value: gasUsed(result))
            LabeledContent("SAC", value: "\(Formatting.measure(result.sacBarPerMinute, .pressure, units))/min")
            if let rmv = result.rmvLitersPerMinute {
                LabeledContent("RMV", value: "\(units.displayVolume(rmv).formatted(.number.precision(.fractionLength(units.volume == .liters ? 0 : 2)))) \(units.volumeSymbol)/min")
            }
        } else {
            Text("Add pressures, duration and average depth to see your air consumption.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func gasUsed(_ result: GasConsumption.Result) -> String {
        let pressure = Formatting.measure(result.usedBar, .pressure, units)
        guard let liters = result.usedLiters else { return pressure }
        return "\(GasUsedRows.volume(liters, units, digits: units.volume == .liters ? 0 : 1)) (\(pressure))"
    }
}

struct EnvironmentFields: View {
    @Binding var environment: DiveEnvironment
    let units: UnitPreferences

    var body: some View {
        Picker("Water", selection: $environment.water) {
            ForEach(WaterType.allCases, id: \.self) { Text(Labels.water($0)).tag(WaterType?.some($0)) }
        }
        .pickerStyle(.segmented)
        MeasureField(title: "Bottom temp", value: $environment.bottomTemperatureCelsius, kind: .temperature, units: units)
        MeasureField(title: "Surface temp", value: $environment.surfaceTemperatureCelsius, kind: .temperature, units: units)
        MeasureField(title: "Air temp", value: $environment.airTemperatureCelsius, kind: .temperature, units: units)
        MeasureField(title: "Visibility", value: $environment.visibilityMeters, kind: .length, units: units)
        OptionalPicker(title: "Current", selection: $environment.current, label: Labels.strength)
        OptionalPicker(title: "Surge", selection: $environment.surge, label: Labels.strength)
        OptionalPicker(title: "Waves", selection: $environment.waves, label: Labels.strength)
        OptionalPicker(title: "Weather", selection: $environment.weather, label: Labels.weather)
        if !environment.autoFilled.isEmpty {
            Label("Some fields were filled from weather data. Change any of them and yours is kept.", systemImage: "cloud.sun")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

/// Gear automations on the log form (Serge, 2026-12-14).
struct GearHelp {
    /// From the diver's dives in the same suit and tank, else most used.
    var weightSuggestion: Double?
    var weightSetup = WeightCalculator.Setup()
    var history: [DiveLog] = []
    /// Tanks on this dive out of inspection or hydro test.
    var tankWarnings: [TankInspections.Status] = []
}

struct GearFields: View {
    @Binding var gear: DiveGear
    let units: UnitPreferences
    let suggestions: DiveSuggestions
    let locker: GearLockerContext
    var help: GearHelp? = nil
    @State private var showingCalculator = false

    var body: some View {
        MeasureField(title: "Weight", value: $gear.weightKilograms, kind: .weight, units: units, suggestion: help?.weightSuggestion ?? suggestions.weightKilograms)
        if let help {
            Button("Weight Calculator", systemImage: "scalemass") { showingCalculator = true }
                .sheet(isPresented: $showingCalculator) {
                    NavigationStack {
                        WeightCalculatorView(setup: help.weightSetup, history: help.history) { gear.weightKilograms = $0 }
                            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { showingCalculator = false } } }
                    }
                }
            ForEach(help.tankWarnings) { warning in
                Label(Self.tankWarning(warning), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        }
        OptionalPicker(title: "Exposure suit", selection: suitKind, label: Labels.suit)
        if let kind = gear.suit?.kind, [ExposureSuit.Kind.shorty, .wetsuit, .semiDry].contains(kind) {
            NumberField(title: "Thickness", value: thickness, suffix: "mm")
        }
        if let suit = suggestions.suit, suit != gear.suit {
            SuggestionChip(label: Text(Labels.suit(suit, units: units))) { gear.suit = suit }
        }
        GearListPicker(title: "Computers", kind: .computer, items: $gear.computers, locker: locker)
        GearPicker(title: "BCD", kind: .bcd, name: $gear.bcd, locker: locker)
        GearPicker(title: "Regulator", kind: .regulator, name: $gear.regulator, locker: locker)
        GearListPicker(title: "Camera(s)", kind: .camera, items: $gear.cameras, locker: locker)
        GearListPicker(title: "Other gear", items: $gear.other, locker: locker)
    }

    private static func tankWarning(_ status: TankInspections.Status) -> String {
        let date = status.dueDate?.formatted(date: .abbreviated, time: .omitted) ?? ""
        return switch status.role {
        case .visualInspection: String(localized: "\(status.item.name): visual inspection was due \(date)")
        case .hydroTest: String(localized: "\(status.item.name): hydro test was due \(date)")
        }
    }

    private var suitKind: Binding<ExposureSuit.Kind?> {
        Binding(
            get: { gear.suit?.kind },
            set: { kind in gear.suit = kind.map { ExposureSuit(kind: $0, thicknessMillimeters: gear.suit?.thicknessMillimeters) } }
        )
    }

    private var thickness: Binding<Double?> {
        Binding(get: { gear.suit?.thicknessMillimeters }, set: { gear.suit?.thicknessMillimeters = $0 })
    }
}

struct LocationFields: View {
    /// Each pick is its own, so choosing the same site again fills it again.
    private struct ChosenSite: Equatable {
        let id = UUID()
        let location: DiveLocation
    }

    @Binding var location: DiveLocation
    let suggestions: DiveSuggestions
    let sites: PastDiveSites
    /// For a form that opens on a place already chosen elsewhere.
    var fillsOnAppear = false
    @State private var pickingPin = false
    @State private var pickingSite = false
    @State private var pickingShop = false
    @Environment(AppEnvironment.self) private var env
    @State private var autofill = PlaceAutofill()
    /// A pin the diver just dropped, waiting for its country and state.
    @State private var droppedPin: Coordinate?
    /// A chosen site, waiting for the parts of its place it lacks.
    @State private var chosenSite: ChosenSite?
    /// The typed place, waiting to drop a pin.
    @State private var typedPlace: [String]?
    @State private var lookingUp = false

    var body: some View {
        Button {
            pickingSite = true
        } label: {
            LabeledContent("Dive site") {
                Text(location.siteName.isEmpty ? String(localized: "Choose") : location.siteName)
                    .foregroundStyle(location.siteName.isEmpty ? .secondary : .primary)
            }
        }
        .foregroundStyle(.primary)
        .sheet(isPresented: $pickingSite) {
            SitePickerView(location: $location, sites: sites) { chosenSite = ChosenSite(location: $0) }
        }
        .onAppear { if fillsOnAppear, chosenSite == nil, !location.siteName.isEmpty { chosenSite = ChosenSite(location: location) } }
        .task(id: chosenSite) { await fillFromSite() }
        CountryPicker(location: $location)
        StatePicker(location: $location)
        LabeledContent("City / town") {
            TextField("City / town", text: optional(\.city), prompt: Text(verbatim: "–")).multilineTextAlignment(.trailing)
        }
        LabeledContent("Area") {
            TextField("Area", text: $location.region, prompt: Text("Island, bay, reef…")).multilineTextAlignment(.trailing)
        }
        // Searched on Apple Maps as you type (Serge, 2026-12-19); a boat
        // or anything not on the map can still be used as typed.
        Button {
            pickingShop = true
        } label: {
            LabeledContent("Dive shop or boat") {
                Text(location.operatorName.isEmpty ? String(localized: "Search") : location.operatorName)
                    .foregroundStyle(location.operatorName.isEmpty ? .secondary : .primary)
            }
        }
        .foregroundStyle(.primary)
        .sheet(isPresented: $pickingShop) {
            ShopSearchSheet(savedShops: env.diver.profile.shops, title: "Dive Shop or Boat",
                            prompt: "Search dive shops, centers and boats", near: location.coordinate) {
                location.operatorName = $0.name
            }
        }
        if location.operatorName.isEmpty, let name = suggestions.operatorName {
            SuggestionChip(label: Text(name)) { location.operatorName = name }
        }
        Button {
            pickingPin = true
        } label: {
            HStack {
                Label(location.coordinate == nil ? "Drop a map pin" : "Move map pin", systemImage: "mappin")
                if lookingUp {
                    Spacer()
                    ProgressView().accessibilityLabel(Text("Finding the place"))
                }
            }
        }
        .sheet(isPresented: $pickingPin) {
            PinPickerView(coordinate: Binding(
                get: { location.coordinate },
                set: { pin in
                    location.coordinate = pin
                    autofill.diverPlacedPin(nil, on: &location)
                    droppedPin = pin
                }
            ))
        }
        .onChange(of: PlaceAutofill.queries(for: location)) { _, queries in
            typedPlace = queries
        }
        .task(id: droppedPin) { await fillFromPin() }
        .task(id: typedPlace) { await placePinFromTypedPlace() }
        if let query = autofill.automaticPinQuery, location.coordinate == autofill.automaticPin {
            Text("Pin placed at \(query). Move it to the exact spot.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// A chosen site fills in country, state, city and area: the registry's
    /// own at once, with no signal, then what the map knows about its pin.
    private func fillFromSite() async {
        guard let chosen = chosenSite?.location else { return }
        let registry = env.sites.registry.site(for: chosen)?.location()
        PlaceAutofill.fillBlanks(of: &location, from: registry, pin: nil)
        guard let pin = location.coordinate, (location.city ?? "").isEmpty || (location.stateOrRegion ?? "").isEmpty || location.region.isEmpty else { return }
        lookingUp = true
        defer { lookingUp = false }
        let place = await PlaceGeocoder.place(at: pin)
        guard !Task.isCancelled, location.coordinate == pin, location.siteName == chosen.siteName else { return }
        PlaceAutofill.fillBlanks(of: &location, from: registry, pin: place)
    }

    /// A dropped pin fills in the country and state the diver hasn't chosen.
    private func fillFromPin() async {
        guard let pin = droppedPin else { return }
        lookingUp = true
        defer { lookingUp = false }
        let place = await PlaceGeocoder.place(at: pin)
        guard !Task.isCancelled, location.coordinate == pin else { return }
        autofill.diverPlacedPin(place, on: &location)
    }

    /// A typed place drops the pin at its most precise part, unless the
    /// diver placed the pin by hand.
    private func placePinFromTypedPlace() async {
        guard let queries = typedPlace, autofill.mayPlacePin(on: location) else { return }
        if queries.isEmpty {
            autofill.clearAutomaticPin(on: &location)
            return
        }
        try? await Task.sleep(for: .seconds(1)) // Wait for typing to pause.
        guard !Task.isCancelled else { return }
        lookingUp = true
        defer { lookingUp = false }
        guard let hit = await PlaceGeocoder.firstMatch(queries), !Task.isCancelled,
              autofill.mayPlacePin(on: location) else { return }
        autofill.placedPin(hit.coordinate, from: hit.query, on: &location)
    }

    private func optional(_ keyPath: WritableKeyPath<DiveLocation, String?>) -> Binding<String> {
        Binding(
            get: { location[keyPath: keyPath] ?? "" },
            set: { location[keyPath: keyPath] = $0.isEmpty ? nil : $0 }
        )
    }
}

struct NotesFields: View {
    @Binding var notes: DiveNotes
    var suggestedTags: [String] = []

    var body: some View {
        RatingPicker(rating: $notes.rating)
        TextField("What did you see? How did it go?", text: $notes.text, axis: .vertical)
            .lineLimit(3...10)
        TagEditor(tags: $notes.tags, suggestions: suggestedTags)
    }
}

struct RatingPicker: View {
    @Binding var rating: Int?

    var body: some View {
        LabeledContent("Rating") {
            HStack(spacing: 6) {
                ForEach(1...5, id: \.self) { star in
                    Button {
                        rating = (rating == star) ? nil : star
                    } label: {
                        Image(systemName: star <= (rating ?? 0) ? "star.fill" : "star")
                            .foregroundStyle(.yellow)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("\(star) stars"))
                }
            }
        }
    }
}

/// Editable list of short strings, with optional one-tap suggestions.
struct ListEditor: View {
    let title: LocalizedStringKey
    @Binding var items: [String]
    let placeholder: LocalizedStringKey
    var suggestions: [String] = []
    @State private var newItem = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
            ForEach(items, id: \.self) { item in
                HStack {
                    Text(item)
                    Spacer()
                    Button {
                        items.removeAll { $0 == item }
                    } label: {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Remove \(item)"))
                }
            }
            TextField(placeholder, text: $newItem)
                .onSubmit(add)
                .submitLabel(.done)
            let unused = suggestions.filter { !items.contains($0) }
            if !unused.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(unused, id: \.self) { name in
                            SuggestionChip(label: Text(name)) { items.append(name) }
                        }
                    }
                }
            }
        }
    }

    private func add() {
        let trimmed = newItem.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !items.contains(trimmed) else { return }
        items.append(trimmed)
        newItem = ""
    }
}
