#if canImport(SwiftData)
import Foundation
import Observation

/// Fills dives' weather and sea conditions in the background (Pro): after a
/// dive is saved, and for the whole logbook on request. Lookups run one at a
/// time and never block logging; with no signal they simply fail and the
/// dive is tried again on its next save or the next "Fill past dives".
@MainActor
@Observable
public final class ConditionsService {
    public enum Progress: Sendable, Equatable {
        case idle
        /// Looking up the logbook: `done` of `total` dives.
        case running(done: Int, total: Int)
        /// Last run's result. `noLocation`: dives with no pin or site.
        case finished(filled: Int, noLocation: Int, failed: Int)
    }

    /// The "Fill past dives" run, for the settings screen.
    public private(set) var progress: Progress = .idle

    /// Whether saves trigger lookups. The app sets this from Pro and the
    /// diver's setting.
    @ObservationIgnored public var autoFillEnabled: @MainActor () -> Bool = { false }
    /// Whether lookups are allowed at all (Pro).
    @ObservationIgnored public var lookupsAllowed: @MainActor () -> Bool = { false }

    private let provider: any ConditionsProvider
    private let store: DiveStore
    private let registry: DiveSiteRegistry
    /// Pause between lookups, to stay well inside the API's rate limits.
    private let spacing: Duration

    @ObservationIgnored private var queue: [UUID] = []
    @ObservationIgnored private var queued: Set<UUID> = []
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var batch: (total: Int, done: Int, filled: Int, failed: Int, noLocation: Int)?

    public init(provider: any ConditionsProvider, store: DiveStore, registry: DiveSiteRegistry = .bundled, spacing: Duration = .milliseconds(150)) {
        self.provider = provider
        self.store = store
        self.registry = registry
        self.spacing = spacing
    }

    /// Call after dives are saved on this device.
    public func divesSaved(_ dives: [DiveLog]) {
        guard autoFillEnabled() else { return }
        for dive in dives where needsLookup(dive) { enqueue(dive.id) }
    }

    /// Looks up every dive that has a place and no current readings.
    public func fillPastDives() {
        guard lookupsAllowed(), batch == nil else { return }
        let dives = (try? store.allDives()) ?? []
        var noLocation = 0
        var todo: [UUID] = []
        for dive in dives {
            let coordinate = ConditionsAutofill.coordinate(for: dive, registry: registry)
            switch ConditionsAutofill.skip(dive, coordinate: coordinate) {
            case nil: todo.append(dive.id)
            case .noLocation: noLocation += 1
            default: break
            }
        }
        batch = (total: todo.count, done: 0, filled: 0, failed: 0, noLocation: noLocation)
        progress = .running(done: 0, total: todo.count)
        todo.forEach(enqueue)
        if todo.isEmpty { finishBatch() }
    }

    /// Waits until the queue is empty. For tests.
    public func waitUntilIdle() async {
        while let current = worker { await current.value }
    }

    // MARK: Private

    private func needsLookup(_ dive: DiveLog) -> Bool {
        let coordinate = ConditionsAutofill.coordinate(for: dive, registry: registry)
        return ConditionsAutofill.skip(dive, coordinate: coordinate) == nil
    }

    private func enqueue(_ id: UUID) {
        guard !queued.contains(id) else { return }
        queued.insert(id)
        queue.append(id)
        if worker == nil {
            worker = Task { [weak self] in await self?.drain() }
        }
    }

    private func drain() async {
        while !queue.isEmpty {
            let id = queue.removeFirst()
            queued.remove(id)
            let result = await lookUp(id)
            if var b = batch {
                b.done += 1
                switch result {
                case .filled: b.filled += 1
                case .failed: b.failed += 1
                case .skipped: break
                }
                batch = b
                progress = .running(done: b.done, total: b.total)
                if b.done >= b.total { finishBatch() }
            }
            if !queue.isEmpty { try? await Task.sleep(for: spacing) }
        }
        worker = nil
    }

    private enum Result { case filled, failed, skipped }

    private func lookUp(_ id: UUID) async -> Result {
        guard lookupsAllowed(), let dive = try? store.dive(id: id) else { return .skipped }
        let coordinate = ConditionsAutofill.coordinate(for: dive, registry: registry)
        guard ConditionsAutofill.skip(dive, coordinate: coordinate) == nil, let coordinate else { return .skipped }
        let hour = ConditionsAutofill.targetHour(for: dive)
        let measured: MeasuredConditions
        do {
            measured = try await provider.conditions(at: coordinate, hour: hour, includeSea: ConditionsAutofill.wantsSea(dive))
        } catch {
            return .failed
        }
        // The diver may have edited the dive meanwhile: apply to the latest
        // copy, and only if it is still the same place and hour.
        guard var latest = try? store.dive(id: id),
              ConditionsAutofill.targetHour(for: latest) == hour,
              ConditionsAutofill.coordinate(for: latest, registry: registry) == coordinate else { return .skipped }
        latest.environment = ConditionsAutofill.apply(measured, to: latest.environment)
        do {
            try store.save(latest)
            return .filled
        } catch {
            return .failed
        }
    }

    private func finishBatch() {
        guard let b = batch else { return }
        progress = .finished(filled: b.filled, noLocation: b.noLocation, failed: b.failed)
        batch = nil
    }
}
#endif
