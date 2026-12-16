import Foundation
import HealthKit

/// HealthKit on the phone: launching the watch app into a workout, and body mass.
@MainActor
final class HealthService {
    static let shared = HealthService()
    let store = HKHealthStore()

    var isAvailable: Bool { !DemoData.isRequested && HKHealthStore.isHealthDataAvailable() }

    private var bodyMass: HKQuantityType { HKQuantityType(.bodyMass) }

    var workoutAccess: HKAuthorizationStatus {
        guard isAvailable else { return .notDetermined }
        return store.authorizationStatus(for: HKObjectType.workoutType())
    }

    func requestWorkoutAccess() async throws {
        guard isAvailable else { throw HealthError.unavailable }
        try await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [])
    }

    func requestAuthorization() async throws {
        guard isAvailable else { throw HealthError.unavailable }
        try await store.requestAuthorization(toShare: [bodyMass], read: [bodyMass])
    }

    /// Wakes the watch app (even if it isn't running) and hands it a strength workout;
    /// the watch starts the set in `WatchAppDelegate.handle(_:)`.
    func startWatchWorkout() async throws {
        try await requestWorkoutAccess()
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            store.startWatchApp(with: config) { success, error in
                if let error { cont.resume(throwing: error) }
                else if !success { cont.resume(throwing: HealthError.watchLaunchFailed) }
                else { cont.resume() }
            }
        }
    }

    // MARK: Body mass

    /// Saves a body-weight reading to Apple Health. Returns the sample's UUID.
    @discardableResult
    func saveBodyWeight(lb: Double, date: Date) async throws -> UUID {
        try await requestAuthorization()
        let sample = HKQuantitySample(type: bodyMass, quantity: HKQuantity(unit: .pound(), doubleValue: lb),
                                      start: date, end: date)
        try await store.save(sample)
        return sample.uuid
    }

    func deleteBodyWeight(sampleID: UUID) async {
        guard isAvailable else { return }
        let predicate = HKQuery.predicateForObject(with: sampleID)
        _ = try? await store.deleteObjects(of: bodyMass, predicate: predicate)
    }

    /// Body-weight readings from Apple Health (e.g. a smart scale), newest first.
    func fetchBodyWeights(days: Int = 365) async throws -> [(id: UUID, date: Date, lb: Double)] {
        try await requestAuthorization()
        let start = Calendar.current.date(byAdding: .day, value: -days, to: .now)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: bodyMass, predicate: HKQuery.predicateForSamples(withStart: start, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)])
        let samples = try await descriptor.result(for: store)
        return samples.map { ($0.uuid, $0.startDate, $0.quantity.doubleValue(for: .pound())) }
    }

    enum HealthError: LocalizedError {
        case watchLaunchFailed, unavailable
        var errorDescription: String? {
            switch self {
            case .watchLaunchFailed: "Couldn’t open Repvel on your Apple Watch."
            case .unavailable: "Apple Health is unavailable here."
            }
        }
    }
}
