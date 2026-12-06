import Foundation
import Observation
import SwiftData
import VBTCore
import WatchConnectivity

/// Receives sets from the watch and sends settings / deletions back.
@MainActor
@Observable
final class PhoneSync: NSObject {
    static let shared = PhoneSync()

    private(set) var isPaired = false
    private(set) var isWatchAppInstalled = false
    private(set) var isReachable = false
    /// Last time any set arrived from the watch.
    private(set) var lastReceived: Date? = UserDefaults.standard.object(forKey: "sync.lastReceived") as? Date
    /// The set in progress on the watch (nil when idle or not heard from).
    private(set) var live: LiveSetState? {
        didSet { if live != oldValue { updateLockScreen(previous: oldValue) } }
    }
    /// True between tapping "Start on Apple Watch" and the watch reporting in.
    private(set) var isStarting = false {
        didSet { if isStarting != oldValue { updateLockScreen() } }
    }
    private(set) var startError: String?
    /// True between tapping "End Set" and the watch reporting the set ended.
    private(set) var isEnding = false {
        didSet { if isEnding != oldValue { updateLockScreen() } }
    }
    private(set) var endError: String?

    /// Application context is replaced wholesale on every update, so keep the merged dict.
    @ObservationIgnored private var context: [String: Any] = [:]
    @ObservationIgnored private var startTimeout: Task<Void, Never>?
    @ObservationIgnored private var endTimeout: Task<Void, Never>?
    /// The values of the last "Start on Apple Watch", until the watch's live mirror shows them.
    @ObservationIgnored private var pendingStart: (values: [String: Any], exercise: Exercise, weightLb: Double)?

    /// Newest live state applied, so an older copy (the application context) can't replace it.
    @ObservationIgnored private var lastLiveSentAt = Date.distantPast
    @ObservationIgnored private var container: ModelContainer?
    @ObservationIgnored private var requestedThisLaunch = false

    private func updateLockScreen(previous: LiveSetState? = nil) {
        LockScreenActivity.shared.update(live: live, previous: previous, isStarting: isStarting, isEnding: isEnding)
    }

    /// A lock-screen button can launch the app in the background: give the session a moment to
    /// come up before sending to the watch.
    func waitUntilActivated() async {
        for _ in 0..<20 where WCSession.isSupported() && WCSession.default.activationState != .activated {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    func activate(container: ModelContainer) {
        self.container = container
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Ask the watch to resend everything it has (idempotent: sets upsert by id). Carries
    /// every deletion remembered here, so the watch drops those before resending (and a
    /// deletion still queued behind this request can't be overtaken by the resend).
    func requestFullHistory() {
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated, s.isPaired else { return }
        var request: [String: Any] = [SyncProtocol.requestAllKey: true]
        request.merge(TombstoneStore.allInfo) { _, new in new }
        nonisolated(unsafe) let payload = request
        if s.isReachable {
            s.sendMessage(payload, replyHandler: nil) { _ in
                WCSession.default.transferUserInfo(payload)
            }
        } else {
            s.transferUserInfo(payload)
        }
    }

    /// The user changed the threshold here: tell the watch (newest change wins).
    func pushThreshold(_ percent: Double) {
        guard let payload = ThresholdSettings.localChange(percent) else { return }
        updateContext(payload)
    }

    private func updateContext(_ values: [String: Any]) {
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated else { return }
        if context.isEmpty { context = s.applicationContext }
        context.merge(values) { _, new in new }
        try? s.updateApplicationContext(context)
    }

    /// Opens BenchVBT on the watch and starts a set at `weightLb`.
    func startOnWatch(exercise: Exercise = .benchPress, weightLb: Double, thresholdPercent: Double) async {
        startError = nil
        isStarting = true
        // Weight first, so the watch has it when the launch arrives.
        var values: [String: Any] = [SyncProtocol.startWeightKey: weightLb,
                                     SyncProtocol.startExerciseKey: exercise.rawValue,
                                     SyncProtocol.startRequestedAtKey: Date.now,
                                     SyncProtocol.thresholdKey: thresholdPercent]
        // With its time, so a newer change made on the watch isn't overwritten.
        if let at = ThresholdSettings.updatedAt { values[SyncProtocol.thresholdUpdatedAtKey] = at }
        updateContext(values)
        pendingStart = (values, exercise, weightLb)
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(values, replyHandler: nil, errorHandler: nil)
        }
        do {
            try await HealthService.shared.startWatchWorkout()
        } catch {
            isStarting = false
            startError = error.localizedDescription
            return
        }
        // The watch reports back via `live`; give up waiting after a while.
        startTimeout?.cancel()
        startTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard let self, !Task.isCancelled, self.isStarting else { return }
            self.isStarting = false
            self.startError = "The watch didn't respond. Open BenchVBT on the watch and try again."
        }
    }

    /// Ends the set on the watch (it saves and syncs as usual). Sent as an acknowledged
    /// message when the watch is reachable, otherwise queued; either way it names the set, so
    /// a late delivery can't end a different one.
    func endSetOnWatch() {
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated else {
            endError = "Can't reach the watch. End the set there."
            return
        }
        var message: [String: Any] = [SyncProtocol.commandKey: SyncProtocol.Command.endSet.rawValue]
        if let start = live?.startedAt { message[SyncProtocol.endSetStartedAtKey] = start }
        isEnding = true
        endError = nil
        nonisolated(unsafe) let payload = message
        if s.isReachable {
            s.sendMessage(payload, replyHandler: { _ in }, errorHandler: { _ in
                // Not delivered: queue it instead (the watch checks it's still the same set).
                WCSession.default.transferUserInfo(payload)
            })
        } else {
            s.transferUserInfo(payload)
        }
        endTimeout?.cancel()
        endTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard let self, !Task.isCancelled, self.isEnding else { return }
            self.isEnding = false
            self.endError = "The watch hasn't ended the set yet. Raise your wrist to wake it, or end it there."
        }
    }

    private func endFinished() {
        isEnding = false
        endError = nil
        endTimeout?.cancel()
    }

    /// Ask the watch for its current state (e.g. when the phone app comes to the foreground).
    func pingWatch() {
        send(command: .ping)
    }

    private func send(command: SyncProtocol.Command) {
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated else { return }
        // Instant messages only: a queued "end set" delivered later could end a different set.
        guard s.isReachable else {
            return
        }
        s.sendMessage([SyncProtocol.commandKey: command.rawValue], replyHandler: nil, errorHandler: nil)
    }

    /// Mirror a phone-side edit (e.g. spotted reps) to the watch, so its copy — which it
    /// resends on every full-history request — doesn't overwrite the change. Held until the
    /// session is active if it isn't yet.
    func send(_ sets: [BenchSet]) {
        guard !sets.isEmpty else { return }
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated,
              let data = SyncProtocol.encode(sets.map(\.record)) else {
            PendingEditStore.add(sets.map(\.uuid))
            return
        }
        s.transferUserInfo([SyncProtocol.setsKey: data])
    }

    /// Mirror a phone-side delete to the watch. Remembered here either way, so the watch's
    /// copy can't come back; held until the session is active if it isn't yet.
    func sendDeletion(_ ids: [UUID]) {
        guard !ids.isEmpty else { return }
        let s = WCSession.default
        let active = WCSession.isSupported() && s.activationState == .activated
        TombstoneStore.record(ids, sent: active)
        if active { s.transferUserInfo(TombstoneStore.info(for: ids)) }
    }

    /// Deletions and edits made before the session came up, and a threshold changed meanwhile.
    private func flushAfterActivation() {
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated else { return }
        let unsent = TombstoneStore.takeUnsent()
        if !unsent.isEmpty { s.transferUserInfo(TombstoneStore.info(for: unsent)) }
        let edited = PendingEditStore.take()
        if !edited.isEmpty, let context = container?.mainContext {
            let sets = ((try? context.fetch(FetchDescriptor<BenchSet>())) ?? []).filter { edited.contains($0.uuid) }
            send(sets)
        }
        if ThresholdSettings.updatedAt != nil { updateContext(ThresholdSettings.currentPayload) }
    }

    /// The watch started before our weight/lift reached it (cold launch): send them again now
    /// that it's listening. It applies them to the running set.
    private func resendStartIfWrong(_ state: LiveSetState) {
        guard let p = pendingStart else { return }
        let requestedAt = p.values[SyncProtocol.startRequestedAtKey] as? Date ?? .distantPast
        guard StartRequest.isPending(requestedAt) else { pendingStart = nil; return }
        if abs(state.weightLb - p.weightLb) < 0.1, (state.exercise ?? .benchPress) == p.exercise {
            pendingStart = nil
            return
        }
        let s = WCSession.default
        guard s.isReachable else { return }
        nonisolated(unsafe) let values = p.values
        s.sendMessage(values, replyHandler: nil, errorHandler: nil)
    }

    fileprivate func refreshState() {
        let s = WCSession.default
        isPaired = s.isPaired
        isWatchAppInstalled = s.isWatchAppInstalled
        isReachable = s.isReachable
        if !s.isReachable, let l = live, Date.now.timeIntervalSince(l.sentAt) > 60 { live = nil }
        if !requestedThisLaunch, s.activationState == .activated, s.isPaired {
            requestedThisLaunch = true
            requestFullHistory()
        }
    }

    fileprivate func apply(_ info: [String: Any]) {
        if let data = info[SyncProtocol.liveKey] as? Data,
           let state = SyncProtocol.decode(LiveSetState.self, from: data),
           LiveStateFilter.accept(state, lastSentAt: lastLiveSentAt) {
            lastLiveSentAt = state.sentAt
            live = state.isActive ? state : nil
            // The workout ended on the watch: the session's over, so close the Lock Screen card.
            if !state.isActive, let ended = state.workoutEndedAt {
                LockScreenActivity.shared.workoutEnded(at: ended)
            }
            if state.isActive {
                isStarting = false
                startError = nil
                startTimeout?.cancel()
                resendStartIfWrong(state)
            } else {
                endFinished()
            }
        }
        // The watch's threshold, if changed there more recently than here.
        ThresholdSettings.applyRemote(info)
        guard let context = container?.mainContext else { return }
        if let deleted = SyncProtocol.deletions(in: info) {
            context.deleteSets(withIDs: deleted.ids, deletedAt: deleted.dates)
        }
        if let data = info[SyncProtocol.setsKey] as? Data,
           let records = SyncProtocol.decode([SetRecord].self, from: data), !records.isEmpty {
            context.upsert(records)
            // The set we were ending arrived (the idle live message may not have, if the watch
            // went out of reach right after saving).
            if let start = live?.startedAt, records.contains(where: { abs($0.date.timeIntervalSince(start)) < 1 }) {
                live = nil
                endFinished()
            }
            lastReceived = .now
            UserDefaults.standard.set(lastReceived, forKey: "sync.lastReceived")
        }
    }
}

extension PhoneSync: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        nonisolated(unsafe) let context = session.receivedApplicationContext
        Task { @MainActor in
            self.refreshState()
            self.apply(context)
            self.flushAfterActivation()
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // Switched to a different watch: reactivate for the new one.
        WCSession.default.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.refreshState() }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.refreshState() }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        nonisolated(unsafe) let info = userInfo
        Task { @MainActor in self.apply(info) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        nonisolated(unsafe) let info = message
        Task { @MainActor in self.apply(info) }
    }

    /// The watch's latest live state (fallback for dropped live messages).
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        nonisolated(unsafe) let info = applicationContext
        Task { @MainActor in self.apply(info) }
    }
}
