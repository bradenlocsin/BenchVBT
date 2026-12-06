import Foundation
import SwiftData
import VBTCore

/// One-time fix for curl sets done one arm at a time before the arms switch existed
/// (v1.6). The user confirmed these three were one-arm; they move to One-Arm Curl so they
/// stop counting toward the two-arm curl 1RM. Runs once; a set changed by hand is left alone.
enum OneArmBackfill {
    private static let doneKey = "backfill.oneArmCurl.v1"

    /// Set start times (the set's `date`) from the debug recordings.
    static let oneArmSetStarts: [Date] = [
        "2026-11-30T22:35:43Z", // 55 lb × 8
        "2026-11-30T22:39:40Z", // 60 lb × 8
        "2026-12-05T00:27:10Z", // 55 lb × 8 (Dec 4, local time)
    ].compactMap { ISO8601DateFormatter().date(from: $0) }

    @MainActor
    static func runIfNeeded(in context: ModelContext, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: doneKey), !DemoData.isRequested else { return }
        let curl = Exercise.curl.rawValue
        let sets = (try? context.fetch(FetchDescriptor<BenchSet>(predicate: #Predicate { $0.exerciseRaw == curl }))) ?? []
        let matches = sets.filter { s in
            s.exerciseEditedAt == nil && oneArmSetStarts.contains { abs(s.date.timeIntervalSince($0)) < 2 }
        }
        // Not on this phone yet (history still syncing from the watch): try again next launch.
        guard matches.count == oneArmSetStarts.count || sets.contains(where: { $0.date > oneArmSetStarts.max()! }) else { return }
        for s in matches { s.setExercise(.curlOneArm) }
        if !matches.isEmpty {
            try? context.save()
            PhoneSync.shared.send(matches)
        }
        defaults.set(true, forKey: doneKey)
    }
}
