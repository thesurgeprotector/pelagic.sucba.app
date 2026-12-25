import SwiftUI
import PelagicKit

/// Map Settings (gear at the top left of the Map tab): the Profile first,
/// then what the map shows, then the diver's own map lists (Serge, 2026-12-11).
struct MapSettingsView: View {
    private var registry: DiveSiteRegistry { env.sites.registry }
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var dives: [DiveLog] = []
    @State private var editing: MapList?
    @State private var creating = false

    private var layers: Binding<MapLayers> {
        Binding(get: { env.preferences.mapLayers }, set: { env.preferences.mapLayers = $0 })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        ProfileView()
                    } label: {
                        HStack(spacing: 12) {
                            DiverAvatar(size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(env.diver.profile.name.isEmpty ? String(localized: "Your Profile") : env.diver.profile.name)
                                    .font(.headline)
                                Text("Profile, certifications and account").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section {
                    Picker(selection: layers.start) {
                        ForEach(GlobeStart.allCases, id: \.self) { Text($0.title).tag($0) }
                    } label: {
                        Label("Start On", systemImage: "globe")
                    }
                } header: {
                    Text("Globe")
                } footer: {
                    Text("Your dives glow green, your map lists in their own colour, dive site lists orange, and planned dives blue.")
                }

                Section {
                    Toggle(isOn: layers.showMyDives) {
                        Label("My Dives", systemImage: "fish.fill")
                    }
                    ForEach(registry.lists) { list in
                        Toggle(isOn: siteListBinding(list.id)) {
                            Label {
                                Text(list.shortTitle)
                                Text("\(registry.sites(inList: list.id).count) sites")
                            } icon: {
                                Image(systemName: "star")
                            }
                        }
                        .disabled(layers.wrappedValue.showAllSites)
                    }
                    let submitted = registry.submittedSites.count
                    if submitted > 0 {
                        Toggle(isOn: siteListBinding(MapLayers.submittedSitesID)) {
                            Label {
                                Text("Added by Divers")
                                Text("\(submitted) sites")
                            } icon: {
                                Image(systemName: "person.2")
                            }
                        }
                        .disabled(layers.wrappedValue.showAllSites)
                    }
                    Toggle(isOn: layers.showAllSites) {
                        Label("All Dive Sites", systemImage: "water.waves")
                    }
                } header: {
                    Text("Show on Map")
                } footer: {
                    Text("A site on several lists shows once, with every list on its page. All Dive Sites includes every list. \(registry.sites.count) sites so far; more are added as divers submit them.")
                }

                Section {
                    // Rows by id, not by index binding: deleting a row with an
                    // index binding crashed (index out of range).
                    ForEach(env.preferences.mapLayers.lists) { list in
                        MapListRow(list: list, count: list.dives(from: dives).count,
                                   isShown: shownBinding(for: list.id)) { editing = list }
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { env.preferences.mapLayers.lists[$0].id }
                        env.preferences.mapLayers.lists.removeAll { ids.contains($0.id) }
                    }
                    Button {
                        creating = true
                    } label: {
                        Label("New Map List", systemImage: "plus.circle")
                    }
                } header: {
                    Text("My Map Lists")
                } footer: {
                    Text("Build a list from dives you pick, from gear (every dive it was used on) or from tags. Its dives get their own pin color.")
                }

                Section {
                    NavigationLink {
                        DiveSitesView(registry: registry)
                    } label: {
                        Label("Browse Dive Sites", systemImage: "list.bullet")
                    }
                }
            }
            .navigationTitle("Map Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $creating) {
                MapListEditor(list: MapList(name: "", color: nextColor), isNew: true) { saved in
                    layers.wrappedValue.lists.append(saved)
                } delete: {}
            }
            .sheet(item: $editing) { list in
                MapListEditor(list: list, isNew: false) { saved in
                    if let index = layers.wrappedValue.lists.firstIndex(where: { $0.id == saved.id }) {
                        layers.wrappedValue.lists[index] = saved
                    }
                } delete: {
                    layers.wrappedValue.lists.removeAll { $0.id == list.id }
                }
            }
            .task(id: env.dives.revision) {
                do { dives = try env.dives.allDives() } catch { dives = [] }
            }
        }
    }

    private func siteListBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { env.preferences.mapLayers.showsSiteList(id) },
            set: { env.preferences.mapLayers.setSiteList(id, shown: $0) }
        )
    }

        private func shownBinding(for id: UUID) -> Binding<Bool> {
        Binding(
            get: { env.preferences.mapLayers.lists.first { $0.id == id }?.isShown ?? false },
            set: { shown in
                if let index = env.preferences.mapLayers.lists.firstIndex(where: { $0.id == id }) {
                    env.preferences.mapLayers.lists[index].isShown = shown
                }
            }
        )
    }

    /// The first color no list uses yet.
    private var nextColor: MapListColor {
        let used = Set(env.preferences.mapLayers.lists.map(\.color))
        return MapListColor.allCases.first { !used.contains($0) } ?? .purple
    }
}

private struct MapListRow: View {
    let list: MapList
    let count: Int
    @Binding var isShown: Bool
    let edit: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: edit) {
                HStack(spacing: 12) {
                    Circle().fill(list.color.color).frame(width: 14, height: 14)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(list.name).foregroundStyle(.primary)
                        Text(count == 1 ? String(localized: "1 dive") : String(localized: "\(count) dives"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            Toggle("Show \(list.name)", isOn: $isShown).labelsHidden()
        }
    }
}

#Preview("Map settings") {
    let env = AppEnvironment.preview()
    env.preferences.mapLayers.lists = [MapList(name: "Night dives (sample)", tags: ["night"], color: .indigo)]
    return MapSettingsView().environment(env)
}

#Preview("Map settings, no lists, dark") {
    let env = AppEnvironment.preview(dives: [])
    env.preferences.mapLayers = MapLayers()
    return MapSettingsView().environment(env).preferredColorScheme(.dark)
}

extension GlobeAppearance {
    var title: String {
        switch self {
        case .day: String(localized: "Day")
        case .night: String(localized: "Night")
        }
    }
}

extension GlobeStart {
    var title: String {
        switch self {
        case .latestDive: String(localized: "Latest Dive")
        case .northAmerica: String(localized: "North America")
        case .southAmerica: String(localized: "South America")
        case .europe: String(localized: "Europe")
        case .africa: String(localized: "Africa")
        case .asia: String(localized: "Asia")
        case .australia: String(localized: "Australia & Oceania")
        case .northPacific: String(localized: "North Pacific (Guam)")
        case .southPacific: String(localized: "South Pacific (Fiji)")
        case .indianOcean: String(localized: "Indian Ocean (Maldives)")
        case .atlantic: String(localized: "North Atlantic")
        }
    }
}
