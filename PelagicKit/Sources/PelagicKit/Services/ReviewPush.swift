import Foundation

/// Which of Apple's push servers a device token belongs to.
public enum PushEnvironment: String, Sendable {
    /// Builds run from Xcode.
    case sandbox
    /// TestFlight and the App Store.
    case production
}

/// The server's list of phones to notify, for the signed-in account.
public protocol ReviewDeviceRemote: Sendable {
    func register(token: String, environment: PushEnvironment) async throws
    func unregister(token: String) async throws
}

/// Keeps the server told which phone to notify: a reviewer's about new
/// submissions and rejected edits, a diver's about edits to their sites. The
/// server decides who hears what and sends the notifications itself (`supabase/functions/submission-alert`).
@MainActor
public final class ReviewPush {
    private let remote: (any ReviewDeviceRemote)?
    private var token: String?

    public init(remote: (any ReviewDeviceRemote)?) {
        self.remote = remote
    }

    /// Apple gave this phone a token. Called at every launch, so a failed
    /// send is made up for the next time the app opens.
    public func received(token data: Data, environment: PushEnvironment) async {
        let hex = Self.hex(data)
        token = hex
        try? await remote?.register(token: hex, environment: environment)
    }

    /// Before signing out: this phone stops getting the account's alerts.
    public func stop() async {
        guard let token else { return }
        try? await remote?.unregister(token: token)
        self.token = nil
    }

    /// Lowercase hex, the form Apple's server takes.
    static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}
