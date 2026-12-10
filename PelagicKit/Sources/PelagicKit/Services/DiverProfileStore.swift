import Foundation
import Observation

/// Keeps the diver's profile and photo on the device, in one folder:
/// `profile.json`, `photo.jpg` (the round avatar as cropped) and
/// `photo-original.jpg` (the whole photo, kept on this device only so the
/// diver can move and scale it again). Every change is written straight away.
@MainActor
@Observable
public final class DiverProfileStore {
    public private(set) var profile: DiverProfile
    /// Bumped when the photo changes, so views reload the image.
    public private(set) var photoRevision = 0
    /// The last save error, if any. Edits stay in memory either way.
    public private(set) var saveError: String?

    /// Sync bookkeeping, kept next to the profile in `sync.json`.
    struct SyncMarks: Codable, Equatable {
        /// Last change to the profile or photo. Nil: never edited here.
        var modifiedAt: Date?
        /// The `modifiedAt` the server last confirmed.
        var syncedAt: Date?
    }

    private let directory: URL
    private var marks: SyncMarks

    public init(directory: URL) {
        self.directory = directory
        let data = try? Data(contentsOf: directory.appending(path: "profile.json"))
        profile = data.flatMap { try? JSONDecoder().decode(DiverProfile.self, from: $0) } ?? DiverProfile()
        let marksData = try? Data(contentsOf: directory.appending(path: "sync.json"))
        marks = marksData.flatMap { try? JSONDecoder().decode(SyncMarks.self, from: $0) } ?? SyncMarks()
        // A profile saved before sync existed counts as edited.
        if marks.modifiedAt == nil, data != nil { marks.modifiedAt = SyncCoding.truncated(.now) }
    }

    /// Called after every change made on this device.
    @ObservationIgnored public var onLocalChange: (@MainActor () -> Void)?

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
    var originalPhotoURL: URL { directory.appending(path: "photo-original.jpg") }

    /// Longest side kept of the whole photo, for moving and scaling again.
    nonisolated public static let originalMaxPixels = 2000
    /// Side of the saved round avatar.
    nonisolated public static let avatarMaxPixels = 800

    #if canImport(ImageIO)
    /// A picked photo, upright and scaled to `originalMaxPixels`: what the
    /// "Move and Scale" screen shows and crops.
    nonisolated public static func preparedOriginal(_ imageData: Data) -> Data? {
        PhotoStore.thumbnail(of: imageData, maxPixels: originalMaxPixels)
    }

    /// The whole photo to move and scale again: the kept original, or the
    /// avatar itself when there is none (a photo from another device).
    public func originalPhotoData() -> Data? {
        guard profile.hasPhoto else { return nil }
        return (try? Data(contentsOf: originalPhotoURL)) ?? (try? Data(contentsOf: photoURL))
    }

    /// Saves the avatar cut from `original` (from `preparedOriginal`) by the
    /// diver's crop, and keeps the original for later adjusting.
    public func setPhoto(original: Data, crop: AvatarCrop) {
        let rect = crop.cropRect
        guard let avatar = PhotoStore.squareCrop(of: original, x: rect.x, y: rect.y, side: rect.side, maxPixels: Self.avatarMaxPixels) else {
            saveError = String(localized: "That photo couldn't be saved.")
            return
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try original.write(to: originalPhotoURL, options: .atomic)
            try avatar.write(to: photoURL, options: .atomic)
            photoRevision += 1
            markEdited()
            update { $0.hasPhoto = true }
        } catch {
            saveError = error.localizedDescription
        }
    }
    #endif

    public func update(_ change: (inout DiverProfile) -> Void) {
        var copy = profile
        change(&copy)
        guard copy != profile else { return }
        profile = copy
        marks.modifiedAt = SyncCoding.truncated(.now)
        save()
        onLocalChange?()
    }

    /// Saves a new photo, scaled down to at most 800 px.
    public func setPhoto(_ imageData: Data) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let scaled = PhotoStore.thumbnail(of: imageData, maxPixels: 800) ?? imageData
            try scaled.write(to: photoURL, options: .atomic)
            photoRevision += 1
            markEdited()
            update { $0.hasPhoto = true }
        } catch {
            saveError = error.localizedDescription
        }
    }

    public func removePhoto() {
        try? FileManager.default.removeItem(at: photoURL)
        try? FileManager.default.removeItem(at: originalPhotoURL)
        photoRevision += 1
        markEdited()
        update { $0.hasPhoto = false }
    }

    // MARK: Sync

    /// The profile row to push, when it changed since the last push. The
    /// row id is the user's id.
    public func pendingRow(userID: UUID) throws -> SyncRow? {
        guard let modifiedAt = marks.modifiedAt, marks.syncedAt != modifiedAt else { return nil }
        return try .encoding(profile, id: userID, modifiedAt: modifiedAt)
    }

    /// The photo to upload with the profile, if there is one.
    public func photoData() -> Data? {
        profile.hasPhoto ? try? Data(contentsOf: photoURL) : nil
    }

    public func markPushed(_ row: SyncRow) {
        marks.syncedAt = row.modifiedAt
        saveMarks()
    }

    /// Applies the server's profile when it is newer than this device's.
    /// `photo` is the downloaded avatar, if the profile has one.
    /// Returns whether anything changed.
    @discardableResult
    public func apply(_ row: SyncRow, photo: Data?) -> Bool {
        let local = marks.modifiedAt.map { LocalSyncState(modifiedAt: $0) }
        guard SyncMerge.action(local: local, remote: row) == .save,
              let remote = try? row.decode(DiverProfile.self) else { return false }
        if remote.hasPhoto, let photo {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? photo.write(to: photoURL, options: .atomic)
            try? FileManager.default.removeItem(at: originalPhotoURL)
            photoRevision += 1
        } else if !remote.hasPhoto {
            try? FileManager.default.removeItem(at: photoURL)
            try? FileManager.default.removeItem(at: originalPhotoURL)
            photoRevision += 1
        }
        profile = remote
        marks.modifiedAt = row.modifiedAt
        marks.syncedAt = row.modifiedAt
        save()
        return true
    }

    /// Whether a pulled row would replace this device's profile.
    public func wouldApply(_ row: SyncRow) -> Bool {
        SyncMerge.action(local: marks.modifiedAt.map { LocalSyncState(modifiedAt: $0) }, remote: row) == .save
    }

    /// After signing in to a different account: push this profile again.
    public func markUnsynced() {
        if marks.modifiedAt == nil { marks.modifiedAt = SyncCoding.truncated(.now) }
        marks.syncedAt = nil
        saveMarks()
    }

    private func markEdited() {
        marks.modifiedAt = SyncCoding.truncated(.now)
        saveMarks()
        onLocalChange?()
    }

    private func saveMarks() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(marks).write(to: directory.appending(path: "sync.json"), options: .atomic)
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
            saveMarks()
            saveError = nil
        } catch {
            saveError = error.localizedDescription
        }
    }
}
