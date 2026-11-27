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
    private let initialSyncKey = "sync.initialHistorySent.v1"

    func activate(container: ModelContainer) {
        self.container = container
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(_ sets: [BenchSet]) {
        guard !sets.isEmpty, let data = SyncProtocol.encode(sets.map(\.record)) else { return }
        transfer([SyncProtocol.setsKey: data])
    }

    func sendDeletion(_ ids: [UUID]) {
        guard !ids.isEmpty, let data = SyncProtocol.encode(ids) else { return }
        transfer([SyncProtocol.deletedKey: data])
    }

    /// Live mirror for the phone. Messages only arrive while the phone app is in the
    /// foreground, which is exactly when the live card is visible.
    func sendLive(_ state: LiveSetState) {
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated, s.isReachable,
              let data = SyncProtocol.encode(state) else { return }
        s.sendMessage([SyncProtocol.liveKey: data], replyHandler: nil, errorHandler: nil)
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

    func sendAll() {
        guard let context = container?.mainContext,
              let all = try? context.fetch(FetchDescriptor<BenchSet>()) else { return }
        send(all)
    }

    private func transfer(_ info: [String: Any]) {
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated else { return }
        s.transferUserInfo(info)
    }

    fileprivate func activated() {
        if !UserDefaults.standard.bool(forKey: initialSyncKey) {
            sendAll()
            UserDefaults.standard.set(true, forKey: initialSyncKey)
        }
        apply(WCSession.default.receivedApplicationContext)
    }

    fileprivate func apply(_ info: [String: Any]) {
        if let t = info[SyncProtocol.thresholdKey] as? Double {
            UserDefaults.standard.set(min(40, max(10, t)), forKey: SettingsKeys.threshold)
        }
        // Only honour the phone's weight for a fresh start request; the application
        // context is redelivered on every launch.
        if let w = info[SyncProtocol.startWeightKey] as? Double, w > 0,
           let at = info[SyncProtocol.startRequestedAtKey] as? Date, Date.now.timeIntervalSince(at) < 120 {
            let exercise = Exercise(stored: info[SyncProtocol.startExerciseKey] as? String)
            UserDefaults.standard.set(exercise.rawValue, forKey: SettingsKeys.exercise)
            UserDefaults.standard.set(w, forKey: SettingsKeys.weight(for: exercise))
        }
        if let raw = info[SyncProtocol.commandKey] as? String, let command = SyncProtocol.Command(rawValue: raw) {
            switch command {
            case .endSet:
                if let context = container?.mainContext { SetSession.shared.endSet(context: context) }
            case .ping:
                SetSession.shared.publishLive()
            }
        }
        if info[SyncProtocol.requestAllKey] as? Bool == true {
            sendAll()
        }
        if let data = info[SyncProtocol.deletedKey] as? Data,
           let ids = SyncProtocol.decode([UUID].self, from: data) {
            container?.mainContext.deleteSets(withIDs: ids)
        }
        if let data = info[SyncProtocol.setsKey] as? Data,
           let records = SyncProtocol.decode([SetRecord].self, from: data) {
            container?.mainContext.upsert(records)
        }
    }
}

extension WatchSync: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated else { return }
        Task { @MainActor in self.activated() }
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
}
