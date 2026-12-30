import SwiftUI
import PelagicKit

/// Import dives an Apple Watch saved in Apple Health. Free for everyone.
struct HealthImportView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    enum Phase {
        case intro
        case reading
        case review([HealthDive], duplicates: Int)
        case nothingFound
        case failed(String)
        case done(Int)
    }

    @State private var phase: Phase

    init(phase: Phase = .intro) {
        _phase = State(initialValue: phase)
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Apple Health")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(isDone ? "Done" : "Cancel") { dismiss() }
                    }
                }
        }
    }

    private var isDone: Bool {
        if case .done = phase { true } else { false }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .intro where !env.health.isAvailable:
            ContentUnavailableView("Apple Health isn't available on this device", systemImage: "heart.slash")
        case .intro:
            ContentUnavailableView {
                Label("Dives from your Apple Watch", systemImage: "applewatch")
            } description: {
                Text("\(Brand.appName) finds the dives your watch saved in Apple Health and brings in the depth profile, water temperature, heart rate and place. It never changes anything in Health.")
            } actions: {
                Button("Find My Dives", action: read).buttonStyle(.borderedProminent)
                #if DEBUG
                Button("Add Sample Dives to Health (debug)") {
                    Task {
                        do { try await HealthDebugSeed.add() } catch { phase = .failed(error.localizedDescription) }
                    }
                }
                .font(.footnote)
                #endif
            }
        case .reading:
            ProgressView("Looking for dives…")
        case .review(let found, let duplicates):
            HealthReview(found: found, duplicates: duplicates, units: env.preferences.units, save: save)
        case .nothingFound:
            ContentUnavailableView {
                Label("No dives found", systemImage: "water.waves.slash")
            } description: {
                // Health never says whether reading was allowed, only that there is nothing.
                Text("If your watch has dives, check that \(Brand.appName) may read them: open the Health app, tap your picture, then Privacy, Apps, \(Brand.appName), and turn everything on.")
            } actions: {
                Button("Look Again", action: read)
            }
        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn't read Apple Health", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again", action: read)
            }
        case .done(let count):
            ContentUnavailableView {
                Label(count == 1 ? "Imported 1 dive" : "Imported \(count) dives", systemImage: "checkmark.circle")
            } description: {
                Text(count == 1 ? "It's in your logbook now. Open it to add the site, gear and photos." : "They're in your logbook now. Open one to add the site, gear and photos.")
            } actions: {
                Button("Done") { dismiss() }.buttonStyle(.borderedProminent)
            }
        }
    }

    private func read() {
        phase = .reading
        Task {
            do {
                let found = try await env.health.dives()
                guard !found.isEmpty else { return phase = .nothingFound }
                let new = Set(ImportDeduplication.split(found.map(\.log), existing: try env.dives.allDives()).new.map(\.id))
                phase = .review(found.filter { new.contains($0.id) }.reversed(), duplicates: found.count - new.count)
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    private func save(_ dives: [DiveLog]) {
        do {
            try env.saveImported(DiveImport.forLogging(dives))
            phase = .done(dives.count)
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}

private struct HealthReview: View {
    let found: [HealthDive]
    let duplicates: Int
    let units: UnitPreferences
    let save: ([DiveLog]) -> Void
    @State private var selection: ImportSelection

    init(found: [HealthDive], duplicates: Int, units: UnitPreferences, save: @escaping ([DiveLog]) -> Void) {
        self.found = found
        self.duplicates = duplicates
        self.units = units
        self.save = save
        _selection = State(initialValue: ImportSelection(offered: found.map(\.id), suggested: Set(found.filter(\.isSuggested).map(\.id))))
    }

    private var dives: [HealthDive] { found.filter(\.isSuggested) }
    private var unsure: [HealthDive] { found.filter { !$0.isSuggested } }

    var body: some View {
        List {
            if duplicates > 0 {
                Section {
                    LabeledContent("Already in your logbook", value: "\(duplicates)")
                } footer: {
                    Text("Dives you already have are skipped.")
                }
            }
            if !dives.isEmpty {
                Section {
                    rows(dives)
                } header: {
                    HStack {
                        Text("New dives")
                        Spacer()
                        Button(selection.hasAllSuggested ? "Deselect All" : "Select All") { selection.toggleAllSuggested() }
                            .font(.subheadline)
                            .textCase(nil)
                    }
                } footer: {
                    Text("Only the dives you tick are imported.")
                }
            }
            if !unsure.isEmpty {
                Section {
                    rows(unsure)
                } header: {
                    Text("Maybe not dives")
                } footer: {
                    Text("Short or shallow, so these may be snorkeling. Tick any you want.")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                save(found.filter { selection.contains($0.id) }.map(\.log))
            } label: {
                Text(title).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(selection.chosen.isEmpty)
            .padding()
            .background(.bar)
        }
    }

    private var title: String {
        if found.isEmpty { return String(localized: "Nothing new to import") }
        switch selection.chosen.count {
        case 0: return String(localized: "Tick the dives to import")
        case 1: return String(localized: "Import 1 Dive")
        case let count: return String(localized: "Import \(count) Dives")
        }
    }

    private func rows(_ dives: [HealthDive]) -> some View {
        ForEach(dives) { dive in
            let isChosen = selection.contains(dive.id)
            Button {
                selection.toggle(dive.id)
            } label: {
                HStack {
                    ImportedDiveRow(dive: dive.log, units: units)
                    Spacer()
                    Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                }
                .contentShape(.rect)
            }
            .foregroundStyle(.primary)
            .accessibilityAddTraits(isChosen ? .isSelected : [])
        }
    }
}

private let sampleFound = [
    HealthDive(log: SampleDives.morningReef, isSuggested: true),
    HealthDive(log: SampleDives.afternoonReef, isSuggested: true),
    HealthDive(log: SampleDives.blank, isSuggested: false),
]

#Preview("Intro") {
    HealthImportView().environment(AppEnvironment.preview())
}

#Preview("Reading") {
    HealthImportView(phase: .reading).environment(AppEnvironment.preview())
}

#Preview("Review, dark") {
    HealthImportView(phase: .review(sampleFound, duplicates: 2)).environment(AppEnvironment.preview()).preferredColorScheme(.dark)
}

#Preview("Nothing found") {
    HealthImportView(phase: .nothingFound).environment(AppEnvironment.preview())
}

#Preview("Failed") {
    HealthImportView(phase: .failed("Sample error.")).environment(AppEnvironment.preview())
}

#Preview("Done") {
    HealthImportView(phase: .done(3)).environment(AppEnvironment.preview())
}
