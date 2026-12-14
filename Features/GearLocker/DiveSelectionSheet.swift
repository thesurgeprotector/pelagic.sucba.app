import SwiftUI
import PelagicKit

/// "Add Gear to Dives" (Serge, 2026-12-10): every logged dive, newest
/// first, with checkmarks. Several can be chosen at once; dives the gear is
/// already on start checked.
struct DiveSelectionSheet: View {
    let gearName: String
    let dives: [DiveLog]
    @Binding var selection: Set<UUID>
    /// Dives it follows from its kit (its first stage, camera, BCD...).
    var followed: Set<UUID> = []
    var followedName: String?
    /// Replaces the "Add Gear to Dives" title, e.g. for a map list.
    var title: String? = nil
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dateTimePreferences) private var dateTime
    @State private var draft: Set<UUID> = []
    @State private var numbers: [UUID: Int] = [:]
    @State private var search = ""

    private var sorted: [DiveLog] {
        let words = search.lowercased().split(whereSeparator: \.isWhitespace)
        return dives
            .sorted { $0.startTime > $1.startTime }
            .filter { dive in
                guard !words.isEmpty else { return true }
                let hay = [dive.displayTitle ?? "", dive.listLocation ?? "", numbers[dive.id].map { "#\($0)" } ?? ""].joined(separator: " ").lowercased()
                return words.allSatisfy { hay.contains($0) }
            }
    }

    var body: some View {
        NavigationStack {
            List {
                if dives.isEmpty {
                    ContentUnavailableView("No Dives Yet", systemImage: "water.waves", description: Text("Log a dive first, then add gear to it."))
                } else {
                    Section {
                        TextField("Search dives", text: $search)
                            .autocorrectionDisabled()
                    }
                    Section {
                        ForEach(sorted) { dive in
                            Button { toggle(dive.id) } label: { row(dive) }
                        }
                    } footer: {
                        if let followedName, !followed.isEmpty {
                            Text("\(draft.count) of \(dives.count) dives chosen. Dives marked with a link come from \(followedName); untick one to leave this gear off just that dive.")
                        } else {
                            Text("\(draft.count) of \(dives.count) dives chosen.")
                        }
                    }
                }
            }
            .navigationTitle(title ?? (gearName.isEmpty ? String(localized: "Add Gear to Dives") : String(localized: "Add \(gearName) to Dives")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        selection = draft
                        dismiss()
                    }
                }
                if !dives.isEmpty {
                    ToolbarItem(placement: .bottomBar) {
                        Button(draft.count == dives.count ? "Clear All" : "Select All") {
                            draft = draft.count == dives.count ? [] : Set(dives.map(\.id))
                        }
                    }
                }
            }
            .onAppear {
                draft = selection
                numbers = (try? env.dives.numbers(automatic: env.preferences.logAutomation.diveNumbers)) ?? [:]
            }
        }
    }

    private func toggle(_ id: UUID) {
        if draft.contains(id) { draft.remove(id) } else { draft.insert(id) }
    }

    private func row(_ dive: DiveLog) -> some View {
        HStack(spacing: 12) {
            Image(systemName: draft.contains(dive.id) ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(draft.contains(dive.id) ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if let number = numbers[dive.id] {
                        Text(verbatim: "#\(number)").font(.headline.monospacedDigit()).foregroundStyle(.tint)
                    }
                    Text(dive.displayTitle ?? String(localized: "Untitled dive")).font(.headline).foregroundStyle(.primary)
                }
                Text(subtitle(dive)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                if followed.contains(dive.id), let followedName {
                    Label("With \(followedName)", systemImage: "link").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityAddTraits(draft.contains(dive.id) ? .isSelected : [])
    }

    private func subtitle(_ dive: DiveLog) -> String {
        [dateTime.date(dive.startTime, timeZone: dive.timeZone), dive.listLocation ?? ""]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

#Preview("Choose dives") {
    @Previewable @State var selection: Set<UUID> = [SampleDives.all[0].id]
    DiveSelectionSheet(gearName: "Octopus", dives: SampleDives.all, selection: $selection, followed: [SampleDives.all[0].id], followedName: "First stage")
        .environment(AppEnvironment.preview())
}

#Preview("No dives, dark") {
    @Previewable @State var selection: Set<UUID> = []
    DiveSelectionSheet(gearName: "", dives: [], selection: $selection)
        .environment(AppEnvironment.preview(dives: []))
        .preferredColorScheme(.dark)
}
