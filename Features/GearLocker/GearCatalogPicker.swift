import PhotosUI
import SwiftUI
import PelagicKit

/// Picks a model from the gear catalog to fill in a locker item.
struct GearCatalogPicker: View {
    let kind: GearKind
    let onPick: (GearCatalogItem) -> Void
    /// Injected for previews; nil loads the bundled catalog.
    var load: (@Sendable () throws -> GearCatalog)? = nil

    @Environment(\.dismiss) private var dismiss
    /// Optional so previews work without one; metric then.
    @Environment(AppEnvironment.self) private var env: AppEnvironment?
    @State private var state: LoadState = .loading
    @State private var search = ""
    /// Sub-categories and makers the diver opened to browse (keys from
    /// `key(_:)`). Everything starts closed: the list shows sub-categories,
    /// then makers, and each maker's models open under it (Serge, 2026-12-09).
    @State private var opened: Set<String> = []
    /// What the diver closed while searching. Search results start open;
    /// this resets whenever the search text changes.
    @State private var closedWhileSearching: Set<String> = []

    enum LoadState {
        case loading
        case loaded(GearCatalog)
        case failed
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(Self.title(kind))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
        }
        .task { await reload() }
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            ProgressView("Loading models…")
        case .failed:
            ContentUnavailableView {
                Label("Couldn't load the catalog", systemImage: "exclamationmark.triangle")
            } description: {
                Text("You can still type the maker and model yourself.")
            } actions: {
                Button("Try Again") { Task { await reload() } }
                Button("Enter It Myself") { dismiss() }
            }
        case .loaded(let catalog):
            let all = catalog.items(of: kind)
            if all.isEmpty {
                ContentUnavailableView {
                    Label("No models yet", systemImage: "shippingbox")
                } description: {
                    Text("The catalog doesn't cover this kind of gear yet. Type the maker and model yourself.")
                } actions: {
                    Button("Enter It Myself") { dismiss() }
                }
            } else {
                list(catalog)
            }
        }
    }

    private func list(_ catalog: GearCatalog) -> some View {
        let groups = catalog.browse(search, kind: kind)
        let searching = !search.trimmingCharacters(in: .whitespaces).isEmpty
        return List {
            // The search field is the list's first section, above the
            // makers (Serge asked for it there, not in the navigation bar).
            Section {
                CatalogSearchField(text: $search, prompt: Self.searchPrompt(kind))
            }
            if groups.isEmpty {
                ContentUnavailableView.search(text: search)
            }
            ForEach(groups) { group in
                if let category = group.category {
                    // BCDs: one section per sub-category that opens and closes,
                    // its makers inside.
                    let open = isOpen(Self.key(category), searching: searching)
                    Section {
                        if open { content(of: group, searching: searching) }
                    } header: {
                        CategoryHeader(category: category, count: group.count, open: open) {
                            toggle(Self.key(category), searching: searching)
                        }
                    }
                } else {
                    Section { content(of: group, searching: searching) }
                }
            }
            Section {
                Button("Not listed? Enter it myself") { dismiss() }
            } footer: {
                Text("Warranty is filled in only where the maker publishes it. Check your manual for service intervals.")
            }
        }
        .onChange(of: search) { closedWhileSearching = [] }
    }

    /// Inside a sub-category: its uses (tanks), each opening to makers, or
    /// the makers directly.
    @ViewBuilder
    private func content(of group: GearCatalog.Group, searching: Bool) -> some View {
        if group.hasUses {
            ForEach(group.subgroups) { sub in
                let key = Self.key(group, sub)
                let open = isOpen(key, searching: searching)
                UseRow(title: Self.useTitle(sub.use), count: sub.count, open: open) {
                    toggle(key, searching: searching)
                }
                if open {
                    makers(sub.makers, keyPrefix: key, indent: 12, searching: searching)
                }
            }
        } else {
            makers(group.makers, keyPrefix: group.id, indent: 0, searching: searching)
        }
    }

    /// Each maker as a row that opens to show its models. A maker listed
    /// without models (cameras, housings, lights) is picked straight away.
    @ViewBuilder
    private func makers(_ makers: [GearCatalog.Maker], keyPrefix: String, indent: CGFloat, searching: Bool) -> some View {
        ForEach(makers) { maker in
            if maker.items.count == 1, let only = maker.items.first, only.makerOnly {
                makerOnlyRow(only).padding(.leading, indent)
            } else {
                makerWithModels(maker, keyPrefix: keyPrefix, indent: indent, searching: searching)
            }
        }
    }

    @ViewBuilder
    private func makerWithModels(_ maker: GearCatalog.Maker, keyPrefix: String, indent: CGFloat, searching: Bool) -> some View {
        let key = "maker:\(keyPrefix)|\(maker.name)"
        let open = isOpen(key, searching: searching)
        let models = maker.items.filter { !$0.makerOnly }
        MakerRow(name: maker.name, count: models.count, open: open) {
            toggle(key, searching: searching)
        }
        .padding(.leading, indent)
        if open {
            ForEach(models) { row($0, showMaker: false).padding(.leading, indent + 12) }
        }
    }

    /// A maker without models, e.g. "Sony": picking it fills the maker only.
    private func makerOnlyRow(_ maker: GearCatalogItem) -> some View {
        Button {
            onPick(maker)
            dismiss()
        } label: {
            HStack(spacing: 8) {
                Text(maker.manufacturer)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Text("You type the model")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .accessibilityHint(Text("Fills in the maker. You type the model."))
    }

    static func key(_ category: GearCatalogItem.Category) -> String { "category:\(category.rawValue)" }
    static func key(_ group: GearCatalog.Group, _ sub: GearCatalog.Subgroup) -> String { "use:\(group.id)|\(sub.id)" }

    static func useTitle(_ use: GearCatalogItem.Use?) -> String {
        switch use {
        case .backGas: String(localized: "Back gas")
        case .stage: String(localized: "Stage & deco")
        case .pony: String(localized: "Pony & bailout")
        case nil: String(localized: "Other")
        }
    }

    private var units: UnitPreferences { env?.preferences.units ?? .metric }

    private func isOpen(_ key: String, searching: Bool) -> Bool {
        searching ? !closedWhileSearching.contains(key) : opened.contains(key)
    }

    private func toggle(_ key: String, searching: Bool) {
        withAnimation(.snappy) {
            if searching {
                if closedWhileSearching.remove(key) == nil { closedWhileSearching.insert(key) }
            } else {
                if opened.remove(key) == nil { opened.insert(key) }
            }
        }
    }

    private func row(_ model: GearCatalogItem, showMaker: Bool) -> some View {
        Button {
            onPick(model)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                GearCatalogArtwork(model: model, kind: model.kind, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.model).foregroundStyle(.primary)
                    if showMaker {
                        Text(model.manufacturer).font(.caption).foregroundStyle(.secondary)
                    }
                    if let spec = Self.tankSpecText(model, units: units) {
                        Text(spec).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                Spacer()
                if let connection = model.connection {
                    ConnectionPill(connection: connection)
                }
            }
        }
    }

    /// "11.1 L · 207 bar" (pressure in the diver's unit), or nil when the
    /// catalog has neither value.
    static func tankSpecText(_ model: GearCatalogItem, units: UnitPreferences) -> String? {
        var parts: [String] = []
        if let liters = model.waterCapacityLiters {
            parts.append(liters.formatted(.number.precision(.fractionLength(0...1))) + " L")
        }
        if let bar = model.workingPressureBar {
            parts.append(Formatting.ratedPressure(bar, units))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func reload() async {
        state = .loading
        let load = self.load ?? { try GearCatalog.loadBundled() }
        do {
            let catalog = try await Task.detached { try load() }.value
            state = .loaded(catalog)
        } catch {
            state = .failed
        }
    }

    static func title(_ kind: GearKind) -> LocalizedStringKey {
        switch kind {
        case .computer: "Choose Your Computer"
        case .bcd: "Choose Your BCD"
        case .regulator: "Choose Your Regulator"
        case .tank: "Choose Your Tank"
        case .suit: "Choose Your Suit"
        case .camera: "Choose Your Camera Gear"
        case .mask: "Choose Your Mask"
        case .fins: "Choose Your Fins"
        default: "Choose a Model"
        }
    }

    static func searchPrompt(_ kind: GearKind) -> LocalizedStringKey {
        switch kind {
        case .bcd: "Search BCDs, wings, backplates"
        case .regulator: "Search regulators, stages, octopuses"
        case .tank: "Search tanks, e.g. AL80 or HP100"
        case .suit: "Search wetsuits, semi-drys, drysuits"
        case .camera: "Search cameras, housings, lights"
        case .mask: "Search masks"
        case .fins: "Search fins"
        default: "Search maker or model"
        }
    }
}

/// Heading of a sub-category: tap to open or close it.
private struct CategoryHeader: View {
    let category: GearCatalogItem.Category
    let count: Int
    let open: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Text(Self.title(category))
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text("\(count)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(.secondary.opacity(0.15), in: Capsule())
                    .foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tint)
                    .rotationEffect(.degrees(open ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .textCase(nil)
        .accessibilityLabel(Text(Self.title(category)))
        .accessibilityValue(Text(open ? "Open, \(count) models" : "Closed, \(count) models"))
        .accessibilityHint(Text(open ? "Closes the list" : "Opens the list"))
    }

    static func title(_ category: GearCatalogItem.Category) -> String {
        GearCatalogSection.categoryName(category)
    }
}

/// A use inside a tank material (Back gas, Stage & deco, Pony & bailout):
/// tap to show or hide its makers.
private struct UseRow: View {
    let title: String
    let count: Int
    let open: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Spacer()
                Text("\(count)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tint)
                    .rotationEffect(.degrees(open ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(open ? "Open, \(count) models" : "Closed, \(count) models"))
        .accessibilityHint(Text(open ? "Hides the makers" : "Shows the makers"))
    }
}

/// A maker in the picker: tap to show or hide its models.
private struct MakerRow: View {
    let name: String
    let count: Int
    let open: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Text(name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Text("\(count)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tint)
                    .rotationEffect(.degrees(open ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(name))
        .accessibilityValue(Text(open ? "Open, \(count) models" : "Closed, \(count) models"))
        .accessibilityHint(Text(open ? "Hides the models" : "Shows the models"))
    }
}

/// A search field that sits in the list as its first row.
private struct CatalogSearchField: View {
    @Binding var text: String
    var prompt: LocalizedStringKey = "Search maker or model"

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
                    .buttonStyle(.borderless)
            }
        }
    }
}

/// The model's photo when we have a licensed one, otherwise an icon for
/// its kind: for computers a watch for wrist-worn models and a gauge for
/// the rest, the BCD vest for BCDs, wings, backplates and other systems,
/// a regulator for regulators, and a cylinder for tanks.
struct GearCatalogArtwork: View {
    let model: GearCatalogItem?
    /// The locker item's kind, used when no model is picked yet.
    var kind: GearKind = .computer
    var size: CGFloat = 56
    /// The diver's icon color; nil uses the app tint.
    var color: GearColor? = nil
    /// Gauges: picks the gauge or transmitter icon.
    var gaugeType: GaugeType? = nil

    private var tint: Color { color?.color ?? .accentColor }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .fill(color?.tile ?? tint.opacity(0.14))
            if let photo = model?.photo, let image = UIImage(named: photo.path) {
                Image(uiImage: image).resizable().scaledToFit().padding(size * 0.08)
            } else {
                icon
                    .font(.system(size: size * 0.45, weight: .medium))
                    .foregroundStyle(tint)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var icon: some View {
        switch model?.kind ?? kind {
        case .computer:
            Image(systemName: Self.symbol(model?.formFactor))
        case .bcd:
            Image("GearBCD").resizable().scaledToFit().padding(size * 0.24)
        case .suit:
            Image("GearWetsuit").resizable().scaledToFit().padding(size * 0.24)
        case .regulator:
            Image("GearRegulator").resizable().scaledToFit().padding(size * 0.22)
        case .tank:
            Image("GearTank").resizable().scaledToFit().padding(size * 0.22)
        case .gauge:
            Image(systemName: gaugeType == .transmitter ? "antenna.radiowaves.left.and.right" : "gauge.with.dots.needle.67percent")
        case .tech:
            // Two tanks side by side (Serge, 2026-12-10).
            Image("GearDoubles").resizable().scaledToFit().padding(size * 0.2)
        case .mask:
            Image("GearMask").resizable().scaledToFit().padding(size * 0.18)
        case .fins:
            Image("GearFins").resizable().scaledToFit().padding(size * 0.2)
        case .camera:
            Image(systemName: "camera")
        case .other:
            Image(systemName: "shippingbox")
        }
    }

    /// Worn on the wrist (watch-style, wrist units, and models whose form
    /// isn't recorded, which are wrist units) get the watch icon; consoles,
    /// mask HUDs and handsets get the gauge (Serge's call, 2026-12-08).
    static func symbol(_ form: GearCatalogItem.FormFactor?) -> String {
        switch form {
        case .watch, .wrist, nil: "watch.analog"
        case .console, .hud, .handset: "gauge.with.dots.needle.67percent"
        }
    }
}

struct ConnectionPill: View {
    let connection: GearCatalogItem.Connection

    var body: some View {
        Label(Self.title(connection), systemImage: Self.symbol(connection))
            .font(.caption2.weight(.semibold))
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(.secondary.opacity(0.15), in: Capsule())
            .foregroundStyle(.secondary)
    }

    static func title(_ connection: GearCatalogItem.Connection) -> LocalizedStringKey {
        switch connection {
        case .ble: "Bluetooth"
        case .cable: "Cable"
        case .file: "File import"
        case .none: "No download"
        }
    }

    static func symbol(_ connection: GearCatalogItem.Connection) -> String {
        switch connection {
        case .ble: "dot.radiowaves.left.and.right"
        case .cable: "cable.connector"
        case .file: "doc"
        case .none: "nosign"
        }
    }
}

/// In the gear editor: pick a model from the catalog, or show the one picked.
struct GearCatalogSection: View {
    @Environment(AppEnvironment.self) private var env: AppEnvironment?
    @Binding var item: GearLockerItem
    var catalog: GearCatalog = .bundled
    @State private var picking = false

    private var picked: GearCatalogItem? { item.catalogItemID.flatMap(catalog.item(id:)) }

    var body: some View {
        if !catalog.items(of: item.kind).isEmpty || picked != nil {
            Section {
                if let picked {
                    HStack(spacing: 14) {
                        GearCatalogArtwork(model: picked, kind: item.kind, color: item.specs.iconColor)
                        VStack(alignment: .leading, spacing: 4) {
                            if picked.makerOnly {
                                Text(picked.manufacturer).font(.headline)
                                Text(item.model.isEmpty ? String(localized: "Type the model below") : item.model)
                                    .font(.subheadline).foregroundStyle(.secondary)
                            } else {
                                Text(picked.model).font(.headline)
                                Text(picked.manufacturer).font(.subheadline).foregroundStyle(.secondary)
                            }
                            if let connection = picked.connection { ConnectionPill(connection: connection) }
                        }
                    }
                    .padding(.vertical, 4)
                    if let notes = picked.notes {
                        Text(notes).font(.footnote).foregroundStyle(.secondary)
                    }
                    if let category = picked.category {
                        LabeledContent(picked.kind == .tank ? "Material" : "Type", value: Self.categoryName(category))
                    }
                    if let spec = GearCatalogPicker.tankSpecText(picked, units: env?.preferences.units ?? .metric) {
                        LabeledContent("Size", value: spec)
                    }
                    if let source = picked.sources.first {
                        Link(destination: source) {
                            Label(Self.sourceTitle(picked), systemImage: "arrow.up.right.square")
                        }
                        .font(.footnote)
                    }
                    if let photo = picked.photo {
                        Text("Photo: \(photo.credit), \(photo.license)").font(.caption2).foregroundStyle(.secondary)
                    }
                    Button(picked.makerOnly ? "Choose a Different Maker" : "Choose a Different Model") { picking = true }
                        .sheet(isPresented: $picking) { picker }
                } else {
                    Button {
                        picking = true
                    } label: {
                        Label(Self.findTitle(item.kind), systemImage: "magnifyingglass")
                    }
                    .sheet(isPresented: $picking) { picker }
                }
            } footer: {
                if picked == nil {
                    Text(Self.footer(item.kind))
                }
            }
        }
    }

    // The sheet hangs off the one button that opens it. On a Section it was
    // copied onto every row, so with a model picked (several rows) the
    // copies fought and closed the whole editor sheet.
    private var picker: some View {
        GearCatalogPicker(kind: item.kind) { model in
            withAnimation { item = GearCatalogAutofill.apply(model, to: item, catalog: catalog) }
        }
    }

    static func sourceTitle(_ model: GearCatalogItem) -> LocalizedStringKey {
        switch model.kind {
        case .tank: "Where the size comes from"
        case .suit, .camera, .mask, .fins: model.makerOnly ? "Where this maker comes from" : "Where this model comes from"
        default: "Maker's warranty terms"
        }
    }

    static func footer(_ kind: GearKind) -> LocalizedStringKey {
        switch kind {
        case .tank: "Fills in the maker, model, material and size. You can change anything after."
        case .suit: "Fills in the maker, model and type. You can change anything after."
        case .camera: "Fills in the maker and type, and the model for action cameras. For other cameras, housings, lights and accessories, type the model yourself."
        default: "Fills in the maker, model and warranty. You can change anything after."
        }
    }

    static func findTitle(_ kind: GearKind) -> LocalizedStringKey {
        switch kind {
        case .computer: "Find Your Computer"
        case .bcd: "Find Your BCD, Wing or Backplate"
        case .regulator: "Find Your Regulator"
        case .tank: "Find Your Tank"
        case .suit: "Find Your Suit"
        case .camera: "Find Your Camera Gear"
        case .mask: "Find Your Mask"
        case .fins: "Find Your Fins"
        default: "Find Your Model"
        }
    }

    static func categoryName(_ category: GearCatalogItem.Category) -> String {
        switch category {
        case .bcd: String(localized: "BCD (all-in-one)")
        case .wing: String(localized: "Wing")
        case .backplate: String(localized: "Backplate")
        case .other: String(localized: "Other")
        case .set: String(localized: "Sets (first + second stage)")
        case .firstStage: String(localized: "First stages")
        case .secondStage: String(localized: "Second stages")
        case .octopus: String(localized: "Octopus")
        case .aluminum: String(localized: "Aluminum")
        case .steel: String(localized: "Steel")
        case .composite: String(localized: "Composite")
        case .wetsuit: String(localized: "Wetsuits")
        case .semiDry: String(localized: "Semi-dry")
        case .drysuit: String(localized: "Drysuits")
        case .shorty: String(localized: "Shorties & skins")
        case .actionCamera: String(localized: "Action cameras")
        case .camera: String(localized: "Cameras")
        case .smartphone: String(localized: "Smartphones")
        case .housing: String(localized: "Housings")
        case .lighting: String(localized: "Lighting")
        case .accessory: String(localized: "Accessories")
        }
    }
}

private let previewCatalog = GearCatalog(items: [
    GearCatalogItem(kind: .computer, manufacturer: "Maker A (placeholder)", model: "Wrist 2", connection: .ble, warrantyMonths: 24, notes: "Placeholder warranty note.", sources: [URL(string: "https://example.com")!], isPlaceholder: true),
    GearCatalogItem(kind: .computer, manufacturer: "Maker A (placeholder)", model: "Console 1", formFactor: .console, connection: .cable, isPlaceholder: true),
    GearCatalogItem(kind: .computer, manufacturer: "Maker B (placeholder)", model: "Watch X", formFactor: .watch, connection: .file, isPlaceholder: true),
])

#Preview("Catalog picker") {
    GearCatalogPicker(kind: .computer, onPick: { _ in }, load: { previewCatalog })
}

#Preview("Catalog picker, bundled, dark") {
    GearCatalogPicker(kind: .computer, onPick: { _ in })
        .preferredColorScheme(.dark)
}

#Preview("Catalog picker, loading") {
    GearCatalogPicker(kind: .computer, onPick: { _ in }, load: { Thread.sleep(forTimeInterval: 60); return previewCatalog })
}

#Preview("Catalog picker, error") {
    GearCatalogPicker(kind: .computer, onPick: { _ in }, load: { throw GearCatalog.LoadError.unreadable })
}

private let previewBCDs = GearCatalog(items: [
    GearCatalogItem(kind: .bcd, manufacturer: "Maker A (placeholder)", model: "Jacket 1", category: .bcd, isPlaceholder: true),
    GearCatalogItem(kind: .bcd, manufacturer: "Maker B (placeholder)", model: "Back-inflate 2", category: .bcd, isPlaceholder: true),
    GearCatalogItem(kind: .bcd, manufacturer: "Maker A (placeholder)", model: "Wing 30", category: .wing, isPlaceholder: true),
    GearCatalogItem(kind: .bcd, manufacturer: "Maker A (placeholder)", model: "Steel Plate", category: .backplate, isPlaceholder: true),
    GearCatalogItem(kind: .bcd, manufacturer: "Maker C (placeholder)", model: "Water Ballast", category: .other, isPlaceholder: true),
])

#Preview("BCD picker") {
    GearCatalogPicker(kind: .bcd, onPick: { _ in }, load: { previewBCDs })
}

#Preview("BCD picker, bundled, dark") {
    GearCatalogPicker(kind: .bcd, onPick: { _ in })
        .preferredColorScheme(.dark)
}

#Preview("Catalog picker, empty") {
    GearCatalogPicker(kind: .regulator, onPick: { _ in }, load: { previewCatalog })
}

#Preview("Catalog section, picked") {
    @Previewable @State var item = GearCatalogAutofill.apply(previewCatalog.items[0], to: GearLockerItem(kind: .computer, name: ""), catalog: previewCatalog)
    Form { GearCatalogSection(item: $item, catalog: previewCatalog) }
}

/// Top of the gear editor: the diver's own photo of the item, or the
/// catalog icon until they add one. Maker photos are never used.
struct GearPhotoHeader: View {
    @Environment(AppEnvironment.self) private var env
    @Binding var item: GearLockerItem
    var catalog: GearCatalog = .bundled
    @State private var pickerItem: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var loading = false
    @State private var failed = false

    var body: some View {
        Section {
            VStack(spacing: 10) {
                ZStack {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 120, height: 120)
                            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    } else {
                        GearCatalogArtwork(model: item.catalogItemID.flatMap(catalog.item(id:)), kind: item.kind, size: 120, color: item.specs.iconColor, gaugeType: item.specs.gaugeType)
                    }
                    if loading { ProgressView() }
                }
                HStack(spacing: 16) {
                    PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                        Text(item.photoID == nil ? "Add Your Photo" : "Change Photo")
                    }
                    if item.photoID != nil {
                        Button("Remove", role: .destructive) {
                            item.photoID = nil
                            image = nil
                        }
                    }
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderless)
                if failed {
                    Text("Couldn't use that photo. Try another.").font(.footnote).foregroundStyle(.red)
                }
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        }
        .task(id: item.photoID) { await loadImage() }
        .onChange(of: pickerItem) { _, picked in
            guard let picked else { return }
            Task { await add(picked) }
        }
    }

    private func loadImage() async {
        guard let id = item.photoID else { image = nil; return }
        let url = env.photos.thumbnailURL(for: id)
        image = await Task.detached { UIImage(contentsOfFile: url.path) }.value
    }

    private func add(_ picked: PhotosPickerItem) async {
        loading = true
        failed = false
        defer { loading = false; pickerItem = nil }
        do {
            guard let data = try await picked.loadTransferable(type: Data.self) else { failed = true; return }
            let store = env.photos
            let photo = try await Task.detached { try store.add(imageData: data) }.value
            item.photoID = photo.id
        } catch {
            failed = true
        }
    }
}

#Preview("Gear photo, icon, dark") {
    @Previewable @State var item = GearLockerItem(kind: .computer, name: "Computer", catalogItemID: previewCatalog.items[2].id)
    Form { GearPhotoHeader(item: $item, catalog: previewCatalog) }
        .environment(AppEnvironment.preview())
        .preferredColorScheme(.dark)
}
