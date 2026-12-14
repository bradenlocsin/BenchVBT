import Foundation
import VBTCore

/// Write a single snapshot before the local commit. An empty detection needs
/// review, while an edited zero (e.g. a failed attempt) is ready to retry.
enum PendingSet: Equatable {
    case review(SetRecord)
    case retry(SetRecord)

    static func remember(_ snapshot: SetRecord, in defaults: UserDefaults = .standard) {
        guard let data = SyncProtocol.encode(snapshot) else { return }
        defaults.set(data, forKey: SettingsKeys.pendingSet)
    }

    static func restore(from defaults: UserDefaults = .standard) -> Self? {
        guard let data = defaults.data(forKey: SettingsKeys.pendingSet),
              let snapshot = SyncProtocol.decode(SetRecord.self, from: data) else { return nil }
        return snapshot.reps == 0 && snapshot.edits == nil ? .review(snapshot) : .retry(snapshot)
    }

    static func clear(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: SettingsKeys.pendingSet)
    }
}

/// This device's remembered set deletions (see `Tombstones`), kept in UserDefaults.
@MainActor
enum TombstoneStore {
    private static let key = "sync.tombstones.v1"

    static var current: Tombstones {
        guard let data = UserDefaults.standard.data(forKey: key),
              let t = try? JSONDecoder().decode(Tombstones.self, from: data) else { return Tombstones() }
        return t
    }

    static func update(_ change: (inout Tombstones) -> Void) {
        var t = current
        change(&t)
        t.prune()
        if let data = try? JSONEncoder().encode(t) { UserDefaults.standard.set(data, forKey: key) }
    }

    static func record(_ ids: [UUID], dates: [Date]? = nil, sent: Bool = true) {
        guard !ids.isEmpty else { return }
        update { $0.record(ids, dates: dates, sent: sent) }
    }

    /// Deletions that couldn't be sent while the session was inactive; marks them sent.
    static func takeUnsent() -> [UUID] {
        var out: [UUID] = []
        update { out = $0.takeUnsent() }
        return out
    }

    /// Message fields deleting `ids`, with the dates remembered for them.
    static func info(for ids: [UUID]) -> [String: Any] {
        SyncProtocol.deletionInfo(ids: ids, dates: current.dates(for: ids))
    }

    /// Message fields carrying every remembered deletion (empty if none).
    static var allInfo: [String: Any] {
        let t = current
        let ids = Array(t.ids)
        return SyncProtocol.deletionInfo(ids: ids, dates: t.dates(for: ids))
    }
}

/// Sets edited on this device whose edit couldn't be sent yet (the session wasn't active),
/// by `uuid`. Sent once it activates.
@MainActor
enum PendingEditStore {
    private static let key = "sync.unsentEdits.v1"

    static var ids: Set<UUID> {
        Set((UserDefaults.standard.stringArray(forKey: key) ?? []).compactMap(UUID.init(uuidString:)))
    }

    static func add(_ new: [UUID]) {
        guard !new.isEmpty else { return }
        UserDefaults.standard.set(ids.union(new).map(\.uuidString), forKey: key)
    }

    static func remove(_ handled: Set<UUID>) {
        let remaining = ids.subtracting(handled)
        if remaining.isEmpty { UserDefaults.standard.removeObject(forKey: key) }
        else { UserDefaults.standard.set(remaining.map(\.uuidString), forKey: key) }
    }
}

/// The velocity-loss threshold plus when it was last changed by hand, so the newer of the
/// watch's and the phone's values wins (see `ThresholdSync`).
@MainActor
enum ThresholdSettings {
    private static var defaults: UserDefaults { .standard }

    static var percent: Double {
        defaults.object(forKey: SettingsKeys.threshold) as? Double ?? ThresholdSync.defaultPercent
    }
    static var updatedAt: Date? { defaults.object(forKey: SettingsKeys.thresholdUpdatedAt) as? Date }

    /// Applies the other device's threshold from `info` if it's the newer change.
    static func applyRemote(_ info: [String: Any]) {
        guard let value = info[SyncProtocol.thresholdKey] as? Double else { return }
        let at = info[SyncProtocol.thresholdUpdatedAtKey] as? Date
        guard ThresholdSync.shouldApply(incomingAt: at, localAt: updatedAt) else { return }
        let clamped = ThresholdSync.clamp(value)
        // Remember it as synced first, so the settings view's change handler doesn't echo it back.
        defaults.set(clamped, forKey: SettingsKeys.thresholdSynced)
        if let at { defaults.set(at, forKey: SettingsKeys.thresholdUpdatedAt) }
        if clamped != percent { defaults.set(clamped, forKey: SettingsKeys.threshold) }
    }

    /// Call after the user changes the threshold here. Returns what to send to the other
    /// device, or nil when it's only the echo of a value we just received.
    static func localChange(_ value: Double) -> [String: Any]? {
        let synced = defaults.object(forKey: SettingsKeys.thresholdSynced) as? Double
        guard ThresholdSync.shouldSend(value, lastSynced: synced) else { return nil }
        let now = Date.now
        defaults.set(value, forKey: SettingsKeys.thresholdSynced)
        defaults.set(now, forKey: SettingsKeys.thresholdUpdatedAt)
        return payload(value, at: now)
    }

    /// The current value with its time, for the application context.
    static var currentPayload: [String: Any] { payload(percent, at: updatedAt) }

    private static func payload(_ value: Double, at: Date?) -> [String: Any] {
        var p: [String: Any] = [SyncProtocol.thresholdKey: ThresholdSync.clamp(value)]
        if let at { p[SyncProtocol.thresholdUpdatedAtKey] = at }
        return p
    }
}
