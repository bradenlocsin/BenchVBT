import Foundation

extension SyncProtocol {
    /// Bound the size of full resends now that each record contains per-rep timing.
    public static func batches(_ records: [SetRecord], limit: Int = 48_000) -> [[SetRecord]] {
        var batches: [[SetRecord]] = []
        var pending: [SetRecord] = []
        var bytes = 2
        for record in records {
            let size = (encode(record)?.count ?? 0) + 1
            if !pending.isEmpty && bytes + size > limit {
                batches.append(pending)
                bytes = 2
                pending.removeAll(keepingCapacity: true)
            }
            pending.append(record)
            bytes += size
        }
        if !pending.isEmpty { batches.append(pending) }
        return batches
    }
}
