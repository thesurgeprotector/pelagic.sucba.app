import Foundation
import Observation

/// The user's plan. Display names live in the app's Brand, not here.
public enum Tier: String, Codable, Sendable {
    case free
    case pro
}

/// Every Pro feature. Free features (manual logging, editing any field,
/// dive count, file import and dive computer sync, map pin, export,
/// friends, sharing, trips and buddy dives, the Gear Locker itself, species)
/// are never gated and must not appear here.
public enum ProFeature: String, CaseIterable, Sendable {
    case profileChart
    case advancedStats
    case siteRegistry
    /// Gear service schedules and every reminder from them: Needs Attention,
    /// notifications, service, warranty and tank inspection alerts. The Gear
    /// Locker itself (items, kits, usage) is free (Serge, 2026-12-15).
    case gearMaintenance
    case photos
    case yearInReview
    /// Weather and sea lookups for logged dives, and the forecast beyond
    /// today. Today's divability score is free.
    case conditions
    /// Planning dives ahead: dive times and limits, outlook, gas plan and
    /// packing list.
    case divePlanning
    /// Tech diving section: trimix, doubles, stage/deco tanks, deco stops.
    case techDiving
}

/// What the user may do with a Pro feature.
public enum FeatureAccess: Sendable, Equatable {
    /// View, create and edit.
    case full
    /// Existing data stays visible and exportable, but nothing new or changed.
    /// This is what a lapsed (or never) Pro user gets: nothing is deleted or hidden.
    case readOnly

    public var canEdit: Bool { self == .full }
}

/// Where the purchased tier comes from. StoreKit 2 will provide the real one.
public protocol EntitlementSource: Sendable {
    func currentTier() async -> Tier
}

/// Fixed answer, for debug builds, previews and tests.
public struct StubEntitlementSource: EntitlementSource {
    public let tier: Tier
    public init(tier: Tier) { self.tier = tier }
    public func currentTier() async -> Tier { tier }
}

/// The one place every Pro check goes through.
@MainActor
@Observable
public final class EntitlementsService {
    /// What the source (StoreKit, later) says the user owns.
    public private(set) var purchasedTier: Tier
    /// Debug-only switch. The app only exposes this in DEBUG builds.
    public var debugOverride: Tier?

    private let source: any EntitlementSource

    public init(source: any EntitlementSource, initialTier: Tier = .free) {
        self.source = source
        self.purchasedTier = initialTier
    }

    public var tier: Tier { debugOverride ?? purchasedTier }
    public var isPro: Bool { tier == .pro }

    public func access(to feature: ProFeature) -> FeatureAccess {
        isPro ? .full : .readOnly
    }

    /// Re-reads the tier from the source.
    public func refresh() async {
        purchasedTier = await source.currentTier()
    }
}
