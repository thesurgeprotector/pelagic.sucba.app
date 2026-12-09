import Foundation
import Testing
@testable import PelagicKit

/// A sign-in backend that answers from memory.
final class StubAuthProvider: AuthProvider, @unchecked Sendable {
    var saved: Account?
    var requireConfirmation = false
    var error: (any Error)?
    private(set) var signedOut = false

    init(saved: Account? = nil) { self.saved = saved }

    func restoredAccount() async -> Account? { saved }
    func accountChanges() -> AsyncStream<Account?> { AsyncStream { _ in } }
    func signInWithApple(idToken: String, rawNonce: String) async throws -> Account {
        if let error { throw error }
        return Account(id: UUID())
    }
    func signIn(email: String, password: String) async throws -> Account {
        if let error { throw error }
        return Account(id: UUID(), email: email)
    }
    func signUp(email: String, password: String) async throws -> SignUpResult {
        if let error { throw error }
        return requireConfirmation ? .confirmationSent : .signedIn(Account(id: UUID(), email: email))
    }
    func sendPasswordReset(email: String) async throws {
        if let error { throw error }
    }
    func signOut() async throws {
        if let error { throw error }
        signedOut = true
    }
}

@MainActor
struct AuthServiceTests {
    @Test func noBackendMeansAccountsAreOff() async {
        let auth = AuthService(provider: nil)
        #expect(auth.state == .unavailable)
        await auth.signIn(email: "a@example.com", password: "secret1")
        #expect(auth.state == .unavailable)
        #expect(auth.errorMessage != nil)
    }

    @Test func restoresTheSavedSession() async {
        let saved = Account(id: UUID(), email: "diver@example.com")
        let auth = AuthService(provider: StubAuthProvider(saved: saved))
        #expect(auth.state == .loading)
        await auth.start()
        #expect(auth.account == saved)
    }

    @Test func startsSignedOutWithoutASession() async {
        let auth = AuthService(provider: StubAuthProvider())
        await auth.start()
        #expect(auth.state == .signedOut)
    }

    @Test func emailIsTrimmedAndLowercased() async {
        let auth = AuthService(provider: StubAuthProvider())
        await auth.signIn(email: "  Diver@Example.COM ", password: "secret1")
        #expect(auth.account?.email == "diver@example.com")
        #expect(!auth.isWorking)
    }

    @Test func signUpThatNeedsConfirmationStaysSignedOut() async {
        let provider = StubAuthProvider()
        provider.requireConfirmation = true
        let auth = AuthService(provider: provider)
        await auth.start()
        await auth.signUp(email: "diver@example.com", password: "secret1")
        #expect(auth.state == .signedOut)
        #expect(auth.notice != nil)
    }

    @Test func offlineErrorsAreWordedForDivers() async {
        let provider = StubAuthProvider()
        provider.error = URLError(.notConnectedToInternet)
        let auth = AuthService(provider: provider)
        await auth.start()
        await auth.signIn(email: "diver@example.com", password: "secret1")
        #expect(auth.state == .signedOut)
        #expect(auth.errorMessage?.contains("No connection") == true)
    }

    @Test func signOut() async {
        let provider = StubAuthProvider(saved: Account(id: UUID()))
        let auth = AuthService(provider: provider)
        await auth.start()
        await auth.signOut()
        #expect(auth.state == .signedOut)
        #expect(provider.signedOut)
    }

    @Test func appleNonce() {
        let nonce = AppleSignInNonce.make()
        #expect(nonce.count == 32)
        #expect(nonce != AppleSignInNonce.make())
        // SHA-256 test vector from FIPS 180-2.
        #expect(AppleSignInNonce.sha256("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }
}
