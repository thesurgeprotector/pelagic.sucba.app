import SwiftUI
import PelagicKit

/// Settings > Dive Page: drag cards into the order you like, hide the ones
/// you don't use, and choose the numbers in the stat cards.
struct DivePageSettingsView: View {
    @Binding var layout: DivePageLayout

    var body: some View {
        List {
            Section {
                ForEach(layout.order) { card in
                    Toggle(isOn: Binding(
                        get: { !layout.hiddenCards.contains(card) },
                        set: { layout.setCard(card, visible: $0) }
                    )) {
                        Label(Self.title(card), systemImage: Self.symbol(card))
                    }
                }
                .onMove { layout.moveCards(from: $0, to: $1) }
            } header: {
                Text("Cards")
            } footer: {
                Text("Drag to reorder. The map and title always stay at the top.")
            }

            Section {
                ForEach(layout.stats) { stat in
                    Label(Self.title(stat), systemImage: Self.symbol(stat))
                }
                .onMove { layout.moveStats(from: $0, to: $1) }
                .onDelete { offsets in
                    for stat in offsets.map({ layout.stats[$0] }) { layout.setStat(stat, shown: false) }
                }
                ForEach(layout.hiddenStats) { stat in
                    Button {
                        withAnimation { layout.setStat(stat, shown: true) }
                    } label: {
                        Label {
                            Text("Add \(Text(Self.title(stat)))").foregroundStyle(.primary)
                        } icon: {
                            Image(systemName: "plus.circle.fill").foregroundStyle(.green)
                        }
                    }
                }
            } header: {
                Text("Stat Cards")
            } footer: {
                Text("Tap the red button to remove a stat. Stats with nothing logged are skipped on each dive.")
            }

            Section {
                Button("Reset to Default") { withAnimation { layout = DivePageLayout() } }
                    .disabled(layout == DivePageLayout())
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Dive Page")
        .navigationBarTitleDisplayMode(.inline)
    }

    static func title(_ card: DivePageLayout.Card) -> LocalizedStringKey {
        switch card {
        case .stats: "Stat Cards"
        case .profile: "Profile Chart"
        case .gas: "Tank & Gas"
        case .gear: "Gear"
        case .diveType: "Dive Type"
        case .conditions: "Conditions"
        case .photos: "Photos"
        case .species: "Species"
        case .buddies: "Buddies"
        case .notes: "Notes"
        case .site: "Site"
        }
    }

    static func symbol(_ card: DivePageLayout.Card) -> String {
        switch card {
        case .stats: "square.grid.2x2"
        case .profile: "chart.xyaxis.line"
        case .gas: "gauge.with.dots.needle.67percent"
        case .gear: "backpack"
        case .diveType: "water.waves"
        case .conditions: "cloud.sun"
        case .photos: "photo.on.rectangle.angled"
        case .species: "fish"
        case .buddies: "person.2"
        case .notes: "note.text"
        case .site: "mappin.and.ellipse"
        }
    }

    static func title(_ stat: DivePageLayout.Stat) -> LocalizedStringKey {
        switch stat {
        case .maxDepth: "Max Depth"
        case .diveTime: "Dive Time"
        case .waterTemperature: "Water Temperature"
        case .consumption: "Air Consumption (SAC)"
        case .visibility: "Visibility"
        case .surfaceInterval: "Surface Interval"
        }
    }

    static func symbol(_ stat: DivePageLayout.Stat) -> String {
        switch stat {
        case .maxDepth: "arrow.down.to.line"
        case .diveTime: "clock"
        case .waterTemperature: "thermometer.medium"
        case .consumption: "lungs"
        case .visibility: "eye"
        case .surfaceInterval: "sun.max"
        }
    }
}

#Preview("Dive page settings") {
    @Previewable @State var layout = DivePageLayout()
    NavigationStack { DivePageSettingsView(layout: $layout) }
}

#Preview("Dive page settings, dark") {
    @Previewable @State var layout = DivePageLayout(hiddenCards: [.conditions], stats: [.diveTime, .maxDepth])
    NavigationStack { DivePageSettingsView(layout: $layout) }
        .preferredColorScheme(.dark)
}
