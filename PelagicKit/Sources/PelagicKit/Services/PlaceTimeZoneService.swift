#if canImport(SwiftData)
import Foundation
import Observation

/// Moves dives into their place's time zone (`DiveTimeZone`), after a save
/// and once for the whole logbook at launch. Looks each place up once and
/// remembers it, so the network is only needed for new places; offline,
/// dives are simply tried again later. Never blocks logging.
@MainActor
@Observable
public final class PlaceTimeZoneService {
    /// Re-tag night and early morning dives after a move (the app sets this from Settings).
    @ObservationIgnored public var sunTagsEnabled: @MainActor () -> Bool = { false }
    /// Called with dives whose zone was checked and needed no change (or
    /// couldn't be checked), so conditions lookups can go ahead. Moved dives
    /// are saved, which reports them through the store as usual.
    @ObservationIgnored public var onSettled: (@MainActor ([DiveLog]) -> Void)?

    private let lookup: any PlaceTimeZoneLookup
    private let store: DiveStore
    private let registry: DiveSiteRegistry
    private let defaults: UserDefaults
    private static let cacheKey = "places.timeZones"

    @ObservationIgnored private var cache: [String: String]
    @ObservationIgnored private var queue: [UUID] = []
    @ObservationIgnored private var queued: Set<UUID> = []
    @ObservationIgnored private var worker: Task<Void, Never>?

    public init(lookup: any PlaceTimeZoneLookup, store: DiveStore, registry: DiveSiteRegistry = .bundled, defaults: UserDefaults = .standard) {
        self.lookup = lookup
        self.store = store
        self.registry = registry
        self.defaults = defaults
        self.cache = defaults.dictionary(forKey: Self.cacheKey) as? [String: String] ?? [:]
    }

    /// Whether the dive may be in the wrong zone and should wait for a check.
    public func needsCheck(_ dive: DiveLog) -> Bool {
        guard let coordinate = ConditionsAutofill.coordinate(for: dive, registry: registry) else { return false }
        guard let known = cache[DiveTimeZone.cacheKey(coordinate)] else { return true }
        return known != dive.timeZoneIdentifier
    }

    /// Call after dives are saved on this device.
    public func divesSaved(_ dives: [DiveLog]) {
        for dive in dives where needsCheck(dive) { enqueue(dive.id) }
    }

    /// Checks every dive with a place. Run at launch.
    public func checkAll() {
        for dive in (try? store.allDives()) ?? [] where needsCheck(dive) { enqueue(dive.id) }
    }

    /// Waits until the queue is empty. For tests.
    public func waitUntilIdle() async {
        while let current = worker { await current.value }
    }

    // MARK: Private

    private func enqueue(_ id: UUID) {
        guard queued.insert(id).inserted else { return }
        queue.append(id)
        if worker == nil { worker = Task { [weak self] in await self?.drain() } }
    }

    private func drain() async {
        while !queue.isEmpty {
            let id = queue.removeFirst()
            queued.remove(id)
            await check(id)
        }
        worker = nil
    }

    private func check(_ id: UUID) async {
        guard let dive = try? store.dive(id: id),
              let coordinate = ConditionsAutofill.coordinate(for: dive, registry: registry) else { return }
        let key = DiveTimeZone.cacheKey(coordinate)
        var identifier = cache[key]
        if identifier == nil {
            do {
                // No answer (open sea): the nautical zone from the longitude.
                let zone = try await lookup.timeZone(at: coordinate) ?? Self.nauticalZone(longitude: coordinate.longitude)
                identifier = zone.identifier
                cache[key] = zone.identifier
                defaults.set(cache, forKey: Self.cacheKey)
            } catch {
                onSettled?([dive])
                return
            }
        }
        // The diver may have edited the dive meanwhile.
        guard let latest = try? store.dive(id: id),
              let identifier, let zone = TimeZone(identifier: identifier),
              var moved = DiveTimeZone.placed(latest, in: zone) else {
            if let latest = try? store.dive(id: id) { onSettled?([latest]) }
            return
        }
        if sunTagsEnabled() { moved = SunTags.applying(to: moved, previous: latest, registry: registry) }
        try? store.save(moved)
    }

    /// Whole hours from the longitude, as ships keep time at sea.
    static func nauticalZone(longitude: Double) -> TimeZone {
        let hours = Int((longitude / 15).rounded())
        return TimeZone(secondsFromGMT: hours * 3600) ?? .gmt
    }
}
#endif
