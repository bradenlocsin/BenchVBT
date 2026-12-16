import Foundation

// Pure decisions behind watch ↔ phone sync. The apps own the WatchConnectivity and
// UserDefaults plumbing; what to keep, apply or ignore is decided here so it can be tested.

// MARK: - Deleted sets

/// IDs of sets deleted on this device, so a late copy of a set (a queued transfer, or a
/// full-history resend that raced the deletion) can't bring it back.
public struct Tombstones: Codable, Sendable, Equatable {
    /// Deleted set id → when it was deleted.
    public private(set) var deletedAt: [UUID: Date]
    /// Deletions the other device hasn't been sent yet (the session wasn't active).
    public private(set) var unsent: Set<UUID>

    /// How long a deletion is remembered. Queued transfers arrive within days; this is generous.
    public static let maxAge: TimeInterval = 180 * 24 * 3600
    /// Upper bound on remembered deletions (a few hundred KB at most), newest kept.
    public static let maxCount = 5000

    public init(deletedAt: [UUID: Date] = [:], unsent: Set<UUID> = []) {
        self.deletedAt = deletedAt
        self.unsent = unsent
    }

    public var ids: Set<UUID> { Set(deletedAt.keys) }
    public var isEmpty: Bool { deletedAt.isEmpty }
    public func contains(_ id: UUID) -> Bool { deletedAt[id] != nil }

    /// Remember `ids` as deleted at `dates` (same order; the other device's original dates)
    /// or, without them, at `date`. An id already known keeps its earliest date: deletions
    /// echo back and forth on every full-history resend, and restamping them would keep them
    /// from ever aging out. `sent` is false when they couldn't be passed on yet.
    public mutating func record(_ ids: some Sequence<UUID>, dates: [Date]? = nil, at date: Date = .now,
                                sent: Bool = true) {
        let ids = Array(ids)
        let dates = dates?.count == ids.count ? dates : nil
        for (i, id) in ids.enumerated() {
            // A clock ahead of ours mustn't make a deletion outlive maxAge here.
            let when = min(dates?[i] ?? date, date)
            deletedAt[id] = min(deletedAt[id] ?? when, when)
            if !sent { unsent.insert(id) }
        }
    }

    /// When each of `ids` was deleted (`fallback` for any not remembered), to send along.
    public func dates(for ids: [UUID], fallback: Date = .now) -> [Date] {
        ids.map { deletedAt[$0] ?? fallback }
    }

    /// Hands back the deletions still to send and marks them sent.
    public mutating func takeUnsent() -> [UUID] {
        defer { unsent.removeAll() }
        return unsent.sorted { $0.uuidString < $1.uuidString }
    }

    /// Records not known to be deleted.
    public func filter(_ records: [SetRecord]) -> [SetRecord] {
        records.filter { !contains($0.id) }
    }

    /// Forget deletions older than `maxAge`, then keep only the newest `maxCount`.
    public mutating func prune(now: Date = .now, maxAge: TimeInterval = Tombstones.maxAge,
                               maxCount: Int = Tombstones.maxCount) {
        deletedAt = deletedAt.filter { now.timeIntervalSince($0.value) <= maxAge }
        if deletedAt.count > maxCount {
            let keep = deletedAt.sorted { $0.value > $1.value }.prefix(maxCount)
            deletedAt = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
        unsent.formIntersection(deletedAt.keys)
    }
}

// MARK: - "Last rep was all I had"

/// "Last rep was all I had" is set on the phone, but the watch resends its copy of every set
/// on each full-history request, which can land before (or without) the phone's edit. So the
/// most recent edit wins, and a copy that doesn't know the value can't clear it.
/// Which copy of a hand-edited field to keep when the watch's and phone's copies meet.
public enum EditSync {
    /// - An incoming copy with no edit time only applies while ours has none either (an older
    ///   build or a never-edited copy must not undo an edit made here).
    /// - Otherwise the newer edit wins. On an exact tie the incoming copy wins: edit times
    ///   travel as whole seconds, so two quick edits in the same second arrive with the same
    ///   time and the later-arriving one is the later edit.
    public static func incomingWins(localEditedAt: Date?, incomingEditedAt: Date?) -> Bool {
        guard let incomingEditedAt else { return localEditedAt == nil }
        guard let localEditedAt else { return true }
        return incomingEditedAt >= localEditedAt
    }
}

public enum LastRepWasMaxSync {
    /// The value and edit time to keep after merging an incoming copy into a local one.
    /// - An incoming copy that doesn't say (`incoming == nil`, an older build) keeps ours.
    /// - An incoming copy with no edit time only applies while ours has none either.
    /// - Otherwise the newer edit wins (see `EditSync`).
    public static func merge(local: Bool, localEditedAt: Date?,
                             incoming: Bool?, incomingEditedAt: Date?) -> (value: Bool, editedAt: Date?) {
        guard let incoming else { return (local, localEditedAt) }
        return EditSync.incomingWins(localEditedAt: localEditedAt, incomingEditedAt: incomingEditedAt)
            ? (incoming, incomingEditedAt) : (local, localEditedAt)
    }
}

// MARK: - Velocity-loss threshold

/// The threshold can be changed on either device; the most recent change wins.
public enum ThresholdSync {
    public static let range: ClosedRange<Double> = 15...40
    public static let defaultPercent: Double = 20

    public static func clamp(_ percent: Double) -> Double { min(range.upperBound, max(range.lowerBound, percent)) }

    /// Whether a value from the other device should replace ours. A value without a time
    /// (older build, or never changed there) only applies while ours has no time either,
    /// which keeps the old phone-decides behaviour until someone changes it.
    public static func shouldApply(incomingAt: Date?, localAt: Date?) -> Bool {
        guard let incomingAt else { return localAt == nil }
        guard let localAt else { return true }
        return incomingAt > localAt
    }

    /// Whether a local value is a real change to send, rather than the echo of the value we
    /// just took from the other device (which would bounce it back with a new time).
    public static func shouldSend(_ percent: Double, lastSynced: Double?) -> Bool {
        guard let lastSynced else { return true }
        return abs(clamp(percent) - clamp(lastSynced)) > 0.001
    }
}

// MARK: - Live mirror and start requests

public enum LiveStateFilter {
    /// A running set the watch hasn't updated for this long is treated as abandoned.
    public static let staleActiveAfter: TimeInterval = 120

    /// A watch can finalize its last rep while stopping the detector. Keep that
    /// count on the rest card whether the save or the idle message arrives first.
    public static func finished(_ active: LiveSetState, idle: LiveSetState? = nil,
                                saved: SetRecord? = nil) -> LiveSetState? {
        guard active.isActive else { return nil }
        var result = active
        if let saved {
            guard active.setID.map({ $0 == saved.id }) ??
                    (active.startedAt.map { abs($0.timeIntervalSince(saved.date)) < 1 } ?? false) else { return nil }
            result.setID = saved.id
            result.weightLb = saved.weightLb
            result.repCount = saved.reps
            result.repMCVs = saved.cleanMCVs
            result.lastMCV = saved.hasCompleteSpeeds ? saved.cleanMCVs.last : nil
            result.bestMCV = saved.bestMCV
            result.dropPercent = saved.velocityLossPercent
        } else if let idle {
            guard !idle.isActive, idle.saveIssue == nil else { return nil }
            if let id = active.setID {
                guard id == idle.setID else { return nil }
                result = idle
            }
        } else { return nil }
        result.phase = .idle
        result.startedAt = active.startedAt
        return result
    }

    /// Whether the phone should show `state`. The application context keeps the watch's last
    /// state, so ignore a running set it never closed (app killed mid-set) and anything older
    /// than what's already shown.
    public static func accept(_ state: LiveSetState, now: Date = .now, lastSentAt: Date) -> Bool {
        if state.isActive && now.timeIntervalSince(state.sentAt) > staleActiveAfter { return false }
        return (state.preciseSentAt.map(Date.init(timeIntervalSince1970:)) ?? state.sentAt) >= lastSentAt
    }
}

public enum StartRequest {
    /// A phone start request older than this is a leftover in the application context.
    public static let maxAge: TimeInterval = 120
    /// After launching from the phone, the watch waits for a request at least this recent.
    public static let launchWindow: TimeInterval = 30

    /// Whether the watch should act on a start request made at `requestedAt`.
    public static func shouldApply(requestedAt: Date, now: Date = .now, lastApplied: Date?) -> Bool {
        now.timeIntervalSince(requestedAt) < maxAge && requestedAt > (lastApplied ?? .distantPast)
    }

    /// Whether `requestedAt` belongs to the launch happening now.
    public static func isForThisLaunch(_ requestedAt: Date?, now: Date = .now) -> Bool {
        guard let requestedAt else { return false }
        return now.timeIntervalSince(requestedAt) < launchWindow
    }

    /// Whether the phone is still waiting on a start it asked for at `requestedAt`.
    public static func isPending(_ requestedAt: Date, now: Date = .now) -> Bool {
        now.timeIntervalSince(requestedAt) < maxAge
    }
}
