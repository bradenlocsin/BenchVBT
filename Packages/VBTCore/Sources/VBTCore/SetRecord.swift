import Foundation

/// Platform-neutral snapshot of one saved set. This is the wire format between the watch
/// and the phone (WatchConnectivity user-info transfers) and the input to analytics.
public struct SetRecord: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID
    public var date: Date
    public var exercise: Exercise
    public var weightLb: Double
    /// Reps completed without help. Spotted reps are counted separately in `spottedReps`.
    public var reps: Int
    /// Reps at the end of the set that a spotter helped with. They stay in the per-rep
    /// arrays (after the clean reps) but are left out of `reps`, best MCV, velocity loss,
    /// PRs and 1RM estimates.
    public var spottedReps: Int
    /// Mean concentric velocity per rep, m/s, in rep order.
    public var repMCVs: [Double]
    public var repPeakVelocities: [Double]
    /// Eccentric start → lockout, seconds.
    public var repDurations: [Double]
    public var bestMCV: Double?
    /// Last rep vs. best rep, %.
    public var velocityLossPercent: Double?
    /// Threshold in effect for the set, %.
    public var thresholdPercent: Double?
    /// Logged by hand (no velocity data).
    public var isManualEntry: Bool
    /// The lifter said the last clean rep was all they had (true failure / tested max). Teaches
    /// the 1RM estimator your own near-failure speed. nil when the sender didn't say (a record
    /// from an older build): the receiver keeps what it has. See `LastRepWasMaxSync`.
    public var lastRepWasMaxIfKnown: Bool?
    /// When "last rep was all I had" was last changed by hand (on the phone). nil if never, or
    /// from an older build. The newer edit wins when copies are merged.
    public var lastRepWasMaxEditedAt: Date?
    /// When the spotted-rep count was last changed by hand (on either device). It covers
    /// `reps`, `spottedReps`, `bestMCV` and `velocityLossPercent` together, since marking reps
    /// spotted recomputes all four. nil if never, or from an older build.
    public var spottedEditedAt: Date?
    /// When the lift was last changed by hand (e.g. a curl marked one-arm on the phone). nil if
    /// never, or from an older build. The newer edit wins when copies are merged.
    public var exerciseEditedAt: Date?

    /// "Last rep was all I had", false when unknown.
    public var lastRepWasMax: Bool {
        get { lastRepWasMaxIfKnown ?? false }
        set { lastRepWasMaxIfKnown = newValue }
    }

    public init(id: UUID = UUID(), date: Date, weightLb: Double, reps: Int,
                repMCVs: [Double] = [], repPeakVelocities: [Double] = [], repDurations: [Double] = [],
                bestMCV: Double? = nil, velocityLossPercent: Double? = nil,
                thresholdPercent: Double? = nil, isManualEntry: Bool = false, spottedReps: Int = 0,
                exercise: Exercise = .benchPress, lastRepWasMax: Bool? = false,
                lastRepWasMaxEditedAt: Date? = nil, spottedEditedAt: Date? = nil,
                exerciseEditedAt: Date? = nil) {
        self.id = id
        self.exerciseEditedAt = exerciseEditedAt
        self.spottedEditedAt = spottedEditedAt
        self.lastRepWasMaxIfKnown = lastRepWasMax
        self.lastRepWasMaxEditedAt = lastRepWasMaxEditedAt
        self.exercise = exercise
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

    private enum CodingKeys: String, CodingKey {
        case id, date, exercise, weightLb, reps, spottedReps, repMCVs, repPeakVelocities, repDurations
        case bestMCV, velocityLossPercent, thresholdPercent, isManualEntry
        case lastRepWasMaxIfKnown = "lastRepWasMax", lastRepWasMaxEditedAt, spottedEditedAt
        case exerciseEditedAt
    }

    /// Tolerates records from older builds (no `spottedReps`, `lastRepWasMax`).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        date = try c.decode(Date.self, forKey: .date)
        exercise = Exercise(stored: try c.decodeIfPresent(String.self, forKey: .exercise))
        weightLb = try c.decode(Double.self, forKey: .weightLb)
        reps = try c.decode(Int.self, forKey: .reps)
        spottedReps = try c.decodeIfPresent(Int.self, forKey: .spottedReps) ?? 0
        repMCVs = try c.decodeIfPresent([Double].self, forKey: .repMCVs) ?? []
        repPeakVelocities = try c.decodeIfPresent([Double].self, forKey: .repPeakVelocities) ?? []
        repDurations = try c.decodeIfPresent([Double].self, forKey: .repDurations) ?? []
        bestMCV = try c.decodeIfPresent(Double.self, forKey: .bestMCV)
        velocityLossPercent = try c.decodeIfPresent(Double.self, forKey: .velocityLossPercent)
        thresholdPercent = try c.decodeIfPresent(Double.self, forKey: .thresholdPercent)
        isManualEntry = try c.decodeIfPresent(Bool.self, forKey: .isManualEntry) ?? false
        // Missing means "not said", not false: it must not clear a value set on the phone.
        lastRepWasMaxIfKnown = try c.decodeIfPresent(Bool.self, forKey: .lastRepWasMaxIfKnown)
        lastRepWasMaxEditedAt = try c.decodeIfPresent(Date.self, forKey: .lastRepWasMaxEditedAt)
        spottedEditedAt = try c.decodeIfPresent(Date.self, forKey: .spottedEditedAt)
        exerciseEditedAt = try c.decodeIfPresent(Date.self, forKey: .exerciseEditedAt)
    }

    /// A tested one-rep max logged by hand: a single the lifter says was all they had. The
    /// estimator treats it as near ground truth (see `StrengthEstimator`).
    public var isTestedMax: Bool { isManualEntry && reps == 1 && spottedReps == 0 && lastRepWasMax }

    /// Clean + spotted reps — every rep the bar went up.
    public var totalReps: Int { reps + spottedReps }

    /// MCVs of the reps done without help.
    public var cleanMCVs: [Double] { Array(repMCVs.prefix(reps)) }
    /// MCVs of the spotted reps (the bar speed at failure, roughly).
    public var spottedMCVs: [Double] {
        repMCVs.count > reps ? Array(repMCVs.dropFirst(reps)) : []
    }

    /// The same set with the last `count` reps marked as spotted (0 clears it). Best MCV and
    /// velocity loss are recomputed from the clean reps only.
    public func markingSpotted(_ count: Int) -> SetRecord {
        var r = self
        let total = totalReps
        let n = min(max(count, 0), total)
        r.reps = total - n
        r.spottedReps = n
        if !repMCVs.isEmpty {
            let clean = r.cleanMCVs
            if let best = clean.max(), let last = clean.last {
                r.bestMCV = best
                r.velocityLossPercent = VelocityLoss.percent(best: best, current: last)
            } else {
                r.bestMCV = nil
                r.velocityLossPercent = nil
            }
        }
        return r
    }

    public var firstRepMCV: Double? { cleanMCVs.first }
    public var hasVelocity: Bool { !repMCVs.isEmpty }
    /// Tonnage, lb.
    public var volumeLb: Double { weightLb * Double(reps) }
    /// Epley estimate from weight × reps.
    public var estimatedOneRepMax: Double { OneRepMax.epley(weightLb: weightLb, reps: reps) }
}

/// Keys and coding for watch ↔ phone messages.
public enum SyncProtocol {
    /// [SetRecord] JSON — upsert by id.
    public static let setsKey = "sets"
    /// [UUID] JSON — delete by id (and never accept that id again). Also sent alongside a
    /// full-history request or resend, carrying every deletion the sender remembers.
    public static let deletedKey = "deletedIDs"
    /// [Date] JSON — when each of `deletedKey`'s sets was deleted, in the same order, so the
    /// receiver remembers the original date rather than restamping it. Missing from older builds.
    public static let deletedAtKey = "deletedAt"
    /// Bool — phone asks the watch to resend its full history.
    public static let requestAllKey = "requestAll"
    /// Double — velocity-loss threshold %, either direction (application context).
    public static let thresholdKey = "thresholdPercent"
    /// Date — when `thresholdKey` was last changed by hand; the newer change wins
    /// (see `ThresholdSync`). Missing from older builds.
    public static let thresholdUpdatedAtKey = "thresholdUpdatedAt"
    /// Double — weight for a set started from the phone (application context).
    public static let startWeightKey = "startWeightLb"
    /// String (`Exercise.rawValue`) — lift for a set started from the phone.
    public static let startExerciseKey = "startExercise"
    /// Date — when the phone asked the watch to start (application context).
    public static let startRequestedAtKey = "startRequestedAt"
    /// LiveSetState JSON — watch → phone while a set is running (messages, best effort).
    public static let liveKey = "live"
    /// String — phone → watch command, see `Command`.
    public static let commandKey = "command"
    /// Date — with `endSet`: the `startedAt` of the set to end. The watch ignores the command
    /// if a different set is running, so it is safe to queue.
    public static let endSetStartedAtKey = "endSetStartedAt"

    public enum Command: String, Sendable {
        case endSet
        /// Ask the watch to report its current live state.
        case ping
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    /// The message fields for deleting `ids`, deleted at `dates` (same order).
    public static func deletionInfo(ids: [UUID], dates: [Date]) -> [String: Any] {
        guard !ids.isEmpty, let idData = encode(ids) else { return [:] }
        var info: [String: Any] = [deletedKey: idData]
        if dates.count == ids.count, let dateData = encode(dates) { info[deletedAtKey] = dateData }
        return info
    }

    /// The deletions in a received message. `dates` is nil when the sender didn't include them
    /// (older build) or they don't line up with the ids.
    public static func deletions(in info: [String: Any]) -> (ids: [UUID], dates: [Date]?)? {
        guard let data = info[deletedKey] as? Data, let ids = decode([UUID].self, from: data) else { return nil }
        let dates = (info[deletedAtKey] as? Data).flatMap { decode([Date].self, from: $0) }
        return (ids, dates?.count == ids.count ? dates : nil)
    }

    public static func encode<T: Encodable>(_ value: T) -> Data? { try? encoder.encode(value) }
    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) -> T? { try? decoder.decode(type, from: data) }
}
