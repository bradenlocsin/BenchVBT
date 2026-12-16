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
    var ready: Bool { isPaired && isWatchAppInstalled }
    private(set) var syncIssue: String?
    private(set) var saveIssue: String?
    private(set) var traceIDs: [UUID] = []
    var celebration: RecordCelebration?
    private var celebrationTask: Task<Void, Never>?
    private var lastCelebrated: (id: UUID, records: [PersonalBest])?
    private(set) var isWatchAppInstalled = false
    private(set) var isReachable = false
    /// Last time any set arrived from the watch.
    private(set) var lastReceived: Date? = UserDefaults.standard.object(forKey: "sync.lastReceived") as? Date
    /// The set in progress on the watch (nil when idle or not heard from).
    private(set) var live: LiveSetState?
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var lastFinishedID: UUID?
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

    private func showLive(_ state: LiveSetState) {
        guard state.setID == nil || state.setID != lastFinishedID else { return }
        if let old = live, old.setID != state.setID { endFinished() }
        live = state
        updateLockScreen()
        expiry?.cancel()
        // A phone that stays in the foreground mustn't mirror a crashed watch forever.
        let remaining = LiveStateFilter.staleActiveAfter - Date.now.timeIntervalSince(state.sentAt)
        expiry = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(max(0, remaining - 10)))
                self?.pingWatch()
                try await Task.sleep(for: .seconds(min(10, max(0, remaining))))
            } catch { return }
            guard let self, !Task.isCancelled, self.live?.sentAt == state.sentAt else { return }
            self.clearStaleLive()
        }
    }

    private func clearStaleLive() {
        expiry?.cancel()
        live = nil
        endFinished()
        LockScreenActivity.shared.endNow()
        startError = "Live updates stopped. Check the set on your watch."
    }

    private func finishLive(_ snapshot: LiveSetState?) {
        expiry?.cancel()
        if let live { lastFinishedID = live.setID }
        live = nil
        updateLockScreen(previous: snapshot)
        endFinished()
    }

    /// A lock-screen button can launch the app in the background: give the session a moment to
    /// come up before sending to the watch.
    func waitUntilActivated() async {
        for _ in 0..<20 where WCSession.isSupported() && WCSession.default.activationState != .activated {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    func activate(container: ModelContainer) {
        guard !DemoData.isRequested else { return }
        traceIDs = TraceStore.prune()
        self.container = container
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Ask the watch to resend everything it has (idempotent: sets upsert by id). Carries
    /// every deletion remembered here, so the watch drops those before resending (and a
    /// deletion still queued behind this request can't be overtaken by the resend).
    func requestFullHistory() {
        guard !DemoData.isRequested else { return }
        let s = WCSession.default
        guard TransferQueue.canTransfer else { return }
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
        guard !DemoData.isRequested else { return }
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

    /// Opens Repvel on the watch and starts a set at `weightLb`.
    func startOnWatch(exercise: Exercise = .benchPress, weightLb: Double, thresholdPercent: Double) async {
        guard !DemoData.isRequested, !isStarting, live == nil else { return }
        refreshIfActive()
        guard ready else {
            startError = isPaired ? "Install Repvel on your Apple Watch to start." : "Pair an Apple Watch to start."
            return
        }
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
            pendingStart = nil
            isStarting = false
            startError = error.localizedDescription
            return
        }
        // The watch reports back via `live`; give up waiting after a while.
        startTimeout?.cancel()
        startTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard let self, !Task.isCancelled, self.isStarting else { return }
            self.pendingStart = nil
            self.isStarting = false
            self.startError = "The watch didn't respond. Open Repvel on the watch and try again."
        }
    }

    /// Ends the set on the watch (it saves and syncs as usual). Sent as an acknowledged
    /// message when the watch is reachable, otherwise queued; either way it names the set, so
    /// a late delivery can't end a different one.
    func endSetOnWatch(expectedID: UUID? = nil) {
        guard !DemoData.isRequested, !isEnding, let live, let start = live.startedAt,
              expectedID == nil || expectedID == live.setID else {
            if !isEnding { endError = "Check the current set on your watch." }
            return
        }
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated else {
            endError = "Can't reach the watch. End the set there."
            return
        }
        var message: [String: Any] = [SyncProtocol.commandKey: SyncProtocol.Command.endSet.rawValue]
        message[SyncProtocol.endSetStartedAtKey] = start
        if let id = live.setID { message[SyncProtocol.endSetIDKey] = id.uuidString }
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
        guard !DemoData.isRequested else { return }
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
        guard !DemoData.isRequested else { return }
        TransferQueue.send(sets)
    }

    func edited(_ set: BenchSet) {
        guard !DemoData.isRequested else { return }
        LockScreenActivity.shared.revise(set.record)
        if celebration?.record.id == set.uuid { celebration = nil }
        if Calendar.current.isDateInToday(set.date) { showRecords(for: set) }
    }

    func showRecords(for set: BenchSet) {
        guard let context = container?.mainContext, !DemoData.isRequested else { return }
        celebrationTask?.cancel()
        let record = set.record
        let mvt = UserDefaults.standard.object(forKey: PhoneSettingsKeys.mvt) as? Double
        let raw = set.exerciseRaw
        let query = FetchDescriptor<BenchSet>(predicate: #Predicate { $0.exerciseRaw == raw })
        guard let history = try? context.fetch(query).map(\.record) else { return }
        celebrationTask = Task { [weak self] in
            let wins = await Task.detached(priority: .userInitiated) {
                PersonalBest.earned(by: record, history: history, benchMVT: mvt)
            }.value
            guard let self, !Task.isCancelled, !set.isDeleted, set.modelContext != nil,
                  !wins.isEmpty, set.record == record,
                  self.lastCelebrated?.id != record.id || self.lastCelebrated?.records != wins else { return }
            self.lastCelebrated = (record.id, wins)
            self.celebration = RecordCelebration(record: record, records: wins)
        }
    }

    func refreshIfActive() {
        guard !DemoData.isRequested, WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        refreshState()
    }

    func retrySync() {
        guard let context = container?.mainContext, !DemoData.isRequested else { return }
        traceIDs = TraceStore.prune()
        do {
            try SyncInbox.retry(in: context)
            syncIssue = nil
        } catch { syncIssue = "Some watch changes could not be saved" }
        flushAfterActivation()
    }

    /// Request only the selected set after the user opts in. The actual trace comes
    /// through the existing file delegate and follows the normal retention rules.
    func requestTrace(_ id: UUID) async -> Bool {
        guard !DemoData.isRequested, WCSession.isSupported(), TransferQueue.canTransfer,
              WCSession.default.isReachable, !TraceDeletion.contains(id),
              !TombstoneStore.current.contains(id) else { return false }
        let key = SyncProtocol.keepTraceKey
        return await withCheckedContinuation { continuation in
            WCSession.default.sendMessage([key: id.uuidString], replyHandler: { response in
                continuation.resume(returning: response[key] as? String == id.uuidString)
            }, errorHandler: { _ in continuation.resume(returning: false) })
        }
    }

    func removeTrace(_ id: UUID, notify: Bool = true) {
        guard !DemoData.isRequested else { return }
        TraceStore.remove(id)
        traceIDs = TraceStore.prune()
        TraceDeletion.remember(id)
        if notify { TraceDeletion.send(id) }
    }

    /// Mirror a phone-side delete to the watch. Remembered here either way, so the watch's
    /// copy can't come back; held until the session is active if it isn't yet.
    func sendDeletion(_ ids: [UUID]) {
        guard !DemoData.isRequested, !ids.isEmpty else { return }
        if let current = celebration, ids.contains(current.record.id) { celebration = nil }
        let linked = Set(ids).intersection(TraceStore.prune())
        for id in linked { removeTrace(id, notify: false) }
        let s = WCSession.default
        let active = TransferQueue.canTransfer
        TombstoneStore.record(ids, sent: active)
        if active { s.transferUserInfo(TombstoneStore.info(for: ids)) }
    }

    /// Deletions and edits made before the session came up, and a threshold changed meanwhile.
    private func flushAfterActivation() {
        let s = WCSession.default
        guard TransferQueue.canTransfer else { return }
        let unsent = TombstoneStore.takeUnsent()
        if !unsent.isEmpty { s.transferUserInfo(TombstoneStore.info(for: unsent)) }
        if ready { TransferQueue.flush(container?.mainContext) }
        TraceDeletion.flush()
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
        if let l = live, Date.now.timeIntervalSince(l.sentAt) > LiveStateFilter.staleActiveAfter { clearStaleLive() }
        if !ready { requestedThisLaunch = false }
        if !requestedThisLaunch, TransferQueue.canTransfer {
            requestedThisLaunch = true
            requestFullHistory()
        }
    }

    fileprivate func apply(_ info: [String: Any]) {
        if let data = info[SyncProtocol.liveKey] as? Data,
           var state = SyncProtocol.decode(LiveSetState.self, from: data),
           LiveStateFilter.accept(state, lastSentAt: lastLiveSentAt) {
            if let precise = state.preciseSentAt { state.sentAt = Date(timeIntervalSince1970: precise) }
            lastLiveSentAt = state.sentAt
            saveIssue = state.saveIssue
            if state.isActive, let lift = state.exercise, pendingStart == nil {
                UserDefaults.standard.set(lift.rawValue, forKey: NextSetStore.exerciseKey)
                NextSetStore.setWeight(state.weightLb, for: lift)
            }
            if state.isActive {
                showLive(state)
            } else if let previous = live {
                finishLive(LiveStateFilter.finished(previous, idle: state))
                pendingStart = nil
            } else if !isStarting {
                LockScreenActivity.shared.reconcileIdle(state)
            }
            if state.saveIssue != nil { LockScreenActivity.shared.endNow() }
            // The workout ended on the watch: the session's over, so close the Lock Screen card.
            if !state.isActive, !isStarting, let ended = state.workoutEndedAt {
                LockScreenActivity.shared.workoutEnded(at: ended)
            }
            if state.isActive {
                isStarting = false
                startError = nil
                startTimeout?.cancel()
                resendStartIfWrong(state)
            } else {
                if state.saveIssue != nil { isStarting = false; pendingStart = nil }
                endFinished()
            }
        }
        // The watch's threshold, if changed there more recently than here.
        ThresholdSettings.applyRemote(info)
        guard let context = container?.mainContext else { return }
        if let raw = info[SyncProtocol.deleteTraceKey] as? String, let id = UUID(uuidString: raw) {
            removeTrace(id, notify: false)
        }
        do {
            if let deleted = SyncProtocol.deletions(in: info) {
                try SyncInbox.receive(deleted: deleted.ids, dates: deleted.dates, in: context)
                if let current = celebration, deleted.ids.contains(current.record.id) { celebration = nil }
                traceIDs = TraceStore.prune()
            }
            if let data = info[SyncProtocol.setsKey] as? Data,
               let records = SyncProtocol.decode([SetRecord].self, from: data), !records.isEmpty {
                let inserted = try SyncInbox.receive(sets: records, in: context)
                if let live, let snapshot = records.lazy.compactMap({ LiveStateFilter.finished(live, saved: $0) }).first {
                    finishLive(snapshot)
                    pendingStart = nil
                }
                if records.count == 1, let record = records.first, !TombstoneStore.current.contains(record.id) {
                    let id = record.id
                    let query = FetchDescriptor<BenchSet>(predicate: #Predicate { $0.uuid == id })
                    if let local = try context.fetch(query).first {
                        LockScreenActivity.shared.revise(local.record)
                        let isHistory = info[SyncProtocol.historyResendKey] as? Bool == true
                        if !isHistory && Calendar.current.isDateInToday(local.date) {
                            if !inserted.isEmpty { showRecords(for: local) }
                            else if celebration?.record.id == id, celebration?.record != local.record { edited(local) }
                        }
                    }
                }
                lastReceived = .now
                UserDefaults.standard.set(lastReceived, forKey: "sync.lastReceived")
            }
        } catch { syncIssue = "Some watch changes could not be saved" }
    }
}

extension PhoneSync: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, didFinish transfer: WCSessionUserInfoTransfer, error: Error?) {
        guard error != nil else { return }
        nonisolated(unsafe) let info = transfer.userInfo
        Task { @MainActor in
            TransferQueue.failed(info)
            self.syncIssue = "Watch transfer interrupted"
        }
    }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // WatchConnectivity deletes the temporary file as soon as this callback returns.
        guard let raw = file.metadata?[SyncProtocol.traceKey] as? String,
              let id = UUID(uuidString: raw), let data = try? Data(contentsOf: file.fileURL),
              let trace = SyncProtocol.decode(MotionTrace.self, from: data), trace.id == id else { return }
        Task { @MainActor in
            guard !TombstoneStore.current.contains(id), !TraceDeletion.contains(id), TraceStore.load(id) == nil else { return }
            do { try TraceStore.save(trace); self.traceIDs = TraceStore.prune() }
            catch { self.syncIssue = "Couldn’t keep the trace. Resend it from your watch." }
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated else { return }
        nonisolated(unsafe) let context = session.receivedApplicationContext
        Task { @MainActor in
            self.refreshState()
            self.apply(context)
            self.retrySync()
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // Switched to a different watch. Request its history on activation.
        Task { @MainActor in
            self.requestedThisLaunch = false
            WCSession.default.activate()
        }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.requestedThisLaunch = false
            self.refreshState()
            self.retrySync()
        }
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

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        nonisolated(unsafe) let info = message
        nonisolated(unsafe) let reply = replyHandler
        Task { @MainActor in
            self.apply(info)
            let count = await LockScreenActivity.shared.updatedRepCount(for: self.live?.setID)
            reply(count.map { ["activityReps": $0] } ?? [:])
        }
    }

    /// The watch's latest live state (fallback for dropped live messages).
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        nonisolated(unsafe) let info = applicationContext
        Task { @MainActor in self.apply(info) }
    }
}
