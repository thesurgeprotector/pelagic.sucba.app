import Foundation
import Observation
import PelagicKit

/// Shared services, built once at launch and passed down through the SwiftUI
/// environment. Keep this a wiring layer: no logic beyond construction.
@MainActor
@Observable
final class AppEnvironment {
    enum Backend {
        case ready(SupabaseBackend)
        /// No usable Supabase config. The app still works fully offline.
        case unavailable(SupabaseConfigError)
    }

    let entitlements: EntitlementsService
    let backend: Backend
    let dives: DiveStore
    let preferences: PreferencesStore
    /// Dive photo files on this device.
    let photos: PhotoStore
    /// The diver's own name, photo and certifications.
    let diver: DiverProfileStore
    /// Optional account (Sign in with Apple or email). Needed only for sync.
    let auth: AuthService
    /// Keeps this device in step with Supabase while signed in.
    let sync: SyncEngine
    /// The dive sites the app shows: bundled, plus divers' published ones.
    let sites: SiteRegistryStore
    /// Submissions waiting for the team; only for reviewer accounts.
    let reviews: SubmissionReviews
    /// The team's edits to the diver's submitted sites, to accept or reject.
    let siteEdits: SiteEditsStore
    /// Tells the server which phone to notify about submissions and edits.
    let reviewPush: ReviewPush
    /// Dive site outlines the team checked or drew on this device.
    let outlines: OutlineReviewStore
    /// Photos and videos of dive sites: the diver's own and published ones.
    let siteMedia: SiteMediaLoader
    /// Looks up weather and sea conditions for dives (Pro).
    let conditions: ConditionsService
    /// Forecasts and official warnings ahead, for divability and plans.
    let forecasts: ForecastService
    /// Puts dives in their place's time zone.
    let timeZones: PlaceTimeZoneService
    /// Reads dives from dive computers over Bluetooth. Nil until the app has
    /// a connector; the Connect screen then points to file import.
    let diveComputers: (any DiveComputerConnector)?
    /// The dive timer, also on the Lock Screen.
    let timer: DiveTimerStore
    /// Dives an Apple Watch saved in Apple Health.
    let health: any HealthDiveSource
    /// Where a widget or shortcut asked to go.
    let router = AppRouter()
    /// Set when the on-disk store could not open and dives are kept in
    /// memory for this session. The logbook shows an error state.
    let storageError: (any Error)?

    init(entitlements: EntitlementsService, backend: Backend, dives: DiveStore, preferences: PreferencesStore, photos: PhotoStore = .temporary(), diver: DiverProfileStore = .temporary(), auth: AuthService? = nil, sync: SyncEngine? = nil, sites: SiteRegistryStore = SiteRegistryStore(remote: nil), reviews: SubmissionReviews = SubmissionReviews(remote: nil), siteEdits: SiteEditsStore = SiteEditsStore(remote: nil), reviewPush: ReviewPush = ReviewPush(remote: nil), outlines: OutlineReviewStore = .temporary(), siteMedia: SiteMediaLoader = .scratch(), conditionsProvider: any ConditionsProvider = OfflineConditionsProvider(), forecasts: ForecastService? = nil, timeZoneLookup: any PlaceTimeZoneLookup = OfflineTimeZoneLookup(), diveComputers: (any DiveComputerConnector)? = nil, timer: DiveTimerStore = .scratch(), health: any HealthDiveSource = PreviewHealthDives(), storageError: (any Error)? = nil) {
        self.entitlements = entitlements
        self.backend = backend
        self.dives = dives
        self.preferences = preferences
        self.photos = photos
        self.diver = diver
        self.auth = auth ?? AuthService(provider: nil)
        self.sync = sync ?? SyncEngine(dives: dives, diver: diver, photos: photos, stateURL: nil, makeRemote: nil)
        self.sites = sites
        self.reviews = reviews
        self.siteEdits = siteEdits
        self.reviewPush = reviewPush
        self.auth.beforeSignOut = {
            await reviewPush.stop()
            await AppDelegate.showBadge(0)
        }
        self.outlines = outlines
        self.siteMedia = siteMedia
        self.diveComputers = diveComputers
        self.timer = timer
        self.health = health
        self.storageError = storageError
        let conditions = ConditionsService(provider: conditionsProvider, store: dives)
        self.conditions = conditions
        self.forecasts = forecasts ?? ForecastService(provider: PreviewForecasts(mode: .offline), alerts: PreviewForecasts(mode: .offline))
        conditions.lookupsAllowed = { [entitlements] in entitlements.access(to: .conditions).canEdit }
        conditions.autoFillEnabled = { [entitlements, preferences] in
            entitlements.access(to: .conditions).canEdit && preferences.autoFillConditions
        }
        let timeZones = PlaceTimeZoneService(lookup: timeZoneLookup, store: dives)
        self.timeZones = timeZones
        timeZones.sunTagsEnabled = { [preferences] in preferences.logAutomation.sunTags }
        timeZones.onSettled = { [weak conditions] settled in conditions?.divesSaved(settled) }
        // A published site shows here at once, and its status comes back to
        // the diver through sync.
        reviews.onPublished = { [weak sites, weak sync = self.sync] in
            Task { await sites?.refresh(force: true) }
            sync?.requestSync()
        }
        siteEdits.onAccepted = { [weak sync = self.sync] in sync?.requestSync() }
        // A dive that may be in the wrong time zone is looked up for
        // conditions after its zone is checked, at its corrected time.
        dives.onDivesSaved = { [weak conditions, weak timeZones] saved in
            guard let timeZones else { return }
            let waiting = saved.filter(timeZones.needsCheck)
            timeZones.divesSaved(waiting)
            conditions?.divesSaved(saved.filter { !timeZones.needsCheck($0) })
        }
    }

    /// Whether this account has something to be notified about: it reviews,
    /// or it sent a site the team may edit.
    var wantsAlerts: Bool {
        guard auth.account != nil else { return false }
        return reviews.isReviewer || ((try? dives.diverSites()) ?? []).contains { $0.submission != nil }
    }

    /// Saves dives from a file or a dive computer, tagged like any new dive.
    func saveImported(_ imported: [DiveLog]) throws {
        var logged = imported
        if preferences.logAutomation.sunTags {
            logged = logged.map { SunTags.applying(to: $0, previous: nil) }
        }
        try dives.save(logged)
    }

    /// Deletes a dive for good, then its photo files.
    func deleteDive(_ dive: DiveLog) throws {
        try dives.delete(id: dive.id)
        for photo in dive.photos { try? photos.delete(id: photo.id) }
    }

    /// Restores the saved sign-in. Sync follows `auth.account` (see `PelagicApp`).
    func start() async {
        // The species list is a large bundled file (about 1 s to decode on a
        // Mac, longer on a phone). Load it off the main thread at launch so
        // the first dive page or species picker doesn't freeze waiting for it.
        Task.detached(priority: .utility) { _ = SpeciesDatabase.bundled }
        timeZones.checkAll()
        await auth.start()
    }

    static func live(bundle: Bundle = .main) -> AppEnvironment {
        let dives: DiveStore
        var storageError: (any Error)?
        do {
            dives = try DiveStore.live()
        } catch {
            dives = DiveStore.inMemory()
            storageError = error
        }
        let backend = loadBackend(from: bundle)
        let photos = (try? PhotoStore.live()) ?? .temporary()
        let diver = DiverProfileStore.live()
        var auth: AuthService?
        var sync: SyncEngine?
        var sites = SiteRegistryStore(remote: nil)
        var reviews = SubmissionReviews(remote: nil)
        var siteEdits = SiteEditsStore(remote: nil)
        var reviewPush = ReviewPush(remote: nil)
        let mediaStore = (try? SiteMediaStore.live()) ?? .scratch()
        let mediaCache = SiteMediaStore(directory: URL.cachesDirectory.appending(path: "SiteMedia", directoryHint: .isDirectory))
        var siteMedia = SiteMediaLoader(store: mediaStore, cache: mediaCache, remote: nil)
        if case .ready(let supabase) = backend {
            auth = AuthService(provider: supabase.authProvider)
            sync = SyncEngine(dives: dives, diver: diver, photos: photos, siteMedia: mediaStore, stateURL: SyncEngine.defaultStateURL()) { userID in
                supabase.syncRemote(userID: userID)
            }
            sites = SiteRegistryStore(remote: supabase.communitySites, cacheURL: SiteRegistryStore.defaultCacheURL())
            reviews = SubmissionReviews(remote: supabase.reviewRemote, defaults: .standard)
            siteEdits = SiteEditsStore(remote: supabase.siteEdits, defaults: .standard)
            reviewPush = ReviewPush(remote: supabase.reviewDevices)
            siteMedia = SiteMediaLoader(store: mediaStore, cache: mediaCache, remote: supabase.siteMedia)
        }
        return AppEnvironment(
            entitlements: .defaultForBuild(),
            backend: backend,
            dives: dives,
            preferences: PreferencesStore(),
            photos: photos,
            diver: diver,
            auth: auth,
            sync: sync,
            sites: sites,
            reviews: reviews,
            siteEdits: siteEdits,
            reviewPush: reviewPush,
            outlines: .live(),
            siteMedia: siteMedia,
            conditionsProvider: OpenMeteoProvider(),
            forecasts: ForecastService(provider: OpenMeteoProvider(), alerts: NationalWeatherServiceProvider(), folder: ForecastService.defaultFolder()),
            timeZoneLookup: GeocoderTimeZoneLookup(),
            timer: DiveTimerStore(display: DiveTimerActivity()),
            health: HealthDiveReader(),
            storageError: storageError
        )
    }

    /// For Xcode Previews and tests: Pro on (unless `tier` says otherwise), no backend, in-memory dives.
    static func preview(dives seed: [DiveLog] = SampleDives.all, units: UnitPreferences = .metric, tier: Tier = .pro, diver: DiverProfile = SampleDives.diver, auth: AuthService.State = .signedOut, sync: SyncEngine.Status = .signedOut, reviews: SubmissionReviews = SubmissionReviews(remote: nil), outlines: OutlineReviewStore = .temporary(), forecasts: PreviewForecasts.Mode = .sample, plans: [DivePlan] = [], forecastService: ForecastService? = nil, timer: DiveTimer = .init(), siteMedia: PreviewSiteMedia = PreviewSiteMedia(), siteEdits: SiteEditsStore = SiteEditsStore(preview: [])) -> AppEnvironment {
        let preferences = PreferencesStore(defaults: UserDefaults(suiteName: "preview")!)
        preferences.units = units
        let store = DiveStore.inMemory(seed: seed)
        for plan in plans { try? store.savePlan(plan) }
        return AppEnvironment(
            entitlements: EntitlementsService(source: StubEntitlementSource(tier: tier), initialTier: tier),
            backend: .unavailable(.fileMissing),
            dives: store,
            preferences: preferences,
            diver: .temporary(diver),
            auth: AuthService(previewState: auth),
            sync: .preview(sync, lastSyncedAt: sync == .idle ? .now.addingTimeInterval(-300) : nil),
            reviews: reviews,
            siteEdits: siteEdits,
            outlines: outlines,
            siteMedia: .scratch(remote: siteMedia),
            forecasts: forecastService ?? ForecastService(provider: PreviewForecasts(mode: forecasts), alerts: PreviewForecasts(mode: forecasts)),
            timer: .scratch(timer)
        )
    }

    private static func loadBackend(from bundle: Bundle) -> Backend {
        guard let url = bundle.url(forResource: SupabaseConfig.resourceName, withExtension: "plist") else {
            return .unavailable(.fileMissing)
        }
        do {
            return .ready(SupabaseBackend(config: try SupabaseConfig.load(from: url)))
        } catch {
            return .unavailable(error)
        }
    }
}

extension PhotoStore {
    /// A scratch folder, for previews, tests and the rare case where
    /// Application Support cannot be opened.
    static func temporary() -> PhotoStore {
        PhotoStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("DivePhotos", isDirectory: true))
    }
}

extension SiteMediaStore {
    /// An empty scratch folder.
    static func scratch() -> SiteMediaStore {
        SiteMediaStore(directory: FileManager.default.temporaryDirectory.appending(path: "SiteMedia-\(UUID().uuidString)", directoryHint: .isDirectory))
    }
}

extension SiteMediaLoader {
    /// For previews and tests: keeps nothing between runs.
    static func scratch(remote: (any SiteMediaRemote)? = nil) -> SiteMediaLoader {
        SiteMediaLoader(store: .scratch(), cache: .scratch(), remote: remote)
    }
}

extension DiveTimerStore {
    /// Kept nowhere and shown nowhere else, for previews and tests.
    static func scratch(_ timer: DiveTimer = .init()) -> DiveTimerStore {
        DiveTimerStore(timer: timer, defaults: UserDefaults(suiteName: "preview.timer")!)
    }
}

extension EntitlementsService {
    /// Debug builds start as Pro (switchable via `debugOverride`).
    /// Release builds start as Free until StoreKit 2 is wired in.
    static func defaultForBuild() -> EntitlementsService {
        #if DEBUG
        EntitlementsService(source: StubEntitlementSource(tier: .pro), initialTier: .pro)
        #else
        EntitlementsService(source: StubEntitlementSource(tier: .free), initialTier: .free)
        #endif
    }
}

/// For previews and tests: never touches the network.
struct OfflineTimeZoneLookup: PlaceTimeZoneLookup {
    func timeZone(at coordinate: Coordinate) async throws -> TimeZone? {
        throw URLError(.notConnectedToInternet)
    }
}

/// For previews and tests: never touches the network.
struct OfflineConditionsProvider: ConditionsProvider {
    func conditions(at coordinate: Coordinate, hour: Date, includeSea: Bool) async throws -> MeasuredConditions {
        throw URLError(.notConnectedToInternet)
    }
}

/// For previews and tests: never touches the network.
struct PreviewForecasts: ForecastProvider, MarineAlertsProvider {
    enum Mode { case sample, warning, empty, loading, offline }
    var mode: Mode

    func forecast(at coordinate: Coordinate, includeSea: Bool) async throws -> SiteForecast {
        switch mode {
        case .sample, .warning: return SampleForecast.forecast(at: coordinate, includesSea: includeSea)
        case .empty: return SiteForecast(coordinate: coordinate, includesSea: includeSea, hours: [])
        case .loading: try await Task.sleep(for: .seconds(3600)); throw URLError(.timedOut)
        case .offline: throw URLError(.notConnectedToInternet)
        }
    }

    func covers(countryCode: String?) -> Bool { mode == .warning }
    func alerts(at coordinate: Coordinate) async throws -> [MarineAlert] { [SampleForecast.alert()] }
}
