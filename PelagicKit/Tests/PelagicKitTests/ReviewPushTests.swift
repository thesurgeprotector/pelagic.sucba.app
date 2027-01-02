import Foundation
import Testing
@testable import PelagicKit

private actor StubReviewDevices: ReviewDeviceRemote {
    private(set) var calls: [String] = []
    func register(token: String, environment: PushEnvironment) async throws { calls.append("+\(token) \(environment.rawValue)") }
    func unregister(token: String) async throws { calls.append("-\(token)") }
}

@MainActor
struct ReviewPushTests {
    @Test func sendsTheTokenAsHexAndTakesItBackAtSignOut() async {
        let remote = StubReviewDevices()
        let push = ReviewPush(remote: remote)
        await push.stop() // Nothing to take back yet.
        await push.received(token: Data([0x00, 0x0A, 0xFF]), environment: .sandbox)
        await push.stop()
        await push.stop()
        #expect(await remote.calls == ["+000aff sandbox", "-000aff"])
    }
}
