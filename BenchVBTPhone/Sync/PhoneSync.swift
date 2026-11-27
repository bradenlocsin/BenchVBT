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
    private(set) var live: LiveSetState?
    /// True between tapping "Start on Apple Watch" and the watch reporting in.
    private(set) var isStarting = false
    private(set) var startError: String?

    /// Application context is replaced wholesale on every update, so keep the merged dict.
    @ObservationIgnored private var context: [String: Any] = [:]
    @ObservationIgnored private var startTimeout: Task<Void, Never>?

    @ObservationIgnored private var container: ModelContainer?
    @ObservationIgnored private var requestedThisLaunch = false

    func activate(container: ModelContainer) {
        self.container = container
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Ask the watch to resend everything it has (idempotent: sets upsert by id).
    func requestFullHistory() {
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated, s.isPaired else { return }
        if s.isReachable {
            s.sendMessage([SyncProtocol.requestAllKey: true], replyHandler: nil) { _ in
                s.transferUserInfo([SyncProtocol.requestAllKey: true])
            }
        } else {
            s.transferUserInfo([SyncProtocol.requestAllKey: true])
        }
    }

    /// Velocity-loss threshold → watch (latest value wins).
    func pushThreshold(_ percent: Double) {
        updateContext([SyncProtocol.thresholdKey: percent])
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
        let values: [String: Any] = [SyncProtocol.startWeightKey: weightLb,
                                     SyncProtocol.startExerciseKey: exercise.rawValue,
                                     SyncProtocol.startRequestedAtKey: Date.now,
                                     SyncProtocol.thresholdKey: thresholdPercent]
        updateContext(values)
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

    /// Ends the set on the watch (it saves and syncs as usual).
    func endSetOnWatch() {
        send(command: .endSet)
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
            if command == .endSet { startError = "Can't reach the watch — end the set there." }
            return
        }
        s.sendMessage([SyncProtocol.commandKey: command.rawValue], replyHandler: nil, errorHandler: nil)
    }

    /// Mirror a phone-side edit (e.g. spotted reps) to the watch, so its copy — which it
    /// resends on every full-history request — doesn't overwrite the change.
    func send(_ sets: [BenchSet]) {
        let s = WCSession.default
        guard !sets.isEmpty, WCSession.isSupported(), s.activationState == .activated,
              let data = SyncProtocol.encode(sets.map(\.record)) else { return }
        s.transferUserInfo([SyncProtocol.setsKey: data])
    }

    /// Mirror a phone-side delete to the watch.
    func sendDeletion(_ ids: [UUID]) {
        let s = WCSession.default
        guard !ids.isEmpty, WCSession.isSupported(), s.activationState == .activated,
              let data = SyncProtocol.encode(ids) else { return }
        s.transferUserInfo([SyncProtocol.deletedKey: data])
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
           let state = SyncProtocol.decode(LiveSetState.self, from: data) {
            live = state.isActive ? state : nil
            if state.isActive {
                isStarting = false
                startError = nil
                startTimeout?.cancel()
            }
        }
        guard let context = container?.mainContext else { return }
        if let data = info[SyncProtocol.deletedKey] as? Data,
           let ids = SyncProtocol.decode([UUID].self, from: data) {
            context.deleteSets(withIDs: ids)
        }
        if let data = info[SyncProtocol.setsKey] as? Data,
           let records = SyncProtocol.decode([SetRecord].self, from: data), !records.isEmpty {
            context.upsert(records)
            lastReceived = .now
            UserDefaults.standard.set(lastReceived, forKey: "sync.lastReceived")
        }
    }
}

extension PhoneSync: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.refreshState() }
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
}
