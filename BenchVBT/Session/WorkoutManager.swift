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
    /// In-flight `recover()`, awaited by `startIfNeeded`.
    @ObservationIgnored private var recovery: Task<Void, Never>?
    /// In-flight start, so overlapping `startIfNeeded` calls share one session.
    @ObservationIgnored private var starting: Task<Void, Error>?

    private(set) var isRunning = false
    private(set) var lastError: String?
    /// Called when the workout ends without "End Workout" (Control Center, another workout
    /// app, or a HealthKit failure), so a set in progress can be saved.
    @ObservationIgnored var onEndedExternally: (() -> Void)?

    func requestAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable(), !authorizationRequested else { return }
        let share: Set<HKSampleType> = [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned)]
        let read: Set<HKObjectType> = [HKObjectType.workoutType(), HKQuantityType(.heartRate),
                                       HKQuantityType(.activeEnergyBurned)]
        try await store.requestAuthorization(toShare: share, read: read)
        authorizationRequested = true
    }

    func startIfNeeded() async throws {
        // A relaunch may still be picking up the previous workout: wait and use that one
        // rather than starting a second HKWorkoutSession alongside it.
        if let recovery { await recovery.value }
        // Another start is already under way (e.g. a set ended from the phone while
        // HealthKit was starting, then started again): share its result.
        if let starting {
            try await starting.value
            return
        }
        guard session == nil else { return }
        let task = Task { try await self.beginSession() }
        starting = task
        defer { starting = nil }
        try await task.value
    }

    private func beginSession() async throws {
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

    /// The app was relaunched (crash, or watchOS killed it) while its workout was still
    /// active. Pick the session back up so the next set keeps 800 Hz and the workout still
    /// gets saved to Health; if it's already over, finish it cleanly instead of orphaning it.
    /// `startIfNeeded` waits for this, so a Start Set tapped meanwhile adopts the recovered
    /// workout instead of racing it.
    func recover() async {
        if let recovery {
            await recovery.value
            return
        }
        guard session == nil else { return }
        let task = Task { await self.recoverSession() }
        recovery = task
        await task.value
        recovery = nil
    }

    private func recoverSession() async {
        let recovered: HKWorkoutSession?
        do {
            recovered = try await store.recoverActiveWorkoutSession()
        } catch {
            lastError = error.localizedDescription
            return
        }
        guard let recovered else { return }
        let builder = recovered.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: store,
                                                     workoutConfiguration: recovered.workoutConfiguration)
        recovered.delegate = self
        // A workout started anyway (shouldn't happen now that starts wait for recovery):
        // keep that one and close the recovered session properly instead of leaving it
        // running unowned. Its delegate callback is ignored since it isn't `session`.
        guard session == nil else {
            if recovered.state != .ended { recovered.end() }
            await finish(builder)
            return
        }
        switch recovered.state {
        case .running, .paused, .prepared:
            session = recovered
            self.builder = builder
            if recovered.state == .paused { recovered.resume() }
            isRunning = true
            lastError = nil
        default:
            if recovered.state != .ended { recovered.end() }
            await finish(builder)
        }
    }

    /// Ends the workout and saves it to Health.
    func end() async {
        // A recovery still in flight would otherwise adopt the workout right after this
        // returned, leaving it running after the user ended it.
        if let recovery { await recovery.value }
        guard let session else { return }
        // Clear first: ending fires the delegate, which must not treat this as external.
        let builder = self.builder
        self.session = nil
        self.builder = nil
        isRunning = false
        session.end()
        if let builder { await finish(builder) }
    }

    /// Saves what was collected to Health; throws away a workout that never began collecting.
    private func finish(_ builder: HKLiveWorkoutBuilder) async {
        do {
            try await builder.endCollection(at: Date())
            _ = try await builder.finishWorkout()
        } catch {
            lastError = error.localizedDescription
            builder.discardWorkout()
        }
    }

    fileprivate func sessionEnded(_ ended: HKWorkoutSession, error: Error?) {
        guard ended === session else { return } // already handled by `end()`
        if let error { lastError = error.localizedDescription }
        let builder = self.builder
        session = nil
        self.builder = nil
        isRunning = false
        if [.running, .paused, .prepared, .stopped].contains(ended.state) { ended.end() }
        onEndedExternally?()
        if let builder { Task { await finish(builder) } }
    }
}

extension WorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession,
                                    didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState,
                                    date: Date) {
        guard toState == .ended else { return }
        // Ended externally (e.g. from Control Center) — reflect it.
        Task { @MainActor in self.sessionEnded(workoutSession, error: nil) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in self.sessionEnded(workoutSession, error: error) }
    }
}
