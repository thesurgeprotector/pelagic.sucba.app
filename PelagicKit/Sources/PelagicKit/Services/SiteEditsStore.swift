import Foundation
import Observation

/// The server side of answering edits, for the signed-in diver.
public protocol SiteEditsRemote: Sendable {
    /// The diver's edited sites, newest first.
    func mine() async throws -> [SiteEdit]
    /// Throws `ReviewError.changed` when it was answered already or too late.
    func answer(_ edit: UUID, accept: Bool, note: String?) async throws
}

/// What the team changed on the diver's submitted sites, to accept or
/// reject (Serge, 2027-01-01).
@MainActor
@Observable
public final class SiteEditsStore {
    public enum State: Equatable, Sendable {
        case loading
        case loaded
        /// Couldn't load; anything loaded before stays.
        case failed(String)
    }

    public private(set) var state: State = .loading
    public private(set) var edits: [SiteEdit] = []
    public private(set) var isAnswering = false
    public var answerError: String?
    /// Called after the diver accepts: the server put the edits on their
    /// own copy, which comes back through sync.
    public var onAccepted: (() -> Void)?

    private let remote: (any SiteEditsRemote)?
    private let defaults: UserDefaults?
    private var account: Account?
    private var alerted: Set<String>
    private static let alertedKey = "siteEdits.alerted"

    /// - Parameter defaults: remembers which edits were alerted; nil keeps it
    ///   in memory.
    public init(remote: (any SiteEditsRemote)?, defaults: UserDefaults? = nil) {
        self.remote = remote
        self.defaults = defaults
        alerted = Set(defaults?.stringArray(forKey: Self.alertedKey) ?? [])
    }

    /// A fixed state, for previews.
    public init(preview edits: [SiteEdit], state: State = .loaded) {
        remote = nil
        defaults = nil
        alerted = []
        self.edits = edits
        self.state = state
    }

    /// Edits the diver can still answer.
    public var waiting: [SiteEdit] { edits.filter { $0.needsAnswer() } }
    public var answered: [SiteEdit] { edits.filter { !$0.needsAnswer() } }
    /// Waiting ones the diver hasn't been alerted to on this device.
    public var new: [SiteEdit] { waiting.filter { !alerted.contains($0.id.uuidString) } }

    /// The diver saw or closed the alert, or opened the list.
    public func markAlerted() {
        let ids = Set(waiting.map(\.id.uuidString))
        let seen = state == .loaded ? ids : alerted.union(ids)
        guard seen != alerted else { return }
        alerted = seen
        defaults?.set(seen.sorted(), forKey: Self.alertedKey)
    }

    public func accountChanged(_ account: Account?) async {
        guard remote != nil, account != self.account else { return }
        self.account = account
        edits = []
        state = .loading
        answerError = nil
        await reload()
    }

    public func reload() async {
        guard let remote, let asking = account else { return }
        do {
            let latest = try await remote.mine()
            guard account == asking else { return }
            edits = latest
            state = .loaded
        } catch {
            guard account == asking, !(error is CancellationError) else { return }
            state = .failed(Self.message(for: error))
        }
    }

    /// - Parameter note: why, when rejecting; the team reads it.
    /// - Returns: whether the answer was saved.
    @discardableResult
    public func answer(_ edit: SiteEdit, accept: Bool, note: String? = nil) async -> Bool {
        guard let remote, !isAnswering else { return false }
        isAnswering = true
        answerError = nil
        defer { isAnswering = false }
        do {
            try await remote.answer(edit.id, accept: accept, note: accept ? nil : note)
            if let index = edits.firstIndex(where: { $0.id == edit.id }) {
                edits[index].status = accept ? .accepted : .rejected
                edits[index].note = accept ? nil : note
            }
            if accept { onAccepted?() }
            return true
        } catch {
            answerError = Self.message(for: error)
            if error is ReviewError { await reload() }
            return false
        }
    }

    private static func message(for error: any Error) -> String {
        error as? ReviewError == .changed
            ? String(localized: "This was already answered, or its 14 days are over.")
            : SubmissionReviews.message(for: error)
    }
}

/// The number on the app's icon: what waits for this account.
public enum AppBadge {
    /// Nil until both are known, so the number the last notification set
    /// stays.
    @MainActor
    public static func count(reviews: SubmissionReviews, edits: SiteEditsStore) -> Int? {
        guard edits.state == .loaded, reviews.knowsRole else { return nil }
        guard reviews.isReviewer else { return edits.waiting.count }
        return reviews.badgeCount.map { $0 + edits.waiting.count }
    }
}
