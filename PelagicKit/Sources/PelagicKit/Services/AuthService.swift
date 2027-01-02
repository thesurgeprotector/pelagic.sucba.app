import Foundation
import Observation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// The signed-in diver's account.
public struct Account: Sendable, Equatable {
    public var id: UUID
    public var email: String?

    public init(id: UUID, email: String? = nil) {
        self.id = id
        self.email = email
    }
}

/// What signing up by email returned.
public enum SignUpResult: Sendable, Equatable {
    case signedIn(Account)
    /// The project requires email confirmation: the diver must tap the link
    /// in the email, then sign in.
    case confirmationSent
}

/// Sign-in backend. `SupabaseAuthProvider` in the app; stubs in tests.
public protocol AuthProvider: Sendable {
    /// The account restored from the Keychain at launch, if any.
    func restoredAccount() async -> Account?
    /// Account changes (sign in, sign out, session expiry) after launch.
    func accountChanges() -> AsyncStream<Account?>
    /// Sign in with Apple: the identity token from Apple and the raw nonce
    /// whose SHA-256 was sent with the request.
    func signInWithApple(idToken: String, rawNonce: String) async throws -> Account
    func signIn(email: String, password: String) async throws -> Account
    func signUp(email: String, password: String) async throws -> SignUpResult
    func sendPasswordReset(email: String) async throws
    func signOut() async throws
}

/// Sign-in state for the UI. Signing in is optional: the app works fully
/// without an account, and an account only adds sync and (later) friends.
@MainActor
@Observable
public final class AuthService {
    public enum State: Equatable, Sendable {
        /// No backend configured, so accounts are off (offline-only build).
        case unavailable
        /// Restoring a saved session at launch.
        case loading
        case signedOut
        case signedIn(Account)
    }

    public private(set) var state: State
    /// Set while a sign-in, sign-up or sign-out request runs.
    public private(set) var isWorking = false
    /// The last request's error, worded for the diver.
    public private(set) var errorMessage: String?
    /// Set after an email sign-up or password reset that sent an email.
    public private(set) var notice: String?

    /// Runs while still signed in, right before signing out.
    public var beforeSignOut: (() async -> Void)?

    private let provider: (any AuthProvider)?
    private var listening: Task<Void, Never>?

    public init(provider: (any AuthProvider)?) {
        self.provider = provider
        self.state = provider == nil ? .unavailable : .loading
    }

    /// A fixed state, for previews.
    public init(previewState: State) {
        self.provider = nil
        self.state = previewState
    }

    public var account: Account? {
        if case .signedIn(let account) = state { return account }
        return nil
    }

    /// Restores the saved session and follows later changes. Call once.
    public func start() async {
        guard let provider, listening == nil else { return }
        let restored = await provider.restoredAccount()
        state = restored.map(State.signedIn) ?? .signedOut
        listening = Task { [weak self] in
            for await account in provider.accountChanges() {
                guard let self else { return }
                self.state = account.map(State.signedIn) ?? .signedOut
            }
        }
    }

    public func signInWithApple(idToken: String, rawNonce: String) async {
        await run { provider in
            self.state = .signedIn(try await provider.signInWithApple(idToken: idToken, rawNonce: rawNonce))
        }
    }

    public func signIn(email: String, password: String) async {
        await run { provider in
            self.state = .signedIn(try await provider.signIn(email: Self.clean(email), password: password))
        }
    }

    public func signUp(email: String, password: String) async {
        await run { provider in
            switch try await provider.signUp(email: Self.clean(email), password: password) {
            case .signedIn(let account):
                self.state = .signedIn(account)
            case .confirmationSent:
                self.notice = String(localized: "Check your email and tap the link to confirm, then sign in.", bundle: .module)
            }
        }
    }

    public func sendPasswordReset(email: String) async {
        await run { provider in
            try await provider.sendPasswordReset(email: Self.clean(email))
            self.notice = String(localized: "If there's an account for that email, a reset link is on its way.", bundle: .module)
        }
    }

    /// Signs out. Dives stay on this device.
    public func signOut() async {
        await run { provider in
            await self.beforeSignOut?()
            try await provider.signOut()
            self.state = .signedOut
        }
    }

    public func clearMessages() {
        errorMessage = nil
        notice = nil
    }

    /// Reports a failure from outside the provider (e.g. the Apple sheet).
    public func report(_ message: String) {
        errorMessage = message
    }

    private func run(_ work: (any AuthProvider) async throws -> Void) async {
        guard let provider else {
            errorMessage = String(localized: "Accounts aren't set up in this build.", bundle: .module)
            return
        }
        isWorking = true
        errorMessage = nil
        notice = nil
        defer { isWorking = false }
        do {
            try await work(provider)
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    static func clean(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func message(for error: any Error) -> String {
        if error is URLError {
            return String(localized: "No connection. Try again when you're online. Your dives are safe on this phone.", bundle: .module)
        }
        return error.localizedDescription
    }
}

/// Nonce for Sign in with Apple: the request carries the SHA-256 of a
/// random string, and Supabase checks the token against the raw string.
public enum AppleSignInNonce {
    /// A random string of URL-safe characters.
    public static func make(length: Int = 32) -> String {
        let characters = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in characters.randomElement(using: &generator)! })
    }

    #if canImport(CryptoKit)
    /// Lowercase hex SHA-256, the form Apple's request expects.
    public static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    #endif
}
