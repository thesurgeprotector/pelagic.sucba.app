import SwiftUI
import UniformTypeIdentifiers
import PelagicKit

/// Settings > Backup and Restore (Serge, 2026-12-10): one file with every
/// dive, the gear locker, the profile and saved shops, shared with Files or
/// AirDrop and opened on the new device to restore.
struct BackupView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var file: PreparedFile?
    @State private var preparing = false
    @State private var errorMessage: String?
    @State private var importing = false
    @State private var pending: PendingRestore?
    @State private var restoredMessage: String?

    struct PreparedFile: Equatable {
        let url: URL
        let dives: Int
        let gear: Int
        let bytes: Int
    }

    struct PendingRestore: Identifiable {
        let id = UUID()
        let backup: Backup
        let plan: Backup.Plan
    }

    var body: some View {
        Form {
            Section {
                if let file {
                    LabeledContent("Dives", value: file.dives.formatted())
                    LabeledContent("Gear", value: file.gear.formatted())
                    LabeledContent("File size", value: Int64(file.bytes).formatted(.byteCount(style: .file)))
                    ShareLink(item: file.url) {
                        Label("Save or Send Backup", systemImage: "square.and.arrow.up")
                    }
                } else if preparing {
                    HStack { ProgressView(); Text("Preparing your backup…").foregroundStyle(.secondary) }
                } else {
                    Button("Prepare Backup", systemImage: "archivebox") { prepare() }
                }
            } header: {
                Text("Back Up")
            } footer: {
                Text("One file with your dives, planned dives, gear locker, profile, certifications, and shops and dive centers. Save it to Files or AirDrop it to your new device. Dive photos and videos aren't in the file yet.")
            }

            Section {
                Button("Restore from Backup", systemImage: "arrow.down.doc") { importing = true }
                if let restoredMessage {
                    Label(restoredMessage, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                }
            } header: {
                Text("Restore")
            } footer: {
                Text("Adds the backup's dives, planned dives and gear to this device. Items that are already here are replaced by the backup's copy. Nothing is deleted.")
            }

            if let errorMessage {
                Section { Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
        }
        .navigationTitle("Backup and Restore")
        .navigationBarTitleDisplayMode(.inline)
        .task { prepare() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): read(url)
            case .failure(let error): errorMessage = error.localizedDescription
            }
        }
        .confirmationDialog("Restore this backup?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible, presenting: pending) { pending in
            Button("Restore") { restore(pending.backup) }
            Button("Cancel", role: .cancel) {}
        } message: { pending in
            Text(Self.describe(pending.plan, exportedAt: pending.backup.exportedAt))
        }
    }

    static func describe(_ plan: Backup.Plan, exportedAt: Date) -> String {
        String(localized: "Made \(exportedAt.formatted(date: .abbreviated, time: .shortened)). Adds \(plan.newDives) dives and \(plan.newGear) gear items, and replaces \(plan.updatedDives) dives and \(plan.updatedGear) gear items already here with the backup's copy.")
    }

    private func prepare() {
        guard !preparing else { return }
        preparing = true
        defer { preparing = false }
        do {
            let backup = Backup(profile: env.diver.profile, profilePhoto: env.diver.profile.hasPhoto ? env.diver.photoData() : nil, dives: try env.dives.allDives(), gear: try env.dives.lockerItems(), plans: try env.dives.divePlans())
            let data = try backup.encoded()
            let folder = FileManager.default.temporaryDirectory.appending(path: "Backup", directoryHint: .isDirectory)
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: Backup.fileName(appName: Brand.appName))
            try data.write(to: url, options: .atomic)
            file = PreparedFile(url: url, dives: backup.dives.count, gear: backup.gear.count, bytes: data.count)
            errorMessage = nil
        } catch {
            errorMessage = String(localized: "The backup couldn't be made: \(error.localizedDescription)")
        }
    }

    private func read(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let backup = try Backup.decode(try Data(contentsOf: url))
            let plan = backup.plan(existingDives: try env.dives.allDives(), existingGear: try env.dives.lockerItems())
            pending = PendingRestore(backup: backup, plan: plan)
            errorMessage = nil
        } catch Backup.ReadError.newerVersion {
            errorMessage = String(localized: "This backup was made by a newer version of \(Brand.appName). Update the app, then try again.")
        } catch {
            errorMessage = String(localized: "That file isn't a \(Brand.appName) backup, or it's damaged.")
        }
    }

    private func restore(_ backup: Backup) {
        do {
            try env.dives.save(backup.dives)
            for item in backup.gear { try env.dives.updateLockerItem(item) }
            for plan in backup.plans ?? [] { try env.dives.savePlan(plan) }
            let current = env.diver.profile
            let takesPhoto = !current.hasPhoto && backup.profilePhoto != nil
            env.diver.update { profile in
                var merged = backup.mergedProfile(into: profile)
                merged.hasPhoto = current.hasPhoto
                profile = merged
            }
            if takesPhoto, let photo = backup.profilePhoto { env.diver.setPhoto(photo) }
            restoredMessage = String(localized: "Restored \(backup.dives.count) dives and \(backup.gear.count) gear items.")
            errorMessage = nil
            file = nil
            prepare()
        } catch {
            errorMessage = String(localized: "Restoring stopped partway: \(error.localizedDescription). Try again; nothing already saved is lost.")
        }
    }
}

#Preview("Backup") {
    NavigationStack { BackupView() }
        .environment(AppEnvironment.preview())
}

#Preview("Backup, empty logbook, dark") {
    NavigationStack { BackupView() }
        .environment(AppEnvironment.preview(dives: [], diver: DiverProfile()))
        .preferredColorScheme(.dark)
}
