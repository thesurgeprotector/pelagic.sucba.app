import Foundation
import Testing
import PelagicKit

/// Checks that updating the app keeps every dive. Skipped unless asked for,
/// since it writes to the simulator's real logbook: use a throwaway simulator.
///
/// 1. On the old version (copy this file into it if needed):
///    `TEST_RUNNER_UPDATE_CHECK=write xcodebuild test ... -only-testing:PelagicTests/UpdateCheckTests`
/// 2. On the new version, same simulator, without erasing it: the same with `read`.
@MainActor
struct UpdateCheckTests {
    private nonisolated static let step = ProcessInfo.processInfo.environment["UPDATE_CHECK"]

    /// Dive 0 is long enough that SwiftData keeps it in a file of its own.
    private static let dives: [DiveLog] = (0..<30).map { index in
        var dive = DiveLog(
            id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index + 1))!,
            startTime: Date(timeIntervalSince1970: 1_780_000_000 + Double(index) * 86_400),
            title: "Update check \(index)"
        )
        dive.samples = (0..<(index == 0 ? 20_000 : 50)).map { DiveSample(timeSeconds: Double($0), depthMeters: Double($0 % 30), temperatureCelsius: 24) }
        return dive
    }

    @Test(.enabled(if: step == "write")) func write() throws {
        try DiveStore.live().save(Self.dives)
    }

    @Test(.enabled(if: step == "read")) func read() throws {
        let store = try DiveStore.live()
        for dive in Self.dives { #expect(try store.dive(id: dive.id) == dive, "\(dive.title)") }
        #expect(try store.allDives().filter { $0.title.hasPrefix("Update check") }.count == Self.dives.count)
    }
}
