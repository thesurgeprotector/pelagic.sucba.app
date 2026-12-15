import SwiftUI
import PelagicKit

/// "Likely here this month": the top 10 species likely (then possible) at
/// the dive's place in its month, across every group. Tap one to add it to
/// the dive's species; the next one moves up. Hidden when the place has no list.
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
                // Only Possible species (no reports here this month): say so.
                Text(entries.contains { $0.likelihood == .likely } ? "Likely here this month" : "Possible here this month")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                FlowLayout {
                    ForEach(entries) { entry in
                        Button {
                            withAnimation(.snappy) { save(LikelySpecies.toggling(entry.profile, on: dive)) }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "plus.circle")
                                    .foregroundStyle(.tint)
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
                            .background(Color(.tertiarySystemFill), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(Text("Adds it to the species you saw"))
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
