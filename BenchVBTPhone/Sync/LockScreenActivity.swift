import ActivityKit
import Foundation
import os
import VBTCore

/// The lift and weight the next "Start on Apple Watch" uses. Shared by the Today card and the
/// lock-screen buttons. The weight is remembered per lift (bench keeps the original key).
@MainActor
enum NextSetStore {
    static let exerciseKey = "start.exercise"

    static var exercise: Exercise { Exercise(stored: DemoData.defaults.string(forKey: exerciseKey)) }

    static func weightKey(_ e: Exercise) -> String { e == .benchPress ? "start.weightLb" : "start.weightLb.\(e.rawValue)" }

    static func weight(for e: Exercise) -> Double {
        DemoData.defaults.object(forKey: weightKey(e)) as? Double ?? e.defaultWeightLb
    }

    static func setWeight(_ w: Double, for e: Exercise) {
        DemoData.defaults.set(min(995, max(e.minWeightLb, w)), forKey: weightKey(e))
    }
}

/// Keeps the lock-screen Live Activity in step with the watch: it starts with the first set,
/// shows each set live, then a rest timer with controls for the next set, and ends after a long
/// rest or when the user dismisses it.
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
    private var dismissed: State?
    private var lastSet: (state: LiveSetState, endedAt: Date)?
    /// iOS only starts a Live Activity while the app is in front. A start that came while it was
    /// in the background (a set begun on the watch) waits here for the next foreground.
    private var pendingStart: State?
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
        guard !DemoData.isRequested else { return }
        if let dismissed {
            // An explicit dismissal lasts for this set, including a pending start.
            // A different set should still get its own Live Activity.
            if let live {
                if let id = dismissed.setID {
                    if id == live.setID { return }
                } else if let start = dismissed.setStart {
                    if start == live.startedAt { return }
                } else {
                    self.dismissed?.setID = live.setID
                    self.dismissed?.setStart = live.startedAt
                    return
                }
            } else if isStarting { return }
            self.dismissed = nil
            if live == nil { return }
        }
        if let previous, previous.phase == .idle, live == nil, previous.repCount > 0 {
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
                          targetHit: live.targetRep != nil, repMCVs: Array(live.repMCVs.suffix(State.maxBars)),
                          isEnding: isEnding, setID: live.setID,
                          targetRep: live.targetRep, setStart: live.startedAt)
        } else if isStarting {
            let lift = NextSetStore.exercise
            state = State(phase: .starting, liftName: lift.name, liftShortName: lift.shortName,
                          weightLb: NextSetStore.weight(for: lift))
        } else if activity != nil || pendingStart != nil {
            guard lastSet != nil || lastPushed?.restSince != nil else { endNow(); return }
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
        if let since = lastPushed?.setStart, date < since { return }
        endNow()
    }

    /// The next set's weight or lift changed (lock-screen button or the Today card).
    func nextSetChanged() {
        guard !DemoData.isRequested else { return }
        if activity == nil { activity = Self.existing(); lastPushed = activity?.content.state }
        guard let activity, activity.content.state.phase == .resting else { return }
        push(restingState())
    }

    /// The saved snapshot may contain end-only reps or an edit made during rest.
    func revise(_ record: SetRecord) {
        guard lastPushed?.phase == .resting, lastSet?.state.setID == record.id || lastPushed?.lastSetID == record.id else { return }
        lastSet?.state.repCount = record.reps
        lastSet?.state.bestMCV = record.bestMCV
        lastSet?.state.dropPercent = record.velocityLossPercent
        lastSet?.state.weightLb = record.weightLb
        var s = restingState()
        s.lastSetID = record.id
        s.lastSetReps = record.reps
        s.lastSetBestMCV = record.bestMCV
        s.lastSetDropPercent = record.velocityLossPercent
        s.lastSetWeightLb = record.weightLb
        push(s)
    }

    private func restingState() -> State {
        let lift = NextSetStore.exercise
        var s = State(phase: .resting, liftName: lift.name, liftShortName: lift.shortName,
                      weightLb: NextSetStore.weight(for: lift))
        s.restSince = lastSet?.endedAt ?? lastPushed?.restSince ?? .now
        if let last = lastSet?.state {
            s.lastSetID = last.setID
            s.lastSetReps = last.repCount
            s.lastSetBestMCV = last.bestMCV
            s.lastSetDropPercent = last.dropPercent
            s.lastSetWeightLb = last.weightLb
        } else if let prev = lastPushed {
            s.lastSetID = prev.lastSetID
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
        guard Self.isEnabled else { endNow(); return }
        if let since = lastPushed?.restSince, Date.now.timeIntervalSince(since) >= Self.sessionTimeout {
            endNow()
            return
        }
        if let a = activity, !Self.isShowing(a) { endNow(); return }
        guard activity == nil else { return }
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

    func dismissCurrent() {
        if let state = lastPushed, state.phase != .resting { dismissed = state }
        endNow()
    }

    func endNow() {
        let existing = activity
        self.activity = nil
        lastPushed = nil
        lastSet = nil
        pendingStart = nil
        UserDefaults.standard.removeObject(forKey: Self.lastSetEndedKey)
        guard let existing else { return }
        nonisolated(unsafe) let ending = existing
        Task { await ending.end(nil, dismissalPolicy: .immediate) }
    }


}

/// What the lock-screen buttons do (they run in the app's process).
@MainActor
enum LockScreenActions {
    static func endSet(id: UUID?, start: Date?) async {
        guard !DemoData.isRequested else { return }
        let sync = PhoneSync.shared
        await sync.waitUntilActivated()
        sync.pingWatch()
        for _ in 0..<15 where sync.live == nil { try? await Task.sleep(for: .milliseconds(100)) }
        guard let live = sync.live else { return }
        if let id {
            guard live.setID == id else { return }
        } else {
            guard let start, let actual = live.startedAt, abs(actual.timeIntervalSince(start)) < 1 else { return }
        }
        sync.endSetOnWatch(expectedID: id)
    }

    static func startNextSet() async {
        guard !DemoData.isRequested else { return }
        await PhoneSync.shared.waitUntilActivated()
        let lift = NextSetStore.exercise
        let threshold = UserDefaults.standard.object(forKey: PhoneSettingsKeys.threshold) as? Double ?? 20
        await PhoneSync.shared.startOnWatch(exercise: lift, weightLb: NextSetStore.weight(for: lift), thresholdPercent: threshold)
    }

    static func adjustNextWeight(by delta: Double) async {
        guard !DemoData.isRequested else { return }
        let lift = NextSetStore.exercise
        NextSetStore.setWeight(NextSetStore.weight(for: lift) + delta, for: lift)
        LockScreenActivity.shared.nextSetChanged()
    }

    static func dismiss() async {
        guard !DemoData.isRequested else { return }
        LockScreenActivity.shared.dismissCurrent()
    }
}
