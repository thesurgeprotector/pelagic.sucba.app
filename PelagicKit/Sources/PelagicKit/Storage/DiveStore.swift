#if canImport(SwiftData)
import Foundation
import Observation
import SwiftData

/// Reads and writes dives in the local SwiftData store. Every write lands
/// here first; sync picks changes up from `updatedAt` later.
@MainActor
@Observable
public final class DiveStore {
    public let container: ModelContainer
    var context: ModelContext { container.mainContext }

    /// Bumped on every write so views can refresh derived values.
    public private(set) var revision = 0

    /// Called after every change made on this device (not after changes
    /// that sync brings in). Sync uses it to push soon after an edit.
    @ObservationIgnored public var onLocalChange: (@MainActor () -> Void)?
    /// Called with the dives just saved on this device (not with dives sync
    /// brings in). Conditions lookups start from here.
    @ObservationIgnored public var onDivesSaved: (@MainActor ([DiveLog]) -> Void)?

    public static let schema = Schema([DiveRecord.self, LogbookSettings.self, GearLockerRecord.self, DiverSiteRecord.self, DivePlanRecord.self, SyncTombstone.self])

    public init(container: ModelContainer) {
        self.container = container
    }

    /// Where the app's dives are kept: always its own folder. Left to choose,
    /// SwiftData moves the store into the App Group shared with the widgets,
    /// and a build without the group would then open an older copy.
    public static var liveConfiguration: ModelConfiguration {
        ModelConfiguration(schema: schema, groupContainer: .none)
    }

    /// On-disk store for the app.
    public static func live() throws -> DiveStore {
        DiveStore(container: try ModelContainer(for: schema, configurations: liveConfiguration))
    }

    /// In-memory store, optionally seeded. For previews and tests.
    public static func inMemory(seed: [DiveLog] = []) -> DiveStore {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        // In-memory containers only fail on programmer error.
        let container = try! ModelContainer(for: schema, configurations: config)
        let store = DiveStore(container: container)
        for dive in seed { store.context.insert(DiveRecord(dive)) }
        try? store.context.save()
        return store
    }

    // MARK: Reading

    /// Every dive, newest first. Read from the store once per change and
    /// kept: after a save the logbook, stats, tab badge and the open dive
    /// all ask at once, and decoding every dive for each of them made a
    /// save take over a second on the phone (2026-12-23).
    public func allDives() throws -> [DiveLog] {
        if let cachedDives { return cachedDives }
        let descriptor = FetchDescriptor<DiveRecord>(sortBy: [SortDescriptor(\.startTime, order: .reverse)])
        let dives = try context.fetch(descriptor).map(\.log)
        cachedDives = dives
        return dives
    }

    @ObservationIgnored private var cachedDives: [DiveLog]?

    /// Forgets the kept dives; every save to the context calls it.
    func invalidateDives() { cachedDives = nil }

    public func dive(id: UUID) throws -> DiveLog? {
        try record(id: id)?.log
    }

    public var startingNumber: Int {
        _ = revision // re-read after writes
        let row = try? context.fetch(FetchDescriptor<LogbookSettings>()).first
        return row?.startingNumber ?? DiveNumbering.defaultStartingNumber
    }

    /// Log numbers for every dive, by id. `automatic` false gives typed numbers only.
    public func numbers(automatic: Bool = true) throws -> [UUID: Int] {
        let entries = try context.fetch(FetchDescriptor<DiveRecord>()).map {
            DiveNumbering.Entry(id: $0.id, startTime: $0.startTime, manualNumber: $0.manualNumber)
        }
        return DiveNumbering.numbers(for: entries, startingNumber: startingNumber, automatic: automatic)
    }

    // MARK: Writing

    /// Inserts or updates a dive.
    public func save(_ dive: DiveLog) throws {
        let dive = Self.prepared(dive)
        if let existing = try record(id: dive.id) {
            existing.update(dive)
        } else {
            context.insert(DiveRecord(dive))
            try removeTombstone(.dives, id: dive.id)
        }
        try commit()
        onDivesSaved?([dive])
    }

    /// Inserts or updates many dives in one save (imports).
    public func save(_ dives: [DiveLog]) throws {
        let dives = dives.map(Self.prepared)
        for dive in dives {
            if let existing = try record(id: dive.id) {
                existing.update(dive)
            } else {
                context.insert(DiveRecord(dive))
                try removeTombstone(.dives, id: dive.id)
            }
        }
        try commit()
        onDivesSaved?(dives)
    }

    /// Every local save goes through here: a conditions field the diver
    /// changed by hand stops counting as auto-filled.
    static func prepared(_ dive: DiveLog) -> DiveLog {
        var dive = dive
        dive.environment = ConditionsAutofill.reconciled(dive.environment)
        return dive
    }

    public func delete(id: UUID) throws {
        guard let existing = try record(id: id) else { return }
        context.delete(existing)
        try addTombstone(.dives, id: id)
        try commit()
    }

    public func setStartingNumber(_ number: Int) throws {
        let row = try settings()
        row.startingNumber = number
        row.updatedAt = SyncCoding.truncated(.now)
        try commit()
    }

    /// Clears every hand-typed number so all dives count from the start.
    public func clearManualNumbers() throws {
        for record in try context.fetch(FetchDescriptor<DiveRecord>()) where record.manualNumber != nil {
            var log = record.log
            log.manualNumber = nil
            record.update(log)
        }
        try commit()
    }

    // MARK: Gear locker

    public func lockerItems() throws -> [GearLockerItem] {
        try context.fetch(FetchDescriptor<GearLockerRecord>(sortBy: [SortDescriptor(\.name)])).map(\.item)
    }

    /// Adds items to the locker, skipping names already there for that kind.
    /// Items without a service schedule get the suggested one.
    /// Returns the ids to link on the dive (existing ones for duplicates).
    @discardableResult
    public func addToLocker(_ items: [GearLockerItem]) throws -> [UUID] {
        let existing = try lockerItems()
        var ids: [UUID] = []
        for item in items {
            if let match = existing.first(where: { $0.kind == item.kind && $0.name.caseInsensitiveCompare(item.name) == .orderedSame }) {
                ids.append(match.id)
            } else {
                // New gear starts with the suggested service schedule.
                var item = item
                if item.maintenance.isEmpty { item.maintenance = GearMaintenance.suggestedTasks(for: item.kind) }
                context.insert(GearLockerRecord(item))
                ids.append(item.id)
            }
        }
        try commit()
        return ids
    }

    /// Saves changes to a locker item (adds it if it's new).
    public func updateLockerItem(_ item: GearLockerItem) throws {
        let id = item.id
        var descriptor = FetchDescriptor<GearLockerRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        if let record = try context.fetch(descriptor).first {
            record.update(item)
        } else {
            context.insert(GearLockerRecord(item))
        }
        try commit()
    }

    /// Removes an item from the locker and unlinks it from every dive. The
    /// gear names typed on those dives stay.
    public func deleteLockerItem(id: UUID) throws {
        var descriptor = FetchDescriptor<GearLockerRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        if let record = try context.fetch(descriptor).first {
            context.delete(record)
            try addTombstone(.gearItems, id: id)
        }
        for record in try context.fetch(FetchDescriptor<DiveRecord>()) {
            var log = record.log
            guard log.gear.lockerItemIDs.contains(id) else { continue }
            log.gear.lockerItemIDs.removeAll { $0 == id }
            record.update(log)
        }
        try commit()
    }

    // MARK: My dive sites

    /// Sites the diver added, by name.
    public func diverSites() throws -> [DiverSite] {
        try context.fetch(FetchDescriptor<DiverSiteRecord>(sortBy: [SortDescriptor(\.name)])).map(\.site)
    }

    public func diverSite(id: UUID) throws -> DiverSite? {
        _ = revision
        return try diverSiteRecord(id: id)?.site
    }

    /// Saves a site (adds it if it's new). A site the team has reviewed
    /// keeps the server's review, whatever the copy passed in says: only
    /// the server writes reviews.
    public func saveDiverSite(_ site: DiverSite) throws {
        var site = site
        site.location.siteName = site.name
        site.location.siteID = site.id
        if let record = try diverSiteRecord(id: site.id) {
            let stored = record.site
            if let review = stored.submission?.review, site.submission?.submittedAt == stored.submission?.submittedAt {
                site.submission?.review = review
            }
            record.update(site)
        } else {
            site.submission?.review = nil
            context.insert(DiverSiteRecord(site))
        }
        try commit()
    }

    /// Deletes the diver's copy. A published site stays public.
    public func deleteDiverSite(id: UUID) throws {
        guard let record = try diverSiteRecord(id: id) else { return }
        context.delete(record)
        try addTombstone(.diverSites, id: id)
        try commit()
    }

    func diverSiteRecord(id: UUID) throws -> DiverSiteRecord? {
        var descriptor = FetchDescriptor<DiverSiteRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    // MARK: Planned dives

    /// Every plan, soonest first.
    public func divePlans() throws -> [DivePlan] {
        try context.fetch(FetchDescriptor<DivePlanRecord>(sortBy: [SortDescriptor(\.startTime)])).map(\.plan)
    }

    public func divePlan(id: UUID) throws -> DivePlan? {
        _ = revision
        return try divePlanRecord(id: id)?.plan
    }

    /// Saves a plan (adds it if it's new).
    public func savePlan(_ plan: DivePlan) throws {
        if let record = try divePlanRecord(id: plan.id) {
            record.update(plan)
        } else {
            context.insert(DivePlanRecord(plan))
            try removeTombstone(.divePlans, id: plan.id)
        }
        try commit()
    }

    public func deletePlan(id: UUID) throws {
        guard let record = try divePlanRecord(id: id) else { return }
        context.delete(record)
        try addTombstone(.divePlans, id: id)
        try commit()
    }

    func divePlanRecord(id: UUID) throws -> DivePlanRecord? {
        var descriptor = FetchDescriptor<DivePlanRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    // MARK: Private

    func record(id: UUID) throws -> DiveRecord? {
        var descriptor = FetchDescriptor<DiveRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    func settings() throws -> LogbookSettings {
        if let row = try context.fetch(FetchDescriptor<LogbookSettings>()).first { return row }
        let row = LogbookSettings()
        context.insert(row)
        return row
    }

    /// Saves. `local` is false for changes sync brings in.
    func commit(local: Bool = true) throws {
        invalidateDives()
        try context.save()
        revision += 1
        if local { onLocalChange?() }
    }
}
#endif
