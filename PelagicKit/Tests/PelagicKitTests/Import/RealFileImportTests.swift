import Foundation
import Testing
@testable import PelagicKit

/// Imports a real export from disk when PELAGIC_IMPORT_FILE points at one.
/// Real logs hold personal data, so they are never committed; run with
/// `PELAGIC_IMPORT_FILE=~/path/export.uddf swift test --filter RealFileImport`.
struct RealFileImportTests {
    static let path = ProcessInfo.processInfo.environment["PELAGIC_IMPORT_FILE"]

    @Test(.enabled(if: path != nil))
    func importsRealFile() throws {
        let url = URL(fileURLWithPath: (Self.path! as NSString).expandingTildeInPath)
        let result = try DiveImport.parse(try Data(contentsOf: url), fileName: url.lastPathComponent)
        print("Format: \(result.format), dives: \(result.dives.count), warnings: \(result.warnings)")
        for dive in result.dives {
            print([
                dive.manualNumber.map { "#\($0)" } ?? "#?",
                dive.startTime.formatted(.iso8601),
                dive.location.siteName,
                dive.details.maxDepthMeters.map { String(format: "%.1f m", $0) } ?? "-",
                dive.details.durationSeconds.map { "\(Int($0 / 60)) min" } ?? "-",
                "samples \(dive.samples.count)",
                dive.gas.primary.map { "tank \($0.startPressureBar.map { String(format: "%.0f", $0) } ?? "-")→\($0.endPressureBar.map { String(format: "%.0f", $0) } ?? "-") bar" } ?? "no tank",
            ].joined(separator: " | "))
        }
        #expect(!result.dives.isEmpty)
        for dive in result.dives {
            #expect(DiveValidation.warnings(for: dive).isEmpty, "Dive \(dive.manualNumber ?? 0): \(DiveValidation.warnings(for: dive))")
        }
    }
}
