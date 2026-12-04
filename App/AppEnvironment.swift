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

    init(entitlements: EntitlementsService, backend: Backend) {
        self.entitlements = entitlements
        self.backend = backend
    }

    static func live(bundle: Bundle = .main) -> AppEnvironment {
        AppEnvironment(
            entitlements: .defaultForBuild(),
            backend: loadBackend(from: bundle)
        )
    }

    /// For Xcode Previews and tests: Pro on, no backend.
    static func preview() -> AppEnvironment {
        AppEnvironment(
            entitlements: EntitlementsService(source: StubEntitlementSource(tier: .pro), initialTier: .pro),
            backend: .unavailable(.fileMissing)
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
