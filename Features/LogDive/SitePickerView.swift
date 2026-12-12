import SwiftUI
import PelagicKit

/// Choose a dive site: your past sites, sites from the dive site registry,
/// sites near the dive's map pin, or type a new one.
struct SitePickerView: View {
    @Binding var location: DiveLocation
    let sites: PastDiveSites
    var registry: DiveSiteRegistry = .bundled
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List {
                let trimmed = query.trimmingCharacters(in: .whitespaces)
                let registryMatches = trimmed.isEmpty ? [] : registry.searchSites(trimmed)
                if !trimmed.isEmpty, !sites.sites.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }),
                   !registryMatches.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                    Section {
                        Button {
                            choose(newSite: trimmed)
                        } label: {
                            Label("Add \"\(trimmed)\" as a new site", systemImage: "plus.circle")
                        }
                    }
                }
                if let pin = location.coordinate, trimmed.isEmpty {
                    let nearby = sites.nearest(to: pin, limit: 5, radiusMeters: 50_000)
                    if !nearby.isEmpty {
                        Section("Near your map pin") {
                            ForEach(nearby, id: \.site.id) { entry in
                                SiteRow(site: entry.site, distanceMeters: entry.meters) { choose(entry.site) }
                            }
                        }
                    }
                    let yourIDs = Set(sites.sites.compactMap(\.location.siteID))
                    let registryNearby = registry.nearestSites(to: pin, limit: 5, radiusMeters: 50_000).filter { !yourIDs.contains($0.site.id) }
                    if !registryNearby.isEmpty {
                        Section("Dive sites near your pin") {
                            ForEach(registryNearby, id: \.site.id) { entry in
                                Button { choose(entry.site) } label: { RegistrySiteRow(site: entry.site, distanceMeters: entry.meters) }
                            }
                        }
                    }
                }
                let matches = sites.search(trimmed)
                Section {
                    if matches.isEmpty {
                        Text(sites.sites.isEmpty ? "Sites you log will show up here." : "No matching sites.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(matches) { site in
                        SiteRow(site: site, distanceMeters: nil) { choose(site) }
                    }
                } header: {
                    Text("Your sites")
                }
                if !registryMatches.isEmpty {
                    Section {
                        ForEach(registryMatches.prefix(30)) { site in
                            Button { choose(site) } label: { RegistrySiteRow(site: site) }
                        }
                    } header: {
                        Text("Dive sites")
                    } footer: {
                        Text("Choosing a site fills in its place and map pin. You can still edit them.")
                    }
                } else if trimmed.isEmpty {
                    Section {
                    } footer: {
                        Text("Search \(registry.sites.count) dive sites by name, island or country, or drop a map pin to see sites near it.")
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search or type a new site")
            .navigationTitle("Dive Site")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if !location.siteName.isEmpty {
                    ToolbarItem(placement: .bottomBar) {
                        Button("Clear Site", role: .destructive) {
                            location = DiveLocation(operatorName: location.operatorName)
                            dismiss()
                        }
                    }
                }
            }
        }
    }

    private func choose(_ site: DiveSiteOption) {
        let operatorName = location.operatorName
        let pin = location.coordinate
        location = site.location
        location.operatorName = operatorName
        if location.coordinate == nil { location.coordinate = pin }
        dismiss()
    }

    private func choose(_ site: RegistrySite) {
        let operatorName = location.operatorName
        location = site.location()
        location.operatorName = operatorName
        dismiss()
    }

    private func choose(newSite name: String) {
        location.siteName = name
        location.siteID = nil
        dismiss()
    }
}

private struct SiteRow: View {
    let site: DiveSiteOption
    let distanceMeters: Double?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(site.name).foregroundStyle(.primary)
                    let place = site.location.placeDescription
                    if !place.isEmpty {
                        Text(place).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let distanceMeters {
                    Text(Measurement(value: distanceMeters, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if case .pastDive(let count) = site.origin {
                    Text("\(count) dives").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

#Preview("Sites") {
    @Previewable @State var location = DiveLocation(coordinate: Coordinate(latitude: 10.049, longitude: 120.02))
    SitePickerView(location: $location, sites: PastDiveSites(dives: SampleDives.all))
}

#Preview("No sites yet, dark") {
    @Previewable @State var location = DiveLocation()
    SitePickerView(location: $location, sites: PastDiveSites(dives: []))
        .preferredColorScheme(.dark)
}
