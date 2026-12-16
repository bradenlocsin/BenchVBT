import Foundation
import SwiftData
import VBTCore
import WatchConnectivity

/// Pushes saved sets to the iPhone app and applies the phone's requests.
/// Uses `transferUserInfo`, which is queued and delivered even if the phone app isn't running.
@MainActor
final class WatchSync: NSObject {
    static let shared = WatchSync()
    private var container: ModelContainer?
    private let pendingTraceKey = "repvel.pendingTraceIDs"
    private let initialSyncKey = "sync.initialHistorySent.v1"
    /// `startRequestedAt` of the last phone start we applied; the application context is
    /// redelivered on every launch and must not re-apply the same request.
    private var appliedStartRequest: Date?
    /// Application context is replaced wholesale on every update (live state, threshold), so
    /// keep the merged dict.
    private var context: [String: Any] = [:]

    func activate(container: ModelContainer) {
        self.container = container
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(_ sets: [BenchSet]) { TransferQueue.send(sets) }

    private var pendingTraces: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: pendingTraceKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: pendingTraceKey) }
    }

    func sendTrace(_ id: UUID) {
        guard TraceStore.load(id) != nil else { pendingTraces.remove(id.uuidString); return }
        guard TransferQueue.canTransfer else {
            pendingTraces.insert(id.uuidString)
            return
        }
        pendingTraces.remove(id.uuidString)
        let info = [SyncProtocol.traceKey: id.uuidString]
        WCSession.default.transferFile(TraceStore.url(id), metadata: info)
    }

    func deleteTrace(_ id: UUID, notify: Bool = true) {
        pendingTraces.remove(id.uuidString)
        if WCSession.isSupported(), WCSession.default.activationState == .activated {
            for transfer in WCSession.default.outstandingFileTransfers
                where transfer.file.metadata?[SyncProtocol.traceKey] as? String == id.uuidString {
                transfer.cancel()
            }
        }
        if notify { TraceDeletion.send(id) }
        TraceDeletion.remember(id)
        TraceStore.remove(id)
    }

    func retrySync() {
        guard let context = container?.mainContext else { return }
        do {
            try SyncInbox.retry(in: context)
            SetSession.shared.syncIssue = nil
        } catch { SetSession.shared.syncIssue = "Some sets need to sync. Retry when space is available." }
        guard TransferQueue.canTransfer else { return }
        let unsent = TombstoneStore.takeUnsent()
        if !unsent.isEmpty { transfer(TombstoneStore.info(for: unsent)) }
        TransferQueue.flush(context)
        TraceDeletion.flush()
        for id in pendingTraces.compactMap(UUID.init(uuidString:)) { sendTrace(id) }
    }

    /// Mirror a watch-side delete to the phone. Remembered here either way, so the phone's
    /// copy can't come back; held until the session is active if it isn't yet.
    func sendDeletion(_ ids: [UUID]) {
        guard !ids.isEmpty else { return }
        let s = WCSession.default
        let active = TransferQueue.canTransfer
        TombstoneStore.record(ids, sent: active)
        for id in ids { deleteTrace(id, notify: false) }
        if active { s.transferUserInfo(TombstoneStore.info(for: ids)) }
    }

    /// The user changed the threshold on the watch: tell the phone (newest change wins).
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

    /// Live mirror for the phone. An instant message when the phone is reachable; the latest
    /// state also goes into the application context, which the phone gets the next time it
    /// hears from the watch, so a dropped message (phone app in the background, out of reach
    /// for a moment) can't leave its live card stuck on an old count.
    func sendLive(_ state: LiveSetState) {
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated,
              let data = SyncProtocol.encode(state) else {
            SetSession.shared.noteMirror(state, "session unavailable")
            return
        }
        let payload = [SyncProtocol.liveKey: data]
        updateContext(payload)
        guard s.isReachable else {
            SetSession.shared.noteMirror(state, "phone unreachable")
            return
        }
        // Keep the request open until the phone finishes updating ActivityKit. Older
        // companions only implement the one-way callback. Keep that path on failure.
        s.sendMessage(payload, replyHandler: { response in
            let count = response["activityReps"] as? Int
            Task { @MainActor in
                SetSession.shared.noteMirror(state, count.map { "phone ack, activity rep \($0)" } ?? "phone ack, no matching activity")
            }
        }, errorHandler: { _ in
            Task { @MainActor in SetSession.shared.noteMirror(state, "no reply") }
            let session = WCSession.default
            guard session.activationState == .activated, session.isReachable,
                  session.applicationContext[SyncProtocol.liveKey] as? Data == data else { return }
            session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
        })
    }

    /// Resolves once WCSession has activated (or after `timeout`), so a launch from the
    /// phone can read the weight it sent before starting the set.
    func waitUntilActivated(timeout: Duration = .seconds(2)) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while WCSession.isSupported(), WCSession.default.activationState != .activated, clock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        apply(WCSession.default.receivedApplicationContext)
    }

    /// After a launch from the phone: wait (up to `timeout`) until the phone's start values
    /// for this launch have arrived and been applied.
    func waitForFreshStartRequest(timeout: Duration) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if StartRequest.isForThisLaunch(appliedStartRequest) { return }
            apply(WCSession.default.receivedApplicationContext)
            if StartRequest.isForThisLaunch(appliedStartRequest) { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// Resends every set, with every deletion remembered here so the phone drops any copy
    /// it still has.
    func sendAll() {
        guard let context = container?.mainContext,
              let all = try? context.fetch(FetchDescriptor<BenchSet>()) else { return }
        let tombstones = TombstoneStore.current
        if !tombstones.isEmpty { transfer(TombstoneStore.allInfo) }
        TransferQueue.send(all.filter { !tombstones.contains($0.uuid) }, history: true)
    }

    private func transfer(_ info: [String: Any]) {
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated else { return }
        s.transferUserInfo(info)
    }

    fileprivate func activated() {
        retrySync()
        if TransferQueue.canTransfer, !UserDefaults.standard.bool(forKey: initialSyncKey) {
            sendAll()
            UserDefaults.standard.set(true, forKey: initialSyncKey)
        }
        apply(WCSession.default.receivedApplicationContext)
        refreshLiveIfNeeded()
        // A threshold changed here while the session was down.
        if ThresholdSettings.updatedAt != nil { updateContext(ThresholdSettings.currentPayload) }
    }

    fileprivate func refreshLiveIfNeeded() {
        let state = SetSession.shared.liveState
        if state.isActive || state.restStartedAt != nil || state.workoutEndedAt != nil {
            sendLive(state)
        }
    }

    fileprivate func apply(_ info: [String: Any]) {
        ThresholdSettings.applyRemote(info)
        // Only honour the phone's weight for a fresh start request; the application
        // context is redelivered on every launch.
        if let w = info[SyncProtocol.startWeightKey] as? Double, w > 0,
           let at = info[SyncProtocol.startRequestedAtKey] as? Date,
           StartRequest.shouldApply(requestedAt: at, lastApplied: appliedStartRequest) {
            appliedStartRequest = at
            let exercise = Exercise(stored: info[SyncProtocol.startExerciseKey] as? String)
            UserDefaults.standard.set(exercise.rawValue, forKey: SettingsKeys.exercise)
            UserDefaults.standard.set(w, forKey: SettingsKeys.weight(for: exercise))
            // A set already running for this request (values arrived late): fix it up.
            if let start = SetSession.shared.currentSetStart, start.timeIntervalSince(at) > -5 {
                SetSession.shared.adoptPhoneStart(exercise: exercise, weightLb: w)
            }
        }
        if let raw = info[SyncProtocol.commandKey] as? String, let command = SyncProtocol.Command(rawValue: raw) {
            switch command {
            case .endSet:
                // Only end the set the phone was looking at (a queued command may arrive late).
                let target = info[SyncProtocol.endSetStartedAtKey] as? Date
                let current = SetSession.shared.currentSetStart
                let targetID = (info[SyncProtocol.endSetIDKey] as? String).flatMap(UUID.init(uuidString:))
                let matches = targetID.map { $0 == SetSession.shared.liveState.setID }
                    ?? (target.flatMap { date in current.map { abs($0.timeIntervalSince(date)) < 1 } } ?? false)
                if matches, let context = container?.mainContext { SetSession.shared.endSet(context: context, origin: "iPhone") }
            case .ping:
                SetSession.shared.publishLive()
            }
        }
        // Deletions first: a full-history request carries the phone's, and the resend must
        // not include those sets.
        if let raw = info[SyncProtocol.deleteTraceKey] as? String, let id = UUID(uuidString: raw) {
            deleteTrace(id, notify: false)
        }
        guard let context = container?.mainContext else { return }
        do {
            if let deleted = SyncProtocol.deletions(in: info) {
                try SyncInbox.receive(deleted: deleted.ids, dates: deleted.dates, in: context)
                SetSession.shared.setsDeleted(deleted.ids)
            }
            if info[SyncProtocol.requestAllKey] as? Bool == true { sendAll() }
            if let data = info[SyncProtocol.setsKey] as? Data,
               let records = SyncProtocol.decode([SetRecord].self, from: data) {
                try SyncInbox.receive(sets: records, in: context)
                if let latest = SetSession.shared.lastSaved {
                    SetSession.shared.updateRecords(for: latest, context: context)
                }
            }
        } catch { SetSession.shared.syncIssue = "Sync incomplete. Tap Retry Sync." }
    }
}

extension WatchSync: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, didFinish transfer: WCSessionUserInfoTransfer, error: Error?) {
        guard error != nil else { return }
        nonisolated(unsafe) let info = transfer.userInfo
        Task { @MainActor in
            TransferQueue.failed(info)
            SetSession.shared.syncIssue = "Transfer interrupted. Tap Retry Sync."
        }
    }

    nonisolated func session(_ session: WCSession, didFinish transfer: WCSessionFileTransfer, error: Error?) {
        guard error != nil, let raw = transfer.file.metadata?[SyncProtocol.traceKey] as? String,
              let id = UUID(uuidString: raw) else { return }
        Task { @MainActor in
            guard TraceStore.load(id) != nil else { return }
            self.pendingTraces.insert(raw)
            SetSession.shared.syncIssue = "Trace transfer interrupted. Tap Retry Sync."
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated else { return }
        Task { @MainActor in self.activated() }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        Task { @MainActor in self.refreshLiveIfNeeded() }
    }

    nonisolated func sessionCompanionAppInstalledDidChange(_ session: WCSession) {
        Task { @MainActor in
            if TransferQueue.canTransfer { self.activated() }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        nonisolated(unsafe) let info = userInfo
        Task { @MainActor in self.apply(info) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        nonisolated(unsafe) let info = applicationContext
        Task { @MainActor in self.apply(info) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        nonisolated(unsafe) let info = message
        Task { @MainActor in self.apply(info) }
    }

    /// Commands requiring acknowledgement, including explicit requests for one trace.
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        nonisolated(unsafe) let info = message
        nonisolated(unsafe) let reply = replyHandler
        Task { @MainActor in
            if let raw = info[SyncProtocol.keepTraceKey] as? String {
                let session = SetSession.shared
                guard let id = UUID(uuidString: raw), !TraceDeletion.contains(id),
                      !TombstoneStore.current.contains(id) else { reply([:]); return }
                if TraceStore.load(id) != nil {
                    self.sendTrace(id)
                } else {
                    guard session.phase == .idle, let set = session.lastSaved, set.uuid == id,
                          (try? session.keepTrace(for: set)) != nil else { reply([:]); return }
                }
                reply([SyncProtocol.keepTraceKey: raw])
                return
            }
            self.apply(info)
            reply([:])
        }
    }
}
