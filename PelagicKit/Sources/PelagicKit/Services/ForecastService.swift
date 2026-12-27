import Foundation
import Observation

/// Looks up the forecast ahead for a place. Open-Meteo today; swappable
/// like `ConditionsProvider`.
public protocol ForecastProvider: Sendable {
    func forecast(at coordinate: Coordinate, includeSea: Bool) async throws -> SiteForecast
}

/// Forecasts and warnings for places, kept for half an hour and saved on
/// the device, so the last one still shows with no signal on the boat.
@MainActor
@Observable
public final class ForecastService {
    public struct Report: Codable, Sendable, Equatable {
        public enum Warnings: String, Codable, Sendable {
            case checked
            /// The check failed, or the report is an old one.
            case notChecked
            /// No source for this country.
            case notCovered
        }

        public var forecast: SiteForecast
        public var alerts: [MarineAlert]
        public var warnings: Warnings
        /// Saved earlier and shown because a new one couldn't be loaded.
        public var isSaved: Bool

        public init(forecast: SiteForecast, alerts: [MarineAlert] = [], warnings: Warnings = .checked, isSaved: Bool = false) {
            self.forecast = forecast
            self.alerts = alerts
            self.warnings = warnings
            self.isSaved = isSaved
        }
    }

    public static let freshFor: TimeInterval = 1_800
    /// A saved forecast older than this is no use.
    public static let usableFor: TimeInterval = 3 * 86_400

    private let provider: any ForecastProvider
    private let alerts: any MarineAlertsProvider
    private let folder: URL?
    @ObservationIgnored private var reports: [String: Report] = [:]
    @ObservationIgnored private var running: [String: Task<Report, any Error>] = [:]

    /// - Parameter folder: where reports are saved; nil keeps them in memory.
    public init(provider: any ForecastProvider, alerts: any MarineAlertsProvider, folder: URL? = nil) {
        self.provider = provider
        self.alerts = alerts
        self.folder = folder
    }

    /// In Caches: iOS may clear it, and it is only ever a copy.
    public static func defaultFolder() -> URL? {
        try? FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "Forecasts", directoryHint: .isDirectory)
    }

    /// The forecast for a place: a fresh one, else the last saved one marked
    /// `isSaved`. Throws only when there is neither.
    public func report(at coordinate: Coordinate, includeSea: Bool, countryCode: String?, now: Date = .now) async throws -> Report {
        let key = Self.key(coordinate, includeSea: includeSea)
        if let kept = reports[key], Self.age(kept, now) < Self.freshFor, kept.warnings != .notChecked { return kept }
        if let task = running[key] { return try await task.value }
        let provider = provider, alerts = alerts
        let task = Task { try await Self.load(provider: provider, alerts: alerts, at: coordinate, includeSea: includeSea, countryCode: countryCode) }
        running[key] = task
        defer { running[key] = nil }
        do {
            let report = try await task.value
            reports[key] = report
            save(report, key: key)
            return report
        } catch {
            guard var old = reports[key] ?? saved(key: key), Self.age(old, now) < Self.usableFor else { throw error }
            old.isSaved = true
            if old.warnings == .checked { old.warnings = .notChecked }
            return old
        }
    }

    // MARK: Private

    private nonisolated static func load(provider: any ForecastProvider, alerts: any MarineAlertsProvider, at coordinate: Coordinate, includeSea: Bool, countryCode: String?) async throws -> Report {
        // A failed warnings check never hides the forecast; the report says so.
        async let found: [MarineAlert]? = alerts.covers(countryCode: countryCode) ? (try? await alerts.alerts(at: coordinate)) : nil
        let forecast = try await provider.forecast(at: coordinate, includeSea: includeSea)
        let list = await found
        let state: Report.Warnings = !alerts.covers(countryCode: countryCode) ? .notCovered : (list == nil ? .notChecked : .checked)
        return Report(forecast: forecast, alerts: list ?? [], warnings: state)
    }

    private static func age(_ report: Report, _ now: Date) -> TimeInterval { now.timeIntervalSince(report.forecast.fetchedAt) }

    /// Places about 100 m apart share a forecast.
    static func key(_ c: Coordinate, includeSea: Bool) -> String {
        String(format: "%.3f_%.3f_", c.latitude, c.longitude) + (includeSea ? "sea" : "fresh")
    }

    private func save(_ report: Report, key: String) {
        guard let folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(report).write(to: folder.appending(path: key + ".json"), options: .atomic)
    }

    private func saved(key: String) -> Report? {
        guard let folder, let data = try? Data(contentsOf: folder.appending(path: key + ".json")) else { return nil }
        return try? JSONDecoder().decode(Report.self, from: data)
    }
}
