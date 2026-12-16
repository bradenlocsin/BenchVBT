import Foundation
import SwiftData
import VBTCore
import WatchConnectivity

/// Queue only IDs when disconnected. Fetch the latest revision after activation so an
/// offline correction or deletion supersedes the earlier snapshot.
@MainActor
enum TransferQueue {
    /// Background transfers do not require live reachability. They do require
    /// an installed counterpart and an activated session on this device.
    static var canTransfer: Bool {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return false }
        #if os(watchOS)
        return WCSession.default.isCompanionAppInstalled
        #else
        return WCSession.default.isPaired && WCSession.default.isWatchAppInstalled
        #endif
    }

    static func send(_ sets: [BenchSet], history: Bool = false) {
        guard !sets.isEmpty else { return }
        guard canTransfer else {
            PendingEditStore.add(sets.map(\.uuid))
            return
        }
        let failed = enqueue(sets.map(\.record), history: history)
        PendingEditStore.add(Array(failed))
    }

    private static func enqueue(_ records: [SetRecord], history: Bool) -> Set<UUID> {
        var failed: Set<UUID> = []
        for batch in SyncProtocol.batches(records) {
            guard let data = SyncProtocol.encode(batch) else {
                failed.formUnion(batch.map(\.id))
                continue
            }
            WCSession.default.transferUserInfo([SyncProtocol.setsKey: data, SyncProtocol.historyResendKey: history])
        }
        return failed
    }

    static func flush(_ context: ModelContext?) {
        guard let context, canTransfer else { return }
        let ids = PendingEditStore.ids
        guard !ids.isEmpty,
              let records = try? pendingRecords(ids, in: context, excluding: TombstoneStore.current) else { return }
        // Only drop IDs after handing their latest version to WatchConnectivity.
        // A crash half way through can resend a UUID, which the receiver deduplicates.
        let failed = enqueue(records, history: false)
        PendingEditStore.remove(ids.subtracting(failed))
    }

    static func pendingRecords(_ ids: Set<UUID>, in context: ModelContext, excluding deleted: Tombstones) throws -> [SetRecord] {
        try context.fetch(FetchDescriptor<BenchSet>()).compactMap {
            ids.contains($0.uuid) && !deleted.contains($0.uuid) ? $0.record : nil
        }
    }

    static func failed(_ info: [String: Any]) {
        if let id = info[SyncProtocol.deleteTraceKey] as? String { TraceDeletion.queue(id) }
        if let data = info[SyncProtocol.setsKey] as? Data,
           let sets = SyncProtocol.decode([SetRecord].self, from: data) { PendingEditStore.add(sets.map(\.id)) }
        if let d = SyncProtocol.deletions(in: info) { TombstoneStore.record(d.ids, dates: d.dates, sent: false) }
    }
}

/// Keep incoming writes for retry if a temporary store error prevents an import.
@MainActor
enum SyncInbox {
    static let key = "sync.retryImport"
    struct Pending: Codable {
        var records: [SetRecord]
        var deleted: [UUID]
        var dates: [Date]?
    }
    static var pending: [Pending] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return SyncProtocol.decode([Pending].self, from: data) ?? []
    }
    static var needsRetry: Bool { UserDefaults.standard.data(forKey: key) != nil }

    @discardableResult
    static func receive(sets: [SetRecord] = [], deleted: [UUID] = [], dates: [Date]? = nil,
                        in context: ModelContext) throws -> [BenchSet] {
        do {
            try context.deleteSets(withIDs: deleted, deletedAt: dates)
            return try context.upsert(sets)
        } catch {
            // Remember remote deletions immediately even if local removal needs retry.
            TombstoneStore.record(deleted, dates: dates)
            let batch = Pending(records: sets, deleted: deleted, dates: dates)
            UserDefaults.standard.set(SyncProtocol.encode(pending + [batch]), forKey: key)
            throw error
        }
    }

    static func retry(in context: ModelContext) throws {
        var left = pending
        while let batch = left.first {
            try context.deleteSets(withIDs: batch.deleted, deletedAt: batch.dates)
            try context.upsert(batch.records)
            left.removeFirst()
            if left.isEmpty { UserDefaults.standard.removeObject(forKey: key) }
            else { UserDefaults.standard.set(SyncProtocol.encode(left), forKey: key) }
        }
    }
}

/// A delayed file must not undo a trace deletion. Forget IDs after the file's lifetime.
@MainActor
enum TraceDeletion {
    private static let key = "trace.deleted"
    private static let pending = "trace.deleteQueue"
    private static var deleted: [String: Double] {
        let all = UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:]
        return all.filter { Date.now.timeIntervalSince1970 - $0.value < 8 * 86_400 }
    }

    static func remember(_ id: UUID) {
        var ids = deleted
        ids[id.uuidString] = Date.now.timeIntervalSince1970
        UserDefaults.standard.set(ids, forKey: key)
    }

    static func contains(_ id: UUID) -> Bool { deleted[id.uuidString] != nil }

    static func queue(_ raw: String) {
        let ids = UserDefaults.standard.stringArray(forKey: pending) ?? []
        UserDefaults.standard.set(Array(Set(ids + [raw])), forKey: pending)
    }

    static func send(_ id: UUID) {
        queue(id.uuidString)
        flush()
    }

    static func flush() {
        guard TransferQueue.canTransfer else { return }
        for raw in UserDefaults.standard.stringArray(forKey: pending) ?? [] {
            WCSession.default.transferUserInfo([SyncProtocol.deleteTraceKey: raw])
        }
        UserDefaults.standard.removeObject(forKey: pending)
    }
}
