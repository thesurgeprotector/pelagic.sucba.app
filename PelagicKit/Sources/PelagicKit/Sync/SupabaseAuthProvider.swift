import Foundation
import Supabase

/// `AuthProvider` over Supabase Auth: Sign in with Apple (native ID token)
/// and email + password.
struct SupabaseAuthProvider: AuthProvider {
    let client: SupabaseClient

    func restoredAccount() async -> Account? {
        guard let session = try? await client.auth.session else { return nil }
        return Account(session.user)
    }

    func accountChanges() -> AsyncStream<Account?> {
        let changes = client.auth.authStateChanges
        return AsyncStream { continuation in
            let task = Task {
                for await (event, session) in changes {
                    switch event {
                    case .initialSession:
                        continue // `restoredAccount()` covers launch.
                    case .signedOut:
                        continuation.yield(nil)
                    case .signedIn, .userUpdated:
                        continuation.yield(session.map { Account($0.user) })
                    default:
                        continue
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func signInWithApple(idToken: String, rawNonce: String) async throws -> Account {
        let session = try await client.auth.signInWithIdToken(
            credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: rawNonce)
        )
        return Account(session.user)
    }

    func signIn(email: String, password: String) async throws -> Account {
        Account(try await client.auth.signIn(email: email, password: password).user)
    }

    func signUp(email: String, password: String) async throws -> SignUpResult {
        switch try await client.auth.signUp(email: email, password: password) {
        case .session(let session): .signedIn(Account(session.user))
        case .user: .confirmationSent
        }
    }

    func sendPasswordReset(email: String) async throws {
        try await client.auth.resetPasswordForEmail(email)
    }

    func signOut() async throws {
        try await client.auth.signOut()
    }
}

extension Account {
    init(_ user: User) {
        self.init(id: user.id, email: user.email)
    }
}
