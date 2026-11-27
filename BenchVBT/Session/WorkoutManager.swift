import Foundation
import HealthKit
import Observation

/// A traditional-strength-training HKWorkoutSession. Keeping it running is what unlocks
/// CMBatchedSensorManager (800 Hz) and keeps the app alive with the wrist down.
/// The session stays up across sets (rest periods) until "End Workout".
@MainActor
@Observable
final class WorkoutManager: NSObject {
    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var authorizationRequested = false

    private(set) var isRunning = false
    private(set) var lastError: String?

    func requestAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable(), !authorizationRequested else { return }
        let share: Set<HKSampleType> = [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned)]
        let read: Set<HKObjectType> = [HKObjectType.workoutType(), HKQuantityType(.heartRate),
                                       HKQuantityType(.activeEnergyBurned)]
        try await store.requestAuthorization(toShare: share, read: read)
        authorizationRequested = true
    }

    func startIfNeeded() async throws {
        guard session == nil else { return }
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor

        let session = try HKWorkoutSession(healthStore: store, configuration: config)
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
        session.delegate = self
        self.session = session
        self.builder = builder

        let start = Date()
        session.startActivity(with: start)
        try await builder.beginCollection(at: start)
        isRunning = true
        lastError = nil
    }

    /// Ends the workout and saves it to Health.
    func end() async {
        guard let session else { return }
        session.end()
        if let builder {
            do {
                try await builder.endCollection(at: Date())
                _ = try await builder.finishWorkout()
            } catch {
                lastError = error.localizedDescription
            }
        }
        self.session = nil
        self.builder = nil
        isRunning = false
    }

    fileprivate func sessionEnded(error: Error?) {
        if let error { lastError = error.localizedDescription }
        session = nil
        builder = nil
        isRunning = false
    }
}

extension WorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession,
                                    didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState,
                                    date: Date) {
        guard toState == .ended || toState == .stopped else { return }
        Task { @MainActor in
            // Ended externally (e.g. from Control Center) — reflect it.
            if toState == .ended { self.sessionEnded(error: nil) }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in self.sessionEnded(error: error) }
    }
}
