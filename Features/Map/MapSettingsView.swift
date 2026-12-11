import SwiftUI
import PelagicKit

/// Map Settings (gear at the top left of the Map tab): the Profile first,
/// then what the map shows, then the diver's own map lists (Serge, 2026-12-11).
struct MapSettingsView: View {
    var registry: DiveSiteRegistry = .bundled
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
                    Toggle(isOn: layers.showMyDives) {
                        Label("My Dives", systemImage: "fish.fill")
                    }
                    Toggle(isOn: layers.showTop100) {
                        Label("Top 100 Dive Sites", systemImage: "star")
                    }
                    .disabled(layers.wrappedValue.showAllSites)
                    Toggle(isOn: layers.showAllSites) {
                        Label("All Dive Sites", systemImage: "water.waves")
                    }
                } header: {
                    Text("Show on Map")
                } footer: {
                    Text("All Dive Sites includes the top 100. \(registry.sites.count) sites so far; more are added as divers submit them.")
                }

                Section {
                    ForEach(layers.lists) { $list in
                        MapListRow(list: $list, count: list.dives(from: dives).count) { editing = list }
                    }
                    .onDelete { layers.wrappedValue.lists.remove(atOffsets: $0) }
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
                MapListEditor(list: MapList(name: "", color: nextColor), isNew: true, dives: dives) { saved in
                    layers.wrappedValue.lists.append(saved)
                } delete: {}
            }
            .sheet(item: $editing) { list in
                MapListEditor(list: list, isNew: false, dives: dives) { saved in
                    if let index = layers.wrappedValue.lists.firstIndex(where: { $0.id == saved.id }) {
                        layers.wrappedValue.lists[index] = saved
                    }
                } delete: {
                    layers.wrappedValue.lists.removeAll { $0.id == list.id }
                }
            }
            .task(id: env.dives.revision) { dives = (try? env.dives.allDives()) ?? [] }
        }
    }

    /// The first color no list uses yet.
    private var nextColor: MapListColor {
        let used = Set(env.preferences.mapLayers.lists.map(\.color))
        return MapListColor.allCases.first { !used.contains($0) } ?? .purple
    }
}

private struct MapListRow: View {
    @Binding var list: MapList
    let count: Int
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
            Toggle("Show \(list.name)", isOn: $list.isShown).labelsHidden()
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
