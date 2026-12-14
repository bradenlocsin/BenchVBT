import Foundation

/// One entry for each original detector sample, in its original order.
public enum RepOutcome: String, Codable, CaseIterable, Sendable {
    case completed, spotted, failed, extra

    public var label: String {
        switch self {
        case .completed: "Completed"
        case .spotted: "Spotted"
        case .failed: "Failed"
        case .extra: "Extra detection"
        }
    }
}

/// A correction never inserts, deletes, reorders, or synthesizes wrist measurements.
/// Undetected completions have unknown positions. A manually entered set has no detections.
public struct RepCorrection: Codable, Hashable, Sendable {
    public var outcomes: [RepOutcome]
    public var unmeasured: Int
    public var unmeasuredFailed: Int
    public var unmeasuredSpotted: Int
    /// The original manual counts make Reset reversible even after another edit or a sync.
    public var originalManualCount: Int?
    public var originalManualSpotted: Int?
    /// ISO-8601 in the original protocol is whole seconds. Keep precision for quick edits.
    public var editedAtSeconds: Double?

    public init(outcomes: [RepOutcome], unmeasured: Int = 0, unmeasuredFailed: Int = 0,
                unmeasuredSpotted: Int = 0) {
        self.outcomes = outcomes
        self.unmeasured = unmeasured
        self.unmeasuredFailed = unmeasuredFailed
        self.unmeasuredSpotted = unmeasuredSpotted
    }

    public var completed: Int { outcomes.count(where: { $0 == .completed }) + unmeasured }
    public var spotted: Int { outcomes.count(where: { $0 == .spotted }) + unmeasuredSpotted }
    public var failed: Int { outcomes.count(where: { $0 == .failed }) + unmeasuredFailed }
    public var extra: Int { outcomes.count(where: { $0 == .extra }) }

    /// The stepper is a shortcut. Decrement removes additions first, then marks the
    /// last completed detection extra. Increment reverses that before adding a miss.
    public mutating func changeCompleted(by delta: Int) {
        if delta > 0 {
            let afterLast = (outcomes.lastIndex(of: .completed) ?? -1) + 1
            if let i = outcomes[afterLast...].firstIndex(of: .extra) {
                outcomes[i] = .completed
            } else {
                unmeasured += 1
            }
        } else if delta < 0 {
            if unmeasured > 0 { unmeasured -= 1 }
            else if let i = outcomes.lastIndex(of: .completed) { outcomes[i] = .extra }
        }
    }
}

extension SetRecord {
    /// Legacy spotted sets always put the assisted reps at the end.
    public var correction: RepCorrection {
        if let edits, edits.outcomes.count == repMCVs.count { return edits }
        let n = min(repMCVs.count, max(0, reps))
        let assisted = min(repMCVs.count - n, max(0, spottedReps))
        return RepCorrection(outcomes: repMCVs.indices.map { i in
            i < n ? .completed : (i < n + assisted ? .spotted : .extra)
        }, unmeasured: max(0, reps - n), unmeasuredSpotted: max(0, spottedReps - assisted))
    }

    public var originalCorrection: RepCorrection {
        RepCorrection(outcomes: Array(repeating: .completed, count: repMCVs.count),
                      unmeasured: isManualEntry ? (edits?.originalManualCount ?? reps) : 0,
                      unmeasuredSpotted: isManualEntry ? (edits?.originalManualSpotted ?? spottedReps) : 0)
    }

    public var cleanIndices: [Int] {
        let tags = correction.outcomes
        return tags.indices.filter { tags[$0] == .completed }
    }
    public var cleanMCVs: [Double] { cleanIndices.map { repMCVs[$0] } }
    public var cleanPeaks: [Double] { cleanIndices.compactMap { repPeakVelocities.indices.contains($0) ? repPeakVelocities[$0] : nil } }
    public var cleanDurations: [Double] { cleanIndices.compactMap { repDurations.indices.contains($0) ? repDurations[$0] : nil } }
    public var spottedMCVs: [Double] {
        zip(repMCVs, correction.outcomes).compactMap { $1 == .spotted ? $0 : nil }
    }
    public var hasCompleteSpeeds: Bool { !isManualEntry && reps > 0 && cleanIndices.count == reps }
    public var firstRepMCV: Double? { hasCompleteSpeeds ? cleanMCVs.first : nil }
    public var failedAttempts: Int { correction.failed }
    public var missedReps: Int { isManualEntry ? 0 : correction.unmeasured }
    public var endedWithAssistance: Bool {
        let c = correction
        return c.unmeasuredSpotted > 0 || c.outcomes.last(where: { $0 != .extra }) == .spotted
    }

    public func correcting(_ input: RepCorrection, at date: Date = .now) -> Self {
        guard input.outcomes.count == repMCVs.count else { return self }
        var c = input
        c.unmeasured = max(0, c.unmeasured)
        c.unmeasuredFailed = max(0, c.unmeasuredFailed)
        c.unmeasuredSpotted = max(0, c.unmeasuredSpotted)
        if isManualEntry {
            c.originalManualCount = edits?.originalManualCount ?? reps
            c.originalManualSpotted = edits?.originalManualSpotted ?? spottedReps
        }
        c.editedAtSeconds = date.timeIntervalSince1970
        var r = self
        r.edits = c
        r.spottedEditedAt = date
        r.reps = c.completed
        r.spottedReps = c.spotted
        let speeds = r.cleanMCVs
        r.bestMCV = speeds.max()
        r.velocityLossPercent = nil
        if r.hasCompleteSpeeds, let best = r.bestMCV, let last = speeds.last {
            r.velocityLossPercent = VelocityLoss.percent(best: best, current: last)
        }
        if r.reps == 0 || (isManualEntry && r.reps != reps && lastRepWasMax) {
            r.lastRepWasMax = false
            r.lastRepWasMaxEditedAt = date
        }
        return r
    }

    /// Original tail-spotter shortcut, also available to clients on older builds.
    public func markingSpotted(_ count: Int) -> Self {
        var c = correction
        let eligible = c.outcomes.indices.filter { c.outcomes[$0] == .completed || c.outcomes[$0] == .spotted }
        let n = min(max(count, 0), totalReps)
        let unknown = c.unmeasured + c.unmeasuredSpotted
        c.unmeasuredSpotted = min(n, unknown)
        c.unmeasured = unknown - c.unmeasuredSpotted
        for (offset, i) in eligible.enumerated() {
            c.outcomes[i] = offset < eligible.count - (n - c.unmeasuredSpotted) ? .completed : .spotted
        }
        return correcting(c)
    }
}
