import SwiftUI
import MapKit
import PelagicKit

/// Apple Maps place search for dive shops and centers. Offline it finds
/// nothing and the diver can still type a name.
@MainActor
enum ShopSearch {
    static func places(matching text: String, near: Coordinate? = nil) async -> [DiveShop] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else { return [] }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = .pointOfInterest
        // Near the dive's pin first, when there is one.
        if let near {
            request.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: near.latitude, longitude: near.longitude),
                                                latitudinalMeters: 80_000, longitudinalMeters: 80_000)
        }
        guard let response = try? await MKLocalSearch(request: request).start() else { return [] }
        return response.mapItems.prefix(15).map { item in
            let mark = item.placemark
            return DiveShop(
                name: item.name ?? query,
                address: mark.title ?? "",
                coordinate: Coordinate(latitude: mark.coordinate.latitude, longitude: mark.coordinate.longitude),
                phone: item.phoneNumber ?? "",
                website: item.url
            )
        }
    }
}

/// "Purchased From" at the bottom of every gear item (Serge, 2026-12-10):
/// the shop, with a small map and pin. Kept off the main dive map.
struct PurchasedFromSection: View {
    @Binding var shop: DiveShop?
    let savedShops: [DiveShop]
    @State private var searching = false

    var body: some View {
        Section {
            if let shop {
                ShopSummary(shop: shop)
                searchButton("Change Shop", systemImage: "arrow.triangle.2.circlepath")
                Button("Remove", role: .destructive) { self.shop = nil }
                    .buttonStyle(.borderless)
            } else {
                searchButton("Choose Shop", systemImage: "storefront")
            }
        } header: {
            Text("Purchased From")
        } footer: {
            Text("Saved to My Shops and Dive Centers in your profile.")
        }
    }

    /// The sheet hangs off the button: on a Form section it closes the Add
    /// Gear sheet underneath.
    private func searchButton(_ title: LocalizedStringKey, systemImage: String) -> some View {
        Button(title, systemImage: systemImage) { searching = true }
            .buttonStyle(.borderless)
            .sheet(isPresented: $searching) {
                ShopSearchSheet(savedShops: savedShops) { shop = $0 }
            }
    }
}

/// A shop's name, address and pin.
struct ShopSummary: View {
    let shop: DiveShop

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(shop.name).font(.headline)
            if !shop.address.isEmpty {
                Text(shop.address).font(.subheadline).foregroundStyle(.secondary)
            }
            if let pin = shop.coordinate {
                let point = CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)
                Map(initialPosition: .region(MKCoordinateRegion(center: point, latitudinalMeters: 1200, longitudinalMeters: 1200)), interactionModes: []) {
                    Marker(shop.name, systemImage: "storefront", coordinate: point)
                }
                .frame(height: 140)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityLabel(Text("Map of \(shop.name)"))
            }
            HStack(spacing: 16) {
                if !shop.phone.isEmpty, let call = URL(string: "tel:\(shop.phone.filter { $0.isNumber || $0 == "+" })") {
                    Link(destination: call) { Label(shop.phone, systemImage: "phone") }
                }
                if let website = shop.website {
                    Link(destination: website) { Label("Website", systemImage: "safari") }
                }
            }
            .font(.subheadline)
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }
}

/// Search as you type: the diver's saved shops first, then Apple Maps
/// places, then the typed name as is.
struct ShopSearchSheet: View {
    let savedShops: [DiveShop]
    var title: LocalizedStringKey = "Purchased From"
    var prompt: LocalizedStringKey = "Search shops and dive centers"
    /// Search near here first (a dive's pin).
    var near: Coordinate? = nil
    let onPick: (DiveShop) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var results: [DiveShop] = []
    @State private var isSearching = false
    @FocusState private var focused: Bool

    private var typed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var saved: [DiveShop] { DiveShops.matching(typed, in: savedShops) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField(prompt, text: $text)
                        .focused($focused)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                }
                if !saved.isEmpty {
                    Section("My Shops and Dive Centers") {
                        ForEach(saved) { shop in row(shop) }
                    }
                }
                if !typed.isEmpty {
                    // First, so it's reachable with the keyboard up.
                    Section {
                        Button("Use “\(typed)”", systemImage: "character.cursor.ibeam") { pick(DiveShop(name: typed)) }
                    } footer: {
                        Text("Saves the name without a map pin.")
                    }
                    Section {
                        if results.isEmpty {
                            if isSearching {
                                HStack { ProgressView(); Text("Searching the map…").foregroundStyle(.secondary) }
                            } else {
                                Text("No places found. Check the spelling, or use the name as typed.")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        ForEach(results) { shop in row(shop) }
                    } header: {
                        Text("On the Map")
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear { focused = true }
            .task(id: typed) {
                results = []
                guard typed.count >= 2 else { isSearching = false; return }
                isSearching = true
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                let found = await ShopSearch.places(matching: typed, near: near)
                guard !Task.isCancelled else { return }
                results = found
                isSearching = false
            }
        }
    }

    private func row(_ shop: DiveShop) -> some View {
        Button { pick(shop) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(shop.name).foregroundStyle(.primary)
                if !shop.address.isEmpty {
                    Text(shop.address).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
    }

    private func pick(_ shop: DiveShop) {
        onPick(shop)
        dismiss()
    }
}

/// Profile > My Shops and Dive Centers: every shop gear was bought from and
/// every operator named on a dive (Serge, 2026-12-10).
struct MyShopsView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var adding = false
    @State private var loadError: String?

    private var shops: [DiveShop] {
        env.diver.profile.shops.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        List {
            if let loadError {
                Section { Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
            if shops.isEmpty {
                ContentUnavailableView {
                    Label("No Shops Yet", systemImage: "storefront")
                } description: {
                    Text("Shops you buy gear from and dive centers you name on your dives show up here.")
                } actions: {
                    Button("Add a Shop") { adding = true }
                }
            } else {
                Section {
                    // Each opens its page, with Edit (Serge, 2026-12-23).
                    ForEach(shops) { shop in
                        NavigationLink {
                            ShopDetailView(shopID: shop.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(shop.name)
                                if !shop.address.isEmpty {
                                    Text(shop.address).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }
                    }
                        .onDelete { offsets in
                            let gone = Set(offsets.map { shops[$0].id })
                            env.diver.update { $0.shops.removeAll { gone.contains($0.id) } }
                        }
                } footer: {
                    Text("A dive center named on a dive comes back while that dive names it.")
                }
            }
        }
        .navigationTitle("My Shops and Dive Centers")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add", systemImage: "plus") { adding = true }
            }
        }
        .sheet(isPresented: $adding) {
            ShopSearchSheet(savedShops: []) { shop in
                env.diver.update { $0.shops = DiveShops.adding(shop, to: $0.shops) }
            }
        }
        .task(id: env.dives.revision) { collect() }
    }

    /// Saves operators named on dives and shops on gear into the profile.
    private func collect() {
        do {
            let current = env.diver.profile.shops
            let collected = DiveShops.collecting(from: try env.dives.allDives(), locker: try env.dives.lockerItems(), into: current)
            if collected != current { env.diver.update { $0.shops = collected } }
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }
}

/// One shop or dive center: its details and map, with Edit.
struct ShopDetailView: View {
    let shopID: UUID
    @Environment(AppEnvironment.self) private var env
    @State private var editing = false

    private var shop: DiveShop? { env.diver.profile.shops.first { $0.id == shopID } }

    var body: some View {
        Group {
            if let shop {
                List {
                    Section { ShopSummary(shop: shop) }
                }
                .navigationTitle(shop.name)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true } }
                }
                .sheet(isPresented: $editing) { ShopEditor(shop: shop) }
            } else {
                ContentUnavailableView("Shop not found", systemImage: "storefront", description: Text("It may have been removed."))
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Edit a shop's name, address, phone and website, or look it up on the
/// map again. A new name carries onto the dives that named the old one.
struct ShopEditor: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    private let original: DiveShop
    @State private var shop: DiveShop
    @State private var website: String
    @State private var searching = false
    @State private var saveError: String?

    init(shop: DiveShop) {
        original = shop
        _shop = State(initialValue: shop)
        _website = State(initialValue: shop.website?.absoluteString ?? "")
    }

    private var trimmedName: String { shop.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                if let saveError {
                    Section { Label(saveError, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }
                Section("Name") {
                    TextField("Shop, dive center or boat", text: $shop.name)
                        .textInputAutocapitalization(.words)
                }
                Section {
                    TextField("Address", text: $shop.address, axis: .vertical)
                    TextField("Phone", text: $shop.phone)
                        .keyboardType(.phonePad)
                    TextField("Website", text: $website)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Details")
                }
                Section {
                    Button(shop.coordinate == nil ? "Find on the Map" : "Find Again on the Map", systemImage: "map") { searching = true }
                        .sheet(isPresented: $searching) {
                            ShopSearchSheet(savedShops: [], title: "Find on the Map", near: shop.coordinate) { found in
                                // Keeps this shop (its id); takes the map's details.
                                shop.address = found.address
                                shop.coordinate = found.coordinate
                                if !found.phone.isEmpty { shop.phone = found.phone }
                                if let site = found.website { website = site.absoluteString }
                                if trimmedName.isEmpty { shop.name = found.name }
                            }
                        }
                    if shop.coordinate != nil {
                        Button("Remove Map Pin", role: .destructive) { shop.coordinate = nil }
                    }
                } footer: {
                    Text("A new name is used on the dives that named this one too.")
                }
            }
            .navigationTitle("Edit Shop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(trimmedName.isEmpty) }
            }
        }
    }

    private func save() {
        var saved = shop
        saved.name = trimmedName
        let typed = website.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.website = typed.isEmpty ? nil : URL(string: typed.contains("://") ? typed : "https://" + typed)
        do {
            let renamed = DiveShops.renaming(original.name, to: saved.name, in: try env.dives.allDives())
            if !renamed.isEmpty { try env.dives.save(renamed) }
            env.diver.update { profile in
                if let index = profile.shops.firstIndex(where: { $0.id == saved.id }) { profile.shops[index] = saved }
            }
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}

#Preview("Shop page") {
    let shop = DiveShop(name: "Sample Dive Shop (placeholder)", address: "1 Harbor Road (placeholder)", coordinate: Coordinate(latitude: 25.0, longitude: -80.4))
    NavigationStack { ShopDetailView(shopID: shop.id) }
        .environment(AppEnvironment.preview(diver: DiverProfile(shops: [shop])))
}

#Preview("Shop editor, dark") {
    ShopEditor(shop: DiveShop(name: "Sample Dive Shop (placeholder)"))
        .environment(AppEnvironment.preview())
        .preferredColorScheme(.dark)
}

#Preview("Purchased from") {
    @Previewable @State var shop: DiveShop? = DiveShop(name: "Sample Dive Shop (placeholder)", address: "1 Harbor Road, Sample Town (placeholder)", coordinate: Coordinate(latitude: 25.0, longitude: -80.4))
    Form { PurchasedFromSection(shop: $shop, savedShops: []) }
}

#Preview("Purchased from, empty, dark") {
    @Previewable @State var shop: DiveShop?
    Form { PurchasedFromSection(shop: $shop, savedShops: []) }
        .preferredColorScheme(.dark)
}

#Preview("Search") {
    ShopSearchSheet(savedShops: [DiveShop(name: "Sample Dive Shop (placeholder)")]) { _ in }
}

#Preview("My shops") {
    NavigationStack { MyShopsView() }
        .environment(AppEnvironment.preview(diver: DiverProfile(shops: [DiveShop(name: "Sample Dive Shop (placeholder)", address: "1 Harbor Road (placeholder)", coordinate: Coordinate(latitude: 25.0, longitude: -80.4))])))
}

#Preview("My shops, empty, dark") {
    NavigationStack { MyShopsView() }
        .environment(AppEnvironment.preview(dives: [], diver: DiverProfile()))
        .preferredColorScheme(.dark)
}
