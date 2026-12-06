import Foundation
import SwiftData
import VBTCore

/// One saved set. Compiled into both the watch and the phone app.
/// (Named `BenchSet` because `Set` collides with Swift's `Set`.)
@Model
final class BenchSet {
    /// Stable identity shared by the watch and phone copies of this set.
    var uuid: UUID = UUID()
    var date: Date
    /// `Exercise.rawValue`; stored as a string so unknown lifts from newer builds survive.
    var exerciseRaw: String = Exercise.benchPress.rawValue
    var weightLb: Double
    /// Reps done without help (see `spottedReps`).
    var reps: Int
    /// Reps at the end of the set a spotter helped with. Their velocities stay at the end of
    /// the rep arrays; they're left out of `reps`, PRs and 1RM estimates.
    var spottedReps: Int = 0
    /// Mean concentric velocity per rep, m/s, in rep order.
    var repMCVs: [Double]
    var repPeakVelocities: [Double]
    /// Eccentric start → lockout, seconds.
    var repDurations: [Double]
    var bestMCV: Double?
    /// Last rep vs. best rep, %.
    var velocityLossPercent: Double?
    /// Threshold in effect for this set, %.
    var thresholdPercent: Double?
    /// Logged by hand / imported (no velocity data).
    var isManualEntry: Bool
    /// "Last rep was all I had": the set ended at true failure. Teaches the 1RM estimate your
    /// own near-failure speed. Added in v1.3; the default lets existing stores migrate.
    var lastRepWasMax: Bool = false
    /// When `lastRepWasMax` was last changed by hand; the newer edit wins when the watch's and
    /// phone's copies are merged (see `LastRepWasMaxSync`). Added in v1.3.1; nil = never edited.
    var lastRepWasMaxEditedAt: Date? = nil
    /// When the spotted-rep count was last changed by hand; the newer edit wins when copies
    /// are merged (see `EditSync`). Added in v1.3; nil = never edited.
    var spottedEditedAt: Date? = nil
    /// When the lift was last changed by hand (a curl marked one-arm, say); the newer edit wins
    /// when copies are merged (see `EditSync`). Added in v1.6; nil = never edited.
    var exerciseEditedAt: Date? = nil

    init(uuid: UUID = UUID(), date: Date, weightLb: Double, reps: Int, repMCVs: [Double] = [],
         repPeakVelocities: [Double] = [], repDurations: [Double] = [], bestMCV: Double? = nil,
         velocityLossPercent: Double? = nil, thresholdPercent: Double? = nil, isManualEntry: Bool = false,
         spottedReps: Int = 0, exercise: Exercise = .benchPress, lastRepWasMax: Bool = false) {
        self.uuid = uuid
        self.lastRepWasMax = lastRepWasMax
        self.exerciseRaw = exercise.rawValue
        self.spottedReps = spottedReps
        self.date = date
        self.weightLb = weightLb
        self.reps = reps
        self.repMCVs = repMCVs
        self.repPeakVelocities = repPeakVelocities
        self.repDurations = repDurations
        self.bestMCV = bestMCV
        self.velocityLossPercent = velocityLossPercent
        self.thresholdPercent = thresholdPercent
        self.isManualEntry = isManualEntry
    }

    convenience init(record r: SetRecord) {
        self.init(uuid: r.id, date: r.date, weightLb: r.weightLb, reps: r.reps, repMCVs: r.repMCVs,
                  repPeakVelocities: r.repPeakVelocities, repDurations: r.repDurations, bestMCV: r.bestMCV,
                  velocityLossPercent: r.velocityLossPercent, thresholdPercent: r.thresholdPercent,
                  isManualEntry: r.isManualEntry, spottedReps: r.spottedReps, exercise: r.exercise,
                  lastRepWasMax: r.lastRepWasMax)
        lastRepWasMaxEditedAt = r.lastRepWasMaxEditedAt
        spottedEditedAt = r.spottedEditedAt
        exerciseEditedAt = r.exerciseEditedAt
    }

    func update(from r: SetRecord) {
        date = r.date; weightLb = r.weightLb
        repMCVs = r.repMCVs; repPeakVelocities = r.repPeakVelocities; repDurations = r.repDurations
        thresholdPercent = r.thresholdPercent; isManualEntry = r.isManualEntry
        // Marking reps spotted changes these four together. A resent copy that hasn't seen a
        // spotted edit made here must not undo it.
        if EditSync.incomingWins(localEditedAt: spottedEditedAt, incomingEditedAt: r.spottedEditedAt) {
            reps = r.reps; spottedReps = r.spottedReps
            bestMCV = r.bestMCV; velocityLossPercent = r.velocityLossPercent
            spottedEditedAt = r.spottedEditedAt
        }
        // A resent copy that hasn't seen a lift change made here must not undo it.
        if EditSync.incomingWins(localEditedAt: exerciseEditedAt, incomingEditedAt: r.exerciseEditedAt) {
            exerciseRaw = r.exercise.rawValue
            exerciseEditedAt = r.exerciseEditedAt
        }
        // Not a plain overwrite: a resent copy (or one from an older build) must not undo an
        // edit made here that it hasn't seen yet.
        let merged = LastRepWasMaxSync.merge(local: lastRepWasMax, localEditedAt: lastRepWasMaxEditedAt,
                                             incoming: r.lastRepWasMaxIfKnown,
                                             incomingEditedAt: r.lastRepWasMaxEditedAt)
        if merged.value != lastRepWasMax { lastRepWasMax = merged.value }
        if merged.editedAt != lastRepWasMaxEditedAt { lastRepWasMaxEditedAt = merged.editedAt }
    }

    /// The user changed the lift on this device (e.g. marked a curl as one-arm).
    func setExercise(_ e: Exercise, at date: Date = .now) {
        exerciseRaw = e.rawValue
        exerciseEditedAt = date
    }

    /// The user changed "last rep was all I had" on this device.
    func setLastRepWasMax(_ on: Bool, at date: Date = .now) {
        lastRepWasMax = on
        lastRepWasMaxEditedAt = date
    }

    var record: SetRecord {
        SetRecord(id: uuid, date: date, weightLb: weightLb, reps: reps, repMCVs: repMCVs,
                  repPeakVelocities: repPeakVelocities, repDurations: repDurations, bestMCV: bestMCV,
                  velocityLossPercent: velocityLossPercent, thresholdPercent: thresholdPercent,
                  isManualEntry: isManualEntry, spottedReps: spottedReps, exercise: exercise,
                  lastRepWasMax: lastRepWasMax, lastRepWasMaxEditedAt: lastRepWasMaxEditedAt,
                  spottedEditedAt: spottedEditedAt, exerciseEditedAt: exerciseEditedAt)
    }

    var exercise: Exercise { Exercise(stored: exerciseRaw) }

    var firstRepMCV: Double? { record.firstRepMCV }

    var isTestedMax: Bool { isManualEntry && reps == 1 && spottedReps == 0 && lastRepWasMax }
    var totalReps: Int { reps + spottedReps }
    /// MCVs of the clean reps only.
    var cleanMCVs: [Double] { Array(repMCVs.prefix(reps)) }

    /// Marks the last `count` reps as spotted (0 clears) and recomputes best/velocity loss.
    /// The user marked (or cleared) spotted reps on this device.
    func setSpotted(_ count: Int, at date: Date = .now) {
        var r = record.markingSpotted(count)
        r.spottedEditedAt = date
        update(from: r)
    }

    /// "225 × 5" or "225 × 5 +1" when reps were spotted.
    var loadLabel: String {
        "\(Int(weightLb)) × \(reps)" + (spottedReps > 0 ? " +\(spottedReps)" : "")
    }
}

extension ModelContext {
    /// Insert or update sets by `uuid`, skipping any deleted on this device (a late or
    /// resent copy must not bring a deleted set back). Returns how many were applied.
    @MainActor
    @discardableResult
    func upsert(_ incoming: [SetRecord]) -> Int {
        let records = TombstoneStore.current.filter(incoming)
        guard !records.isEmpty else { return 0 }
        let existing = (try? fetch(FetchDescriptor<BenchSet>())) ?? []
        var byID = Dictionary(existing.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })
        for r in records {
            if let s = byID[r.id] {
                s.update(from: r)
            } else {
                let s = BenchSet(record: r)
                insert(s)
                byID[r.id] = s
            }
        }
        try? save()
        return records.count
    }

    /// Deletes sets by `uuid` and remembers them as deleted (see `upsert`). `dates` are when
    /// the other device deleted them (same order), if it said; a deletion already remembered
    /// keeps its first date so it can still age out.
    @MainActor
    func deleteSets(withIDs ids: [UUID], deletedAt dates: [Date]? = nil) {
        guard !ids.isEmpty else { return }
        TombstoneStore.record(ids, dates: dates)
        let wanted = Set(ids)
        for s in (try? fetch(FetchDescriptor<BenchSet>())) ?? [] where wanted.contains(s.uuid) {
            delete(s)
        }
        try? save()
    }
}

enum SettingsKeys {
    /// Bench keeps the original key so existing settings carry over.
    static let weight = "setup.weightLb"
    static let exercise = "setup.exercise"
    static func weight(for e: Exercise) -> String { e == .benchPress ? weight : "\(weight).\(e.rawValue)" }
    static let threshold = "setup.velocityLossThreshold"
    /// When the threshold was last changed by hand on either device (newest wins).
    static let thresholdUpdatedAt = "setup.velocityLossThreshold.updatedAt"
    /// The threshold value last sent or received, to avoid echoing a received value back.
    static let thresholdSynced = "setup.velocityLossThreshold.synced"
    static let debugDump = "debug.dumpEnabled"
}
