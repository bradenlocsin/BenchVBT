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
    /// When the watch produced this snapshot.
    public var sentAt: Date

    public init(phase: Phase, weightLb: Double, repCount: Int = 0, lastMCV: Double? = nil,
                bestMCV: Double? = nil, dropPercent: Double? = nil, thresholdPercent: Double = 20,
                rackIt: Bool = false, repMCVs: [Double] = [], startedAt: Date? = nil, sentAt: Date = .now,
                exercise: Exercise? = nil, workoutEndedAt: Date? = nil) {
        self.workoutEndedAt = workoutEndedAt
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
    }

    public var isActive: Bool { phase != .idle }
}
