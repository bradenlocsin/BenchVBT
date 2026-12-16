import Foundation

/// Snapshot of the set in progress on the watch, mirrored live on the phone.
public struct LiveSetState: Codable, Sendable, Equatable {
    public enum Phase: String, Codable, Sendable { case idle, starting, running }

    public var phase: Phase
    public var weightLb: Double
    /// nil from older watch builds (bench).
    public var exercise: Exercise?
    public var repCount: Int
    public var lastMCV: Double?
    public var bestMCV: Double?
    public var dropPercent: Double?
    public var thresholdPercent: Double
    public var rackIt: Bool
    public var repMCVs: [Double]
    public var startedAt: Date?
    /// When the watch's workout last ended (End Workout, Control Center, or a failure); nil
    /// while one is running or a set has started since. The phone closes its Lock Screen card
    /// on it. nil from older watch builds.
    public var workoutEndedAt: Date?
    /// Save time on the watch, independent of retries and reachability pings.
    public var restStartedAt: Date?
    public static let restTimeout: TimeInterval = 10 * 60

    public func restExpired(at now: Date = .now) -> Bool {
        guard phase == .idle, let restStartedAt else { return false }
        return now.timeIntervalSince(restStartedAt) >= Self.restTimeout
    }
    /// When the watch produced this snapshot.
    public var sentAt: Date
    public var preciseSentAt: Double?
    public var firstTargetRep: Int?
    public var setID: UUID?
    public var saveIssue: String?

    public init(phase: Phase, weightLb: Double, repCount: Int = 0, lastMCV: Double? = nil,
                bestMCV: Double? = nil, dropPercent: Double? = nil, thresholdPercent: Double = 20,
                rackIt: Bool = false, repMCVs: [Double] = [], startedAt: Date? = nil, sentAt: Date = .now,
                exercise: Exercise? = nil, workoutEndedAt: Date? = nil, firstTargetRep: Int? = nil,
                setID: UUID? = nil, saveIssue: String? = nil, restStartedAt: Date? = nil) {
        self.firstTargetRep = firstTargetRep
        self.setID = setID
        self.saveIssue = saveIssue
        self.workoutEndedAt = workoutEndedAt
        self.restStartedAt = restStartedAt
        self.phase = phase
        self.exercise = exercise
        self.weightLb = weightLb
        self.repCount = repCount
        self.lastMCV = lastMCV
        self.bestMCV = bestMCV
        self.dropPercent = dropPercent
        self.thresholdPercent = thresholdPercent
        self.rackIt = rackIt
        self.repMCVs = repMCVs
        self.startedAt = startedAt
        self.sentAt = sentAt
        self.preciseSentAt = sentAt.timeIntervalSince1970
    }

    public var isActive: Bool { phase != .idle }

    /// Watch builds before 1.7 sent a latched flag and speeds, without a rep number.
    /// Only reconstruct a crossing the sender actually reported.
    public var targetRep: Int? {
        let lift = exercise ?? .benchPress
        guard lift.hasVelocityTargetBuzz else { return nil }
        if let firstTargetRep { return firstTargetRep }
        guard rackIt else { return nil }
        return TargetEvent.replay(repMCVs, threshold: thresholdPercent, exercise: lift).firstRep
    }
}
