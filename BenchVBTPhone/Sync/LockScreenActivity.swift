import ActivityKit
import Foundation
import os
import VBTCore

/// The lift and weight the next "Start on Apple Watch" uses. Shared by the Today card and the
/// lock-screen buttons. The weight is remembered per lift (bench keeps the original key).
enum NextSetStore {
    static let exerciseKey = "start.exercise"

    static var exercise: Exercise { Exercise(stored: UserDefaults.standard.string(forKey: exerciseKey)) }

    static func weightKey(_ e: Exercise) -> String { e == .benchPress ? "start.weightLb" : "start.weightLb.\(e.rawValue)" }

    static func weight(for e: Exercise) -> Double {
        UserDefaults.standard.object(forKey: weightKey(e)) as? Double ?? e.defaultWeightLb
    }

    static func setWeight(_ w: Double, for e: Exercise) {
        UserDefaults.standard.set(min(995, max(e.minWeightLb, w)), forKey: weightKey(e))
    }
}

/// Keeps the lock-screen Live Activity in step with the watch: it starts with the first set,
/// shows each set live, then a rest timer with controls for the next set, and ends after a long
/// rest or when the user taps Finish.
@MainActor
final class LockScreenActivity {
    static let shared = LockScreenActivity()
    static let enabledKey = "lockScreen.enabled"
    /// A rest longer than this ends the session.
    static let sessionTimeout: TimeInterval = 45 * 60

    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    private typealias State = WorkoutActivityAttributes.ContentState
    private var activity: Activity<WorkoutActivityAttributes>?
    private var lastPushed: State?
    private var lastSet: (state: LiveSetState, endedAt: Date)?
    /// iOS only starts a Live Activity while the app is in front. A start that came while it was
    /// in the background (a set begun on the watch) waits here for the next foreground.
    private var pendingStart: State?
    private var demoShown = false
    private let log = Logger(subsystem: "BenchVBT", category: "LockScreen")
    private static let lastSetEndedKey = "lockScreen.lastSetEndedAt"

    private init() {
        // Pick up a session left running by a previous launch (or the launch a lock-screen
        // button started).
        activity = Self.existing()
        lastPushed = activity?.content.state
    }

    /// A session that's still showing. `.pending` = waiting for the user to allow Live Activities.
    private static func existing() -> Activity<WorkoutActivityAttributes>? {
        Activity<WorkoutActivityAttributes>.activities.first { isShowing($0) }
    }

    private static func isShowing(_ a: Activity<WorkoutActivityAttributes>) -> Bool {
        a.activityState == .active || a.activityState == .pending || a.activityState == .stale
    }

    /// Called whenever the watch's live state or the start/end flags change.
    func update(live: LiveSetState?, previous: LiveSetState?, isStarting: Bool, isEnding: Bool) {
        if let previous, previous.isActive, live == nil, previous.repCount > 0 {
            lastSet = (previous, .now)
            UserDefaults.standard.set(Date.now, forKey: Self.lastSetEndedKey)
        }
        guard Self.isEnabled else { endNow(); return }

        let state: State
        if let live, live.isActive {
            let lift = live.exercise ?? .benchPress
            state = State(phase: live.phase == .running ? .running : .starting,
                          liftName: lift.name, liftShortName: lift.shortName, weightLb: live.weightLb,
                          repCount: live.repCount, lastMCV: live.lastMCV, dropPercent: live.dropPercent,
                          thresholdPercent: live.thresholdPercent, hasTarget: lift.hasVelocityTargetBuzz,
                          targetHit: live.rackIt, repMCVs: Array(live.repMCVs.suffix(State.maxBars)),
                          isEnding: isEnding)
        } else if isStarting {
            let lift = NextSetStore.exercise
            state = State(phase: .starting, liftName: lift.name, liftShortName: lift.shortName,
                          weightLb: NextSetStore.weight(for: lift))
        } else if activity != nil || pendingStart != nil {
            state = restingState()
            if let since = state.restSince, Date.now.timeIntervalSince(since) > Self.sessionTimeout {
                endNow()
                return
            }
        } else {
            return // nothing to show, and no session yet
        }
        push(state)
    }

    /// The watch's workout ended. Ignored if a set has started since (an old message).
    func workoutEnded(at date: Date) {
        if let since = lastPushed?.restSince, date < since { return }
        endNow()
    }

    /// The next set's weight or lift changed (lock-screen button or the Today card).
    func nextSetChanged() {
        if activity == nil { activity = Self.existing(); lastPushed = activity?.content.state }
        guard let activity, activity.content.state.phase == .resting else { return }
        push(restingState())
    }

    private func restingState() -> State {
        let lift = NextSetStore.exercise
        var s = State(phase: .resting, liftName: lift.name, liftShortName: lift.shortName,
                      weightLb: NextSetStore.weight(for: lift))
        s.restSince = lastSet?.endedAt ?? lastPushed?.restSince ?? .now
        if let last = lastSet?.state {
            s.lastSetReps = last.repCount
            s.lastSetBestMCV = last.bestMCV
            s.lastSetDropPercent = last.dropPercent
            s.lastSetWeightLb = last.weightLb
        } else if let prev = lastPushed {
            s.lastSetReps = prev.lastSetReps
            s.lastSetBestMCV = prev.lastSetBestMCV
            s.lastSetDropPercent = prev.lastSetDropPercent
            s.lastSetWeightLb = prev.lastSetWeightLb
        }
        return s
    }

    private func push(_ state: State) {
        guard state != lastPushed else { return }
        lastPushed = state
        // Resting goes stale (dimmed) once the session would time out.
        let stale = state.restSince.map { $0.addingTimeInterval(Self.sessionTimeout) }
        let content = ActivityContent(state: state, staleDate: stale, relevanceScore: state.phase == .resting ? 50 : 100)
        if let activity, Self.isShowing(activity) {
            nonisolated(unsafe) let current = activity
            Task { await current.update(content) }
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        do {
            activity = try Activity.request(attributes: WorkoutActivityAttributes(sessionStart: .now), content: content)
            pendingStart = nil
        } catch {
            log.info("Live Activity not started yet: \(error.localizedDescription, privacy: .public)")
            pendingStart = state
        }
    }

    /// The app came to the front: start a session the background couldn't, or bring back the
    /// rest card if a set ended recently (e.g. the app was closed in between).
    func appBecameActive() {
        if startDemoIfRequested() { return }
        guard Self.isEnabled, activity == nil else { return }
        if let pending = pendingStart {
            lastPushed = nil
            push(pending)
        } else if let ended = UserDefaults.standard.object(forKey: Self.lastSetEndedKey) as? Date,
                  Date.now.timeIntervalSince(ended) < Self.sessionTimeout {
            var s = restingState()
            s.restSince = ended
            push(s)
        }
    }

    func endNow() {
        guard let activity else { return }
        self.activity = nil
        lastPushed = nil
        lastSet = nil
        pendingStart = nil
        UserDefaults.standard.removeObject(forKey: Self.lastSetEndedKey)
        nonisolated(unsafe) let ending = activity
        Task { await ending.end(nil, dismissalPolicy: .immediate) }
    }

    // MARK: Screenshots

    /// `-demoLockScreen running|resting` starts the activity with sample data.
    private func startDemoIfRequested() -> Bool {
        let args = ProcessInfo.processInfo.arguments
        guard !demoShown, let i = args.firstIndex(of: "-demoLockScreen") else { return false }
        demoShown = true
        let mode = i + 1 < args.count ? args[i + 1] : "running"
        var s = State(phase: .running, liftName: Exercise.benchPress.name, liftShortName: "Bench", weightLb: 225,
                      repCount: 5, lastMCV: 0.41, dropPercent: 14, thresholdPercent: 20, hasTarget: true,
                      repMCVs: [0.48, 0.47, 0.45, 0.43, 0.41])
        if mode == "resting" {
            s = State(phase: .resting, liftName: Exercise.benchPress.name, liftShortName: "Bench", weightLb: 230)
            s.restSince = .now.addingTimeInterval(-83)
            s.lastSetReps = 8; s.lastSetBestMCV = 0.48; s.lastSetDropPercent = 21; s.lastSetWeightLb = 225
        }
        for a in Activity<WorkoutActivityAttributes>.activities { nonisolated(unsafe) let old = a; Task { await old.end(nil, dismissalPolicy: .immediate) } }
        activity = nil
        lastPushed = nil
        push(s)
        return true
    }
}

/// What the lock-screen buttons do (they run in the app's process).
@MainActor
enum LockScreenActions {
    static func endSet() async {
        await PhoneSync.shared.waitUntilActivated()
        PhoneSync.shared.endSetOnWatch()
    }

    static func startNextSet() async {
        await PhoneSync.shared.waitUntilActivated()
        let lift = NextSetStore.exercise
        let threshold = UserDefaults.standard.object(forKey: PhoneSettingsKeys.threshold) as? Double ?? 20
        await PhoneSync.shared.startOnWatch(exercise: lift, weightLb: NextSetStore.weight(for: lift), thresholdPercent: threshold)
    }

    static func adjustNextWeight(by delta: Double) async {
        let lift = NextSetStore.exercise
        NextSetStore.setWeight(NextSetStore.weight(for: lift) + delta, for: lift)
        LockScreenActivity.shared.nextSetChanged()
    }

    static func finish() async {
        LockScreenActivity.shared.endNow()
    }
}
