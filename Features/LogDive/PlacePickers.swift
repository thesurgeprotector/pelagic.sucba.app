import SwiftUI
import CoreLocation
import PelagicKit

/// Country dropdown: every country and territory, with its flag.
struct CountryPicker: View {
    @Binding var location: DiveLocation
    @State private var open = false

    var body: some View {
        Button {
            open = true
        } label: {
            LabeledContent("Country") {
                if let country = location.resolvedCountry() {
                    Text(verbatim: "\(country.flag) \(country.name)")
                } else if let typed = location.country, !typed.isEmpty {
                    Text(typed)
                } else {
                    Text("Choose").foregroundStyle(.secondary)
                }
            }
        }
        .foregroundStyle(.primary)
        .sheet(isPresented: $open) {
            CountryListSheet(selected: location.resolvedCountry()?.code) { location.setCountry($0) }
        }
    }
}

struct CountryListSheet: View {
    let selected: String?
    let choose: (Country?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var countries: [Country] = Countries.all()

    private var shown: [Country] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return countries }
        return countries.filter { $0.name.localizedStandardContains(query) || $0.code.caseInsensitiveCompare(query) == .orderedSame }
    }

    var body: some View {
        NavigationStack {
            List {
                if shown.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
                ForEach(shown) { country in
                    Button {
                        choose(country)
                        dismiss()
                    } label: {
                        HStack {
                            Text(verbatim: country.flag)
                            Text(country.name).foregroundStyle(.primary)
                            Spacer()
                            if country.code == selected { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                    }
                    .accessibilityAddTraits(country.code == selected ? .isSelected : [])
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search countries and territories")
            .navigationTitle("Country")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if selected != nil {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("Clear") {
                            choose(nil)
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}

/// State / province / region: a dropdown of the country's list, with
/// "Other…" to type one. A text field when the country has no list.
struct StatePicker: View {
    @Binding var location: DiveLocation
    @State private var open = false

    private var country: Country? { location.resolvedCountry() }
    private var states: [Subdivision] { country.map { Subdivisions.list(for: $0.code) } ?? [] }

    var body: some View {
        if let country, !states.isEmpty {
            Button {
                open = true
            } label: {
                LabeledContent("State / region") {
                    Text(location.stateOrRegion ?? String(localized: "Choose"))
                        .foregroundStyle(location.stateOrRegion == nil ? .secondary : .primary)
                }
            }
            .foregroundStyle(.primary)
            .sheet(isPresented: $open) {
                StateListSheet(country: country, states: states, selected: location.stateOrRegion) {
                    location.stateOrRegion = $0
                }
            }
        } else {
            TextField("State / region", text: Binding(
                get: { location.stateOrRegion ?? "" },
                set: { location.stateOrRegion = $0.isEmpty ? nil : $0 }
            ))
        }
    }
}

struct StateListSheet: View {
    let country: Country
    let states: [Subdivision]
    let selected: String?
    let choose: (String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var typing = false
    @State private var typed = ""
    @FocusState private var focused: Bool

    private var shown: [Subdivision] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return states }
        return states.filter { $0.name.localizedStandardContains(query) || $0.shortCode.caseInsensitiveCompare(query) == .orderedSame }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(shown) { state in
                        Button {
                            choose(state.name)
                            dismiss()
                        } label: {
                            HStack {
                                Text(state.name).foregroundStyle(.primary)
                                Spacer()
                                if state.name == selected { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }
                        }
                        .accessibilityAddTraits(state.name == selected ? .isSelected : [])
                    }
                    Button {
                        typed = search
                        typing = true
                        focused = true
                    } label: {
                        Label("Other…", systemImage: "plus.circle")
                    }
                } header: {
                    Text(verbatim: "\(country.flag) \(country.name)")
                }
                if typing {
                    Section {
                        TextField("Type a state, province or region", text: $typed)
                            .focused($focused)
                            .submitLabel(.done)
                            .onSubmit(useTyped)
                        Button("Use This", action: useTyped)
                            .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
            .navigationTitle("State / region")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if selected != nil {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("Clear") {
                            choose(nil)
                            dismiss()
                        }
                    }
                }
            }
        }
    }

    private func useTyped() {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        choose(trimmed)
        dismiss()
    }
}

/// Apple's geocoder, wrapped so the results cross back as plain values.
/// Offline it simply finds nothing; logging never waits on it.
enum PlaceGeocoder {
    struct Hit: Sendable, Equatable {
        let coordinate: Coordinate
        let query: String
    }

    /// Country, state and city at a map pin.
    nonisolated static func place(at coordinate: Coordinate) async -> GeocodedPlace? {
        let geocoder = CLGeocoder()
        let point = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let mark = try? await geocoder.reverseGeocodeLocation(point).first else { return nil }
        return GeocodedPlace(countryCode: mark.isoCountryCode, country: mark.country, stateOrRegion: mark.administrativeArea, city: mark.locality,
                             area: mark.areasOfInterest?.first ?? mark.inlandWater ?? mark.subLocality)
    }

    /// The first query, most precise first, that the geocoder can place.
    nonisolated static func firstMatch(_ queries: [String]) async -> Hit? {
        for query in queries {
            if Task.isCancelled { return nil }
            let geocoder = CLGeocoder()
            if let found = try? await geocoder.geocodeAddressString(query).first?.location {
                return Hit(coordinate: Coordinate(latitude: found.coordinate.latitude, longitude: found.coordinate.longitude), query: query)
            }
        }
        return nil
    }
}

#Preview("Country and state") {
    @Previewable @State var location = DiveLocation(country: "United States", stateOrRegion: "Florida", countryCode: "US")
    Form {
        CountryPicker(location: $location)
        StatePicker(location: $location)
    }
}

#Preview("Territory without states, dark") {
    @Previewable @State var location = DiveLocation(countryCode: "KY")
    Form {
        CountryPicker(location: $location)
        StatePicker(location: $location)
    }
    .preferredColorScheme(.dark)
}

#Preview("Empty") {
    @Previewable @State var location = DiveLocation()
    Form {
        CountryPicker(location: $location)
        StatePicker(location: $location)
    }
}

#Preview("Country list") {
    CountryListSheet(selected: "BS") { _ in }
}

#Preview("State list, dark") {
    StateListSheet(country: Country(code: "US", name: "United States"), states: Subdivisions.list(for: "US"), selected: "Florida") { _ in }
        .preferredColorScheme(.dark)
}
