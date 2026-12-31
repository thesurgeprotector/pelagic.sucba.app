#if canImport(SwiftData) && canImport(ImageIO)
import Foundation
import Observation

/// What sync remembers between runs, per device.
public struct SyncState: Codable, Equatable, Sendable {
    /// The account these marks belong to.
    public var userID: UUID?
    /// Per table: the newest server time pulled so far (Postgres text).
    public var cursors: [String: String] = [:]
    /// Photo ids whose files are on the server.
    public var uploadedPhotoIDs: Set<UUID> = []
    /// Main files of site media on the server (`SiteMedia.path(site:)`).
    /// Optional so state saved by older versions still reads.
    public var uploadedSiteMedia: Set<String>?
    public var lastSyncedAt: Date?

    public init(userID: UUID? = nil) {
        self.userID = userID
    }
}

/// Keeps this device and Supabase in step, for the signed-in diver.
///
/// Offline first: every edit is already saved locally before sync sees it.
/// A run pushes local changes, then pulls everything newer from the server.
/// Conflicts resolve by last write wins (`SyncMerge`, and the same rule in
/// the Postgres trigger). Failing runs change nothing locally and are
/// retried on the next edit, launch or "Sync now".
///
/// One run:
/// 1. Upload photo files not on the server yet (before the dives that
///    list them, so other devices can fetch them).
/// 2. Push the profile (and avatar), then settings, gear and dives,
///    including deletes.
/// 3. Pull each table after its cursor (with a short overlap, so rows
///    committed out of order are not missed) and apply them.
/// 4. Download photo files this device is missing.
@MainActor
@Observable
public final class SyncEngine {
    public enum Status: Equatable, Sendable {
        /// No backend in this build.
        case off
        /// Sync needs an account.
        case signedOut
        case idle
        case syncing
        /// The last run could not reach the server. Changes stay here.
        case offline
        case failed(String)
    }

    public private(set) var status: Status
    public private(set) var lastSyncedAt: Date?
    /// Rows changed here by the last run's pull.
    public private(set) var lastPulledChanges = 0

    /// Rows per request.
    static let pageSize = 500
    /// How far back each pull reaches before its cursor.
    static let pullOverlap: TimeInterval = 10
    /// Wait after an edit before pushing, so a burst of edits goes in one run.
    public var debounce: Duration = .seconds(2)

    private let dives: DiveStore
    private let diver: DiverProfileStore
    private let photos: PhotoStore
    private let siteMedia: SiteMediaStore?
    private let stateURL: URL?
    private let makeRemote: (@Sendable (UUID) -> any SyncRemote)?
    private var state: SyncState
    private var account: Account?
    private var running = false
    private var runAgain = false
    private var scheduled: Task<Void, Never>?

    /// - Parameters:
    ///   - stateURL: where `SyncState` is saved; nil keeps it in memory.
    ///   - makeRemote: the server for a user id; nil turns sync off.
    public init(dives: DiveStore, diver: DiverProfileStore, photos: PhotoStore, siteMedia: SiteMediaStore? = nil, stateURL: URL?, makeRemote: (@Sendable (UUID) -> any SyncRemote)?) {
        self.dives = dives
        self.diver = diver
        self.photos = photos
        self.siteMedia = siteMedia
        self.stateURL = stateURL
        self.makeRemote = makeRemote
        let saved = stateURL.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(SyncState.self, from: $0) }
        self.state = saved ?? SyncState()
        self.lastSyncedAt = saved?.lastSyncedAt
        self.status = makeRemote == nil ? .off : .signedOut
        dives.onLocalChange = { [weak self] in self?.requestSync() }
        diver.onLocalChange = { [weak self] in self?.requestSync() }
    }

    /// A fixed status, for previews.
    public static func preview(_ status: Status, lastSyncedAt: Date? = nil) -> SyncEngine {
        let engine = SyncEngine(dives: .inMemory(), diver: .temporary(), photos: PhotoStore(directory: FileManager.default.temporaryDirectory), stateURL: nil, makeRemote: nil)
        engine.status = status
        engine.lastSyncedAt = lastSyncedAt
        return engine
    }

    /// The app's state file in Application Support.
    public static func defaultStateURL() -> URL? {
        guard let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        return base.appending(path: "Sync", directoryHint: .isDirectory).appending(path: "state.json")
    }

    /// Follows sign-in. Signing in starts a run; signing out stops syncing
    /// and keeps every dive on this device.
    /// `startSync: false` is for tests, which then call `syncNow()`.
    public func accountChanged(_ account: Account?, startSync: Bool = true) {
        guard makeRemote != nil, account != self.account else { return }
        self.account = account
        if account == nil {
            scheduled?.cancel()
            status = .signedOut
        } else {
            if status == .signedOut { status = .idle }
            if startSync { Task { await syncNow() } }
        }
    }

    /// Runs soon (after `debounce`). Call after edits and when the app
    /// becomes active.
    public func requestSync() {
        guard account != nil else { return }
        scheduled?.cancel()
        let delay = debounce
        scheduled = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    /// Runs now, or once more after the current run.
    public func syncNow() async {
        guard let account, let makeRemote else { return }
        if running {
            runAgain = true
            return
        }
        running = true
        status = .syncing
        defer { running = false }
        repeat {
            runAgain = false
            do {
                try await run(remote: makeRemote(account.id), userID: account.id)
                state.lastSyncedAt = .now
                lastSyncedAt = state.lastSyncedAt
                saveState()
                status = .idle
            } catch {
                saveState()
                status = Self.isOffline(error) ? .offline : .failed(error.localizedDescription)
                return
            }
        } while runAgain && self.account?.id == account.id
    }

    /// Everything else synced, but a submitted site's files didn't go up.
    struct SiteMediaNotSynced: LocalizedError {
        var errorDescription: String? {
            String(localized: "Dives are synced. A dive site is waiting because its photos or videos couldn't be sent. It will try again.")
        }
    }

    /// Everything else synced, but the server has nowhere to keep plans yet.
    struct PlansNotSynced: LocalizedError {
        var errorDescription: String? {
            String(localized: "Dives are synced. Planned dives stay on this device until the server is updated.")
        }
    }

    // MARK: The run

    private func run(remote: any SyncRemote, userID: UUID) async throws {
        try adopt(userID: userID)
        try await uploadPhotos(remote)
        let heldSites = try await uploadSiteMedia(remote)
        try await pushProfile(remote, userID: userID)
        // A plan's table may not be on the server yet. That must not stop
        // dives from syncing: carry on, then say so if plans are waiting.
        var plansWaiting = false
        for table in SyncTable.pushOrder where table != .profiles {
            var rows = try dives.pendingRows(table, userID: userID)
            // A site goes up after its files, or its reviewer would miss them.
            if table == .diverSites { rows.removeAll { heldSites.contains($0.id) } }
            for start in stride(from: 0, to: rows.count, by: Self.pageSize) {
                let page = Array(rows[start..<min(start + Self.pageSize, rows.count)])
                do {
                    try await remote.push(page, to: table)
                } catch SyncRemoteError.missingTable where table == .divePlans {
                    plansWaiting = true
                    break
                }
                try dives.markPushed(page, table: table)
            }
        }
        var changed = 0
        for table in SyncTable.pushOrder {
            do {
                changed += try await pull(table, remote: remote)
            } catch SyncRemoteError.missingTable where table == .divePlans {
                continue
            }
        }
        lastPulledChanges = changed
        try await removeDroppedSiteMedia(remote)
        await downloadMissingPhotos(remote)
        if plansWaiting { throw PlansNotSynced() }
        if !heldSites.isEmpty { throw SiteMediaNotSynced() }
    }

    /// Starts fresh marks for a new account. If this device synced with a
    /// different account before, everything here goes to the new one.
    private func adopt(userID: UUID) throws {
        guard state.userID != userID else { return }
        if state.userID != nil {
            try dives.markAllUnsynced()
            diver.markUnsynced()
        }
        state = SyncState(userID: userID)
        saveState()
    }

    private func pushProfile(_ remote: any SyncRemote, userID: UUID) async throws {
        guard let row = try diver.pendingRow(userID: userID) else { return }
        if let photo = diver.photoData() {
            try await remote.upload(photo, bucket: .avatars, path: "avatar.jpg", contentType: "image/jpeg")
        }
        try await remote.push([row], to: .profiles)
        diver.markPushed(row)
    }

    private func pull(_ table: SyncTable, remote: any SyncRemote) async throws -> Int {
        var cursor = state.cursors[table.rawValue].flatMap(SyncCoding.parse).map {
            SyncCoding.format($0.addingTimeInterval(-Self.pullOverlap))
        }
        var changed = 0
        while true {
            let rows = try await remote.pull(table, after: cursor, limit: Self.pageSize)
            if table == .profiles {
                for row in rows where diver.wouldApply(row) {
                    var photo: Data?
                    if (try? row.decode(DiverProfile.self))?.hasPhoto == true {
                        photo = try? await remote.download(bucket: .avatars, path: "avatar.jpg")
                    }
                    if diver.apply(row, photo: photo) { changed += 1 }
                }
            } else {
                changed += try dives.apply(rows, table: table)
            }
            if let last = rows.last?.serverUpdatedAt {
                cursor = last
                state.cursors[table.rawValue] = last
                saveState()
            }
            if rows.count < Self.pageSize { break }
        }
        return changed
    }

    // MARK: Photos

    private func uploadPhotos(_ remote: any SyncRemote) async throws {
        for photo in try dives.allDives().flatMap(\.photos) where !state.uploadedPhotoIDs.contains(photo.id) {
            var original: Data?
            if photo.kind == .photo { original = try? Data(contentsOf: photos.imageURL(for: photo.id)) }
            let thumbnail = try? Data(contentsOf: photos.thumbnailURL(for: photo.id))
            // Not on this device (yet): another device uploads it.
            if photo.kind == .photo && original == nil { continue }
            if let original {
                try await remote.upload(original, bucket: .divePhotos, path: photo.id.uuidString.lowercased(), contentType: "application/octet-stream")
            }
            if let thumbnail {
                try await remote.upload(thumbnail, bucket: .divePhotos, path: Self.thumbnailPath(photo.id), contentType: "image/jpeg")
            }
            state.uploadedPhotoIDs.insert(photo.id)
            saveState()
        }
    }

    /// Best effort: files not on the server yet are tried again next run.
    private func downloadMissingPhotos(_ remote: any SyncRemote) async {
        guard let all = try? dives.allDives().flatMap(\.photos) else { return }
        for photo in all {
            let needsThumbnail = !FileManager.default.fileExists(atPath: photos.thumbnailURL(for: photo.id).path)
            let needsOriginal = photo.kind == .photo && !photos.hasImage(for: photo.id)
            guard needsThumbnail || needsOriginal else { continue }
            var thumbnail: Data?
            var original: Data?
            if needsThumbnail { thumbnail = try? await remote.download(bucket: .divePhotos, path: Self.thumbnailPath(photo.id)) }
            if needsOriginal { original = try? await remote.download(bucket: .divePhotos, path: photo.id.uuidString.lowercased()) }
            try? photos.store(original: original, thumbnail: thumbnail, for: photo.id)
            if thumbnail != nil || original != nil {
                state.uploadedPhotoIDs.insert(photo.id)
            }
        }
        saveState()
    }

    // MARK: Site media

    /// Sends the files of the diver's sites, thumbnail first, so a listed
    /// main file always has one.
    /// - Returns: sites with a file that didn't go up. With no connection it
    ///   throws, like every other step.
    private func uploadSiteMedia(_ remote: any SyncRemote) async throws -> Set<UUID> {
        guard let siteMedia else { return [] }
        var held: Set<UUID> = []
        for site in try dives.diverSites() where !site.isPublished {
            for item in site.media {
                let path = item.path(site: site.id)
                if state.uploadedSiteMedia?.contains(path) == true { continue }
                // Not on this device: the one it was added on sends it.
                guard let file = try? Data(contentsOf: siteMedia.fileURL(for: item)),
                      let thumbnail = try? Data(contentsOf: siteMedia.thumbnailURL(for: item)) else { continue }
                do {
                    try await remote.upload(thumbnail, bucket: .siteMedia, path: item.thumbnailPath(site: site.id), contentType: "image/jpeg")
                    try await remote.upload(file, bucket: .siteMedia, path: path, contentType: item.contentType)
                    state.uploadedSiteMedia = (state.uploadedSiteMedia ?? []).union([path])
                    saveState()
                } catch where !Self.isOffline(error) && !(error is CancellationError) {
                    held.insert(site.id)
                }
            }
        }
        return held
    }

    /// Deletes files this device sent that no site lists any more. The
    /// server keeps the ones on a public page. Best effort.
    private func removeDroppedSiteMedia(_ remote: any SyncRemote) async throws {
        guard let uploaded = state.uploadedSiteMedia, !uploaded.isEmpty else { return }
        let listed = Set(try dives.diverSites().flatMap { site in site.media.map { $0.path(site: site.id) } })
        let dropped = uploaded.subtracting(listed)
        guard !dropped.isEmpty else { return }
        let thumbnails = dropped.compactMap { path in path.lastIndex(of: ".").map { String(path[..<$0]) + "-thumb.jpg" } }
        guard (try? await remote.remove(bucket: .siteMedia, paths: dropped.sorted() + thumbnails.sorted())) != nil else { return }
        state.uploadedSiteMedia = uploaded.intersection(listed)
        saveState()
    }

    static func thumbnailPath(_ id: UUID) -> String { "\(id.uuidString.lowercased())-thumb.jpg" }

    // MARK: Helpers

    private func saveState() {
        guard let stateURL else { return }
        try? FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(state).write(to: stateURL, options: .atomic)
    }

    static func isOffline(_ error: any Error) -> Bool {
        guard let urlError = error as? URLError else { return false }
        switch urlError.code {
        case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .internationalRoamingOff, .dataNotAllowed:
            return true
        default:
            return false
        }
    }
}
#endif
