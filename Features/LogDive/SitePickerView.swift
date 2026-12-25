import SwiftUI
import PelagicKit

/// Choose a dive site: your past sites, sites from the dive site registry,
/// sites near the dive's map pin, or type a new one.
struct SitePickerView: View {
    @Binding var location: DiveLocation
    let sites: PastDiveSites
    /// Called with the place of a site the diver picked, not a typed name.
    var onChoose: (DiveLocation) -> Void = { _ in }
    private var registry: DiveSiteRegistry { env.sites.registry }
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var mySites: [DiverSite] = []
    /// A new site the diver is describing before using it on this dive.
    @State private var addingSite: DiverSite?

    var body: some View {
        NavigationStack {
            List {
                let trimmed = query.trimmingCharacters(in: .whitespaces)
                // A published site of the diver's own is listed under My dive sites.
                let myIDs = Set(mySites.map(\.id))
                let registryMatches = trimmed.isEmpty ? [] : registry.searchSites(trimmed).filter { !myIDs.contains($0.id) }
                let mine = DiverSitesSource(sites: mySites)
                let myMatches = mine.search(trimmed)
                if !trimmed.isEmpty, !sites.sites.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }),
                   !myMatches.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }),
                   !registryMatches.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                    Section {
                        Button {
                            choose(newSite: trimmed)
                        } label: {
                            Label("Add \"\(trimmed)\" as a new site", systemImage: "plus.circle")
                        }
                        Button {
                            var site = DiverSite(name: trimmed, location: location)
                            site.location.operatorName = ""
                            addingSite = site
                        } label: {
                            Label("Add to My Dive Sites…", systemImage: "mappin.and.ellipse")
                        }
                    } footer: {
                        Text("My Dive Sites keeps the pin and details, and can submit the site to the public list.")
                    }
                }
                if !myMatches.isEmpty {
                    Section("My dive sites") {
                        ForEach(myMatches) { site in
                            SiteRow(site: site, distanceMeters: nil) { choose(site) }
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
                let myNames = Set(mySites.map { $0.name.lowercased() })
                let matches = sites.search(trimmed).filter { !myNames.contains($0.name.lowercased()) }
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
            .task(id: env.dives.revision) { mySites = (try? env.dives.diverSites()) ?? [] }
            .sheet(item: $addingSite) { site in
                DiverSiteEditor(site: site) { saved in
                    let operatorName = location.operatorName
                    use(saved.diveLocation, operatorName: operatorName)
                }
            }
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
        var chosen = site.location
        if chosen.coordinate == nil { chosen.coordinate = pin }
        use(chosen, operatorName: operatorName)
    }

    private func choose(_ site: RegistrySite) {
        use(site.location(), operatorName: location.operatorName)
    }

    private func use(_ chosen: DiveLocation, operatorName: String) {
        var chosen = chosen
        chosen.operatorName = operatorName
        location = chosen
        onChoose(chosen)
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
                    Text(count == 1 ? "1 dive" : "\(count) dives").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

#Preview("Sites") {
    @Previewable @State var location = DiveLocation(coordinate: Coordinate(latitude: 10.049, longitude: 120.02))
    SitePickerView(location: $location, sites: PastDiveSites(dives: SampleDives.all))
        .environment(AppEnvironment.preview().withSampleSites())
}

#Preview("No sites yet, dark") {
    @Previewable @State var location = DiveLocation()
    SitePickerView(location: $location, sites: PastDiveSites(dives: []))
        .environment(AppEnvironment.preview(dives: []))
        .preferredColorScheme(.dark)
}
