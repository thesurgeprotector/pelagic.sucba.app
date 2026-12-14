import SwiftUI
import UniformTypeIdentifiers
import PelagicKit

/// Import dives from a file exported by another app or a dive computer's
/// desktop software. Free for everyone.
struct ImportView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    enum Phase {
        case choosing
        case reading(String)
        case preview(fileName: String, result: ImportResult, new: [DiveLog], duplicates: Int)
        case failed(String)
        case done(Int)
    }

    @State private var phase: Phase
    @State private var picking = false

    init(phase: Phase = .choosing) {
        _phase = State(initialValue: phase)
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Import Dives")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(isDone ? "Done" : "Cancel") { dismiss() }
                    }
                }
                .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
                    switch result {
                    case .success(let url): read(url)
                    case .failure(let error): phase = .failed(error.localizedDescription)
                    }
                }
        }
    }

    private var isDone: Bool {
        if case .done = phase { return true }
        return false
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .choosing:
            ContentUnavailableView {
                Label("Bring your dives with you", systemImage: "square.and.arrow.down")
            } description: {
                Text("Choose a file exported from another dive log or your dive computer's app: UDDF, MacDive XML, Subsurface, Garmin FIT or CSV. For Shearwater, export UDDF from Shearwater Cloud.")
            } actions: {
                Button("Choose File") { picking = true }
                    .buttonStyle(.borderedProminent)
            }
        case .reading(let name):
            ProgressView("Reading \(name)…")
        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn't import that file", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Choose Another File") { picking = true }
            }
        case .preview(let fileName, let result, let new, let duplicates):
            ImportPreview(fileName: fileName, result: result, new: new, duplicates: duplicates, units: env.preferences.units) {
                save(new)
            }
        case .done(let count):
            ContentUnavailableView {
                Label("Imported \(count) dives", systemImage: "checkmark.circle")
            } description: {
                Text("They're in your logbook now.")
            } actions: {
                Button("Done") { dismiss() }.buttonStyle(.borderedProminent)
            }
        }
    }

    private func read(_ url: URL) {
        let name = url.lastPathComponent
        phase = .reading(name)
        let existing = (try? env.dives.allDives()) ?? []
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    return try DiveImport.parse(try Data(contentsOf: url), fileName: name)
                }.value
                let split = ImportDeduplication.split(result.dives, existing: existing)
                phase = .preview(fileName: name, result: result, new: split.new, duplicates: split.duplicates.count)
            } catch let error as ImportError {
                phase = .failed(Self.message(for: error))
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    private func save(_ dives: [DiveLog]) {
        do {
            var logged = DiveImport.forLogging(dives)
            if env.preferences.logAutomation.sunTags {
                logged = logged.map { SunTags.applying(to: $0, previous: nil) }
            }
            try env.dives.save(logged)
            phase = .done(dives.count)
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    static func message(for error: ImportError) -> String {
        switch error {
        case .unknownFormat: String(localized: "This file isn't a format we can read yet. Try exporting UDDF or CSV from your other app.")
        case .unreadable(let detail): String(localized: "The file looks damaged or incomplete (\(detail)).")
        case .noDives: String(localized: "There are no dives in this file.")
        }
    }
}

private struct ImportPreview: View {
    @Environment(\.dateTimePreferences) private var dateTime
    let fileName: String
    let result: ImportResult
    let new: [DiveLog]
    let duplicates: Int
    let units: UnitPreferences
    let importAction: () -> Void

    var body: some View {
        List {
            Section {
                LabeledContent("File", value: fileName)
                LabeledContent("Dives found", value: "\(result.dives.count)")
                if duplicates > 0 {
                    LabeledContent("Already in your logbook", value: "\(duplicates)")
                }
            } footer: {
                if duplicates > 0 {
                    Text("Dives you already have are skipped.")
                }
            }
            if !result.warnings.isEmpty {
                Section("Notes") {
                    ForEach(result.warnings, id: \.self) { Text($0).font(.footnote) }
                }
            }
            if !new.isEmpty {
                Section("New dives") {
                    ForEach(new) { dive in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(dive.displayTitle ?? String(localized: "Untitled dive")).font(.headline)
                            Text(summary(dive)).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: importAction) {
                Text(new.isEmpty ? "Nothing new to import" : "Import \(new.count) Dives")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(new.isEmpty)
            .padding()
            .background(.bar)
        }
    }

    private func summary(_ dive: DiveLog) -> String {
        var parts = [dateTime.dateAndTime(dive.startTime, timeZone: dive.timeZone)]
        if let depth = dive.details.maxDepthMeters { parts.append(Formatting.measure(depth, .length, units)) }
        if let duration = dive.details.durationSeconds { parts.append(Formatting.duration(duration)) }
        return parts.joined(separator: " · ")
    }
}

#Preview("Choose") {
    ImportView().environment(AppEnvironment.preview())
}

#Preview("Preview, dark") {
    ImportView(phase: .preview(fileName: "MacDiveExport.uddf", result: ImportResult(format: .uddf, dives: SampleDives.all, warnings: ["Exported by MacDive."]), new: Array(SampleDives.all.prefix(2)), duplicates: 1))
        .environment(AppEnvironment.preview())
        .preferredColorScheme(.dark)
}

#Preview("Reading") {
    ImportView(phase: .reading("MacDiveExport.uddf")).environment(AppEnvironment.preview())
}

#Preview("Failed") {
    ImportView(phase: .failed("There are no dives in this file.")).environment(AppEnvironment.preview())
}

#Preview("Done") {
    ImportView(phase: .done(34)).environment(AppEnvironment.preview())
}
