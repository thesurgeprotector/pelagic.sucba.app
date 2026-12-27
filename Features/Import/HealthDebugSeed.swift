#if DEBUG
import HealthKit

/// Debug builds only: puts two made-up dives in the simulator's Health, so
/// the import can be tried without an Apple Watch.
enum HealthDebugSeed {
    static func add() async throws {
        let store = HKHealthStore()
        let depth = HKQuantityType(.underwaterDepth)
        let temperature = HKQuantityType(.waterTemperature)
        try await store.requestAuthorization(toShare: [HKWorkoutType.workoutType(), depth, temperature], read: [])
        let day = Calendar.current.startOfDay(for: .now).addingTimeInterval(-86_400)
        try await dive(at: day.addingTimeInterval(9 * 3_600), depthMeters: 21, asWorkout: true, store, depth, temperature)
        try await dive(at: day.addingTimeInterval(11 * 3_600), depthMeters: 13, asWorkout: false, store, depth, temperature)
    }

    private static func dive(at start: Date, depthMeters: Double, asWorkout: Bool, _ store: HKHealthStore, _ depth: HKQuantityType, _ temperature: HKQuantityType) async throws {
        let minutes = 40
        var samples: [HKSample] = []
        for step in 0...(minutes * 6) {
            let time = start.addingTimeInterval(Double(step) * 10)
            let progress = Double(step) / Double(minutes * 6)
            let meters = depthMeters * min(1, progress * 8, (1 - progress) * 4)
            samples.append(HKQuantitySample(type: depth, quantity: HKQuantity(unit: .meter(), doubleValue: meters), start: time, end: time))
            if step.isMultiple(of: 6) {
                samples.append(HKQuantitySample(type: temperature, quantity: HKQuantity(unit: .degreeCelsius(), doubleValue: 27 - meters / 10), start: time, end: time))
            }
        }
        try await store.save(samples)
        guard asWorkout else { return }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .underwaterDiving
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        try await builder.beginCollection(at: start)
        try await builder.endCollection(at: start.addingTimeInterval(Double(minutes) * 60))
        _ = try await builder.finishWorkout()
    }
}
#endif
