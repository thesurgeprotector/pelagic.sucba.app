import Foundation
import Observation

/// Keeps the diver's profile and photo on the device, in one folder:
/// `profile.json` and `photo.jpg`. Every change is written straight away.
@MainActor
@Observable
public final class DiverProfileStore {
    public private(set) var profile: DiverProfile
    /// Bumped when the photo changes, so views reload the image.
    public private(set) var photoRevision = 0
    /// The last save error, if any. Edits stay in memory either way.
    public private(set) var saveError: String?

    private let directory: URL

    public init(directory: URL) {
        self.directory = directory
        let data = try? Data(contentsOf: directory.appending(path: "profile.json"))
        profile = data.flatMap { try? JSONDecoder().decode(DiverProfile.self, from: $0) } ?? DiverProfile()
    }

    /// In Application Support.
    public static func live() -> DiverProfileStore {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return DiverProfileStore(directory: base.appending(path: "DiverProfile", directoryHint: .isDirectory))
    }

    /// A fresh empty folder, for previews and tests.
    public static func temporary(_ profile: DiverProfile = DiverProfile()) -> DiverProfileStore {
        let store = DiverProfileStore(directory: FileManager.default.temporaryDirectory.appending(path: "DiverProfile-\(UUID().uuidString)", directoryHint: .isDirectory))
        store.update { $0 = profile }
        return store
    }

    public var photoURL: URL { directory.appending(path: "photo.jpg") }

    public func update(_ change: (inout DiverProfile) -> Void) {
        var copy = profile
        change(&copy)
        guard copy != profile else { return }
        profile = copy
        save()
    }

    /// Saves a new photo, scaled down to at most 800 px.
    public func setPhoto(_ imageData: Data) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let scaled = PhotoStore.thumbnail(of: imageData, maxPixels: 800) ?? imageData
            try scaled.write(to: photoURL, options: .atomic)
            photoRevision += 1
            update { $0.hasPhoto = true }
        } catch {
            saveError = error.localizedDescription
        }
    }

    public func removePhoto() {
        try? FileManager.default.removeItem(at: photoURL)
        photoRevision += 1
        update { $0.hasPhoto = false }
    }

    public func upsert(_ certification: Certification) {
        update { profile in
            if let index = profile.certifications.firstIndex(where: { $0.id == certification.id }) {
                profile.certifications[index] = certification
            } else {
                profile.certifications.append(certification)
            }
        }
    }

    public func deleteCertification(id: UUID) {
        update { $0.certifications.removeAll { $0.id == id } }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(profile).write(to: directory.appending(path: "profile.json"), options: .atomic)
            saveError = nil
        } catch {
            saveError = error.localizedDescription
        }
    }
}
