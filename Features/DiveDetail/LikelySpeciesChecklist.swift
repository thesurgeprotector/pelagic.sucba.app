import SwiftUI
import PelagicKit

/// "Likely here this month": species likely or possible at the dive's
/// place in its month, across every group. Tap one to tick it off as seen,
/// tap again to untick. Hidden when the place has no list.
struct LikelySpeciesChecklist: View {
    let dive: DiveLog
    let otherDives: [DiveLog]
    var database: SpeciesDatabase = .bundled
    let save: (DiveLog) -> Void

    private var entries: [SpeciesSiteList.Entry] {
        LikelySpecies.list(for: dive, otherDives: otherDives, database: database)
    }

    var body: some View {
        let entries = entries
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Likely here this month")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                FlowLayout {
                    ForEach(entries) { entry in
                        let seen = dive.species.contains { $0.speciesID == entry.profile.id }
                        Button {
                            save(LikelySpecies.toggling(entry.profile, on: dive))
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: seen ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(seen ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                                Text(entry.profile.commonName)
                                if entry.likelihood == .possible {
                                    Text("Possible")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .font(.subheadline)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(seen ? AnyShapeStyle(.tint.opacity(0.14)) : AnyShapeStyle(Color(.tertiarySystemFill)), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(seen ? .isSelected : [])
                    }
                }
            }
        }
    }
}

#Preview("Likely species") {
    ScrollView {
        Card(title: "Species", systemImage: "fish") {
            LikelySpeciesChecklist(dive: SampleDives.morningReef, otherDives: SampleDives.all) { _ in }
            Text("Empty when the dive has no place with a species list.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
    }
    .background(Color(.systemGroupedBackground))
}

#Preview("Likely species, dark") {
    ScrollView {
        Card(title: "Species", systemImage: "fish") {
            LikelySpeciesChecklist(dive: SampleDives.morningReef, otherDives: SampleDives.all) { _ in }
        }
        .padding()
    }
    .background(Color(.systemGroupedBackground))
    .preferredColorScheme(.dark)
}
