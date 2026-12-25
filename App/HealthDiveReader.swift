import CoreLocation
import HealthKit
import PelagicKit

/// Dives another app or watch saved in the phone's health store.
protocol HealthDiveSource: Sendable {
    var isAvailable: Bool { get }
    /// Asks to read (once; later calls return at once), then finds every dive.
    func dives() async throws -> [HealthDive]
}

struct HealthDive: Sendable, Equatable, Identifiable {
    var log: DiveLog
    /// False for what may be a snorkel or a dip.
    var isSuggested: Bool
    var id: UUID { log.id }
}

/// Reads dives from Apple Health. Only fetches: what counts as a dive is
/// decided in PelagicKit (`HealthDiveMapper`). Never writes to Health.
struct HealthDiveReader: HealthDiveSource {
    private let store = HKHealthStore()
    private static let depth = HKQuantityType(.underwaterDepth)
    private static let temperature = HKQuantityType(.waterTemperature)
    private static let heartRate = HKQuantityType(.heartRate)

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func dives() async throws -> [HealthDive] {
        try await store.requestAuthorization(toShare: [], read: [
            HKWorkoutType.workoutType(), HKSeriesType.workoutRoute(), Self.depth, Self.temperature, Self.heartRate,
        ])

        let workouts = try await HKSampleQueryDescriptor(predicates: [.workout()], sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
        var diving: [HealthDiveMapper.Workout] = []
        for workout in workouts where workout.workoutActivityType == .underwaterDiving {
            diving.append(.init(
                id: workout.uuid, start: workout.startDate, end: workout.endDate,
                timeZoneIdentifier: workout.metadata?[HKMetadataKeyTimeZone] as? String,
                sourceName: workout.sourceRevision.source.name,
                // A dive without a place is still a dive.
                coordinate: try? await startPlace(of: workout)
            ))
        }
        // Apps without a diving activity to pick may have used these two.
        let unclear: Set<HKWorkoutActivityType> = [.underwaterDiving, .waterSports, .other]
        let others = workouts.filter { !unclear.contains($0.workoutActivityType) && $0.endDate >= $0.startDate }.map { $0.startDate...$0.endDate }

        let depths = try await readings(Self.depth, unit: .meter())
        let importedAt = Date.now
        var found: [HealthDive] = []
        for session in HealthDiveMapper.sessions(workouts: diving, depths: depths, otherActivities: others) {
            let span = HKQuery.predicateForSamples(withStart: session.start.addingTimeInterval(-300), end: session.end)
            let log = HealthDiveMapper.diveLog(
                from: session,
                waterTemperatures: try await readings(Self.temperature, unit: .degreeCelsius(), during: span),
                heartRates: try await readings(Self.heartRate, unit: .count().unitDivided(by: .minute()), during: span),
                importedAt: importedAt
            )
            found.append(HealthDive(log: log, isSuggested: session.isSuggested))
        }
        return found
    }

    /// Every single reading: Health packs a dive's readings into a few
    /// samples, and reading the samples alone gives only averages.
    private func readings(_ type: HKQuantityType, unit: HKUnit, during span: NSPredicate? = nil) async throws -> [HealthDiveMapper.Reading] {
        var readings: [HealthDiveMapper.Reading] = []
        let query = HKQuantitySeriesSampleQueryDescriptor(predicate: .quantitySample(type: type, predicate: span))
        for try await result in query.results(for: store) {
            readings.append(.init(date: result.dateInterval.start, value: result.quantity.doubleValue(for: unit)))
        }
        return readings
    }

    private func startPlace(of workout: HKWorkout) async throws -> Coordinate? {
        let routes = try await HKSampleQueryDescriptor(predicates: [.workoutRoute(HKQuery.predicateForObjects(from: workout))], sortDescriptors: [SortDescriptor(\.startDate)], limit: 1).result(for: store)
        guard let route = routes.first else { return nil }
        for try await location in HKWorkoutRouteQueryDescriptor(route).results(for: store) where location.horizontalAccuracy >= 0 {
            return Coordinate(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        }
        return nil
    }
}

/// For previews and tests: never touches Health.
struct PreviewHealthDives: HealthDiveSource {
    var isAvailable = true
    var found: [HealthDive] = []
    func dives() async throws -> [HealthDive] { found }
}
