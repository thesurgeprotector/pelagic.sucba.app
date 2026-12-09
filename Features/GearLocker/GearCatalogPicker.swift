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
    @State private var state: LoadState = .loading
    @State private var search = ""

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
        let results = catalog.search(search, kind: kind)
        return List {
            // The search field is the list's first section, above the
            // makers (Serge asked for it there, not in the navigation bar).
            Section {
                CatalogSearchField(text: $search)
            }
            if search.trimmingCharacters(in: .whitespaces).isEmpty {
                ForEach(catalog.manufacturers(of: kind), id: \.self) { maker in
                    Section(maker) {
                        ForEach(results.filter { $0.manufacturer == maker }) { row($0) }
                    }
                }
            } else if results.isEmpty {
                ContentUnavailableView.search(text: search)
            } else {
                ForEach(results) { row($0) }
            }
            Section {
                Button("Not listed? Enter it myself") { dismiss() }
            } footer: {
                Text("Warranty is filled in only where the maker publishes it. Check your manual for service intervals.")
            }
        }
    }

    private func row(_ model: GearCatalogItem) -> some View {
        Button {
            onPick(model)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                GearCatalogArtwork(model: model, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.model).foregroundStyle(.primary)
                    Text(model.manufacturer).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let connection = model.connection {
                    ConnectionPill(connection: connection)
                }
            }
        }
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
        kind == .computer ? "Choose Your Computer" : "Choose a Model"
    }
}

/// A search field that sits in the list as its first row.
private struct CatalogSearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search maker or model", text: $text)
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

/// The model's photo when we have a licensed one, otherwise a watch icon
/// for wrist-worn models and a gauge for the rest.
struct GearCatalogArtwork: View {
    let model: GearCatalogItem?
    var size: CGFloat = 56

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .fill(.tint.opacity(0.12))
            if let photo = model?.photo, let image = UIImage(named: photo.path) {
                Image(uiImage: image).resizable().scaledToFit().padding(size * 0.08)
            } else {
                Image(systemName: Self.symbol(model?.formFactor))
                    .font(.system(size: size * 0.45, weight: .medium))
                    .foregroundStyle(.tint)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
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
    @Binding var item: GearLockerItem
    var catalog: GearCatalog = .bundled
    @State private var picking = false

    private var picked: GearCatalogItem? { item.catalogItemID.flatMap(catalog.item(id:)) }

    var body: some View {
        if !catalog.items(of: item.kind).isEmpty || picked != nil {
            Section {
                if let picked {
                    HStack(spacing: 14) {
                        GearCatalogArtwork(model: picked)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(picked.model).font(.headline)
                            Text(picked.manufacturer).font(.subheadline).foregroundStyle(.secondary)
                            if let connection = picked.connection { ConnectionPill(connection: connection) }
                        }
                    }
                    .padding(.vertical, 4)
                    if let notes = picked.notes {
                        Text(notes).font(.footnote).foregroundStyle(.secondary)
                    }
                    if let source = picked.sources.first {
                        Link(destination: source) {
                            Label("Maker's warranty terms", systemImage: "arrow.up.right.square")
                        }
                        .font(.footnote)
                    }
                    if let photo = picked.photo {
                        Text("Photo: \(photo.credit), \(photo.license)").font(.caption2).foregroundStyle(.secondary)
                    }
                    Button("Choose a Different Model") { picking = true }
                } else {
                    Button {
                        picking = true
                    } label: {
                        Label(item.kind == .computer ? "Find Your Computer" : "Find Your Model", systemImage: "magnifyingglass")
                    }
                }
            } footer: {
                if picked == nil {
                    Text("Fills in the maker, model and warranty. You can change anything after.")
                }
            }
            .sheet(isPresented: $picking) {
                GearCatalogPicker(kind: item.kind) { model in
                    withAnimation { item = GearCatalogAutofill.apply(model, to: item, catalog: catalog) }
                }
            }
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
                        GearCatalogArtwork(model: item.catalogItemID.flatMap(catalog.item(id:)), size: 120)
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
