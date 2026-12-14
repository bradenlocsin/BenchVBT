import Foundation

public enum VelocityLoss {
    /// Percent drop of `current` below `best` (0 if faster or no best).
    public static func percent(best: Double, current: Double) -> Double {
        guard best > 0 else { return 0 }
        return max(0, (best - current) / best * 100)
    }
}

/// Feedback for one rep, as shown on the live screen.
public struct RepFeedback: Sendable, Equatable {
    public var repCount: Int
    public var mcv: Double
    public var bestMCV: Double
    /// % below the best rep of this set.
    public var dropPercent: Double
    /// True when the set has reached the velocity-loss target on this rep → "target hit" haptic.
    /// Needs this rep *and* the average of the last two to be past the threshold, so one badly
    /// measured rep can't trigger it (see `SetVelocityTracker.add`).
    public var rackIt: Bool
    /// True only for the first rep that crossed the threshold this set.
    public var firstRackIt: Bool
}

/// Running per-set velocity tracking.
public struct SetVelocityTracker: Sendable {
    public var thresholdPercent: Double
    public private(set) var mcvs: [Double] = []
    public private(set) var firstCrossing: Int?
    public var hasCrossedThreshold: Bool { firstCrossing != nil }

    public init(thresholdPercent: Double) {
        self.thresholdPercent = thresholdPercent
    }

    public var bestMCV: Double? { mcvs.max() }

    /// Set velocity loss: last rep vs. fastest rep.
    public var velocityLossPercent: Double? {
        guard let best = bestMCV, let last = mcvs.last else { return nil }
        return VelocityLoss.percent(best: best, current: last)
    }

    public mutating func add(mcv: Double) -> RepFeedback {
        mcvs.append(mcv)
        let best = mcvs.max() ?? mcv
        let drop = VelocityLoss.percent(best: best, current: mcv)
        // Why not just "this rep is past the threshold": a wrist sensor sometimes misreads one rep
        // (a 1.07 m/s rep among 1.5s on a light bench set buzzed at rep 3). Requiring the average
        // of the last two reps to be past it too ignores a single outlier, but a genuinely slow
        // rep after an already-slowing rep still buzzes right away. On 19 recorded sets this
        // removed every buzz on sets that stayed fast and buzzed at most one rep later on sets
        // that really slowed.
        var rack = false
        if mcvs.count >= 2 {
            let pair = (mcvs[mcvs.count - 1] + mcvs[mcvs.count - 2]) / 2
            // Treat exact boundaries as hits. Decimal inputs such as 0.50 → 0.40
            // can otherwise land a few floating-point steps below 20%.
            let minimum = thresholdPercent - 1e-10
            rack = drop >= minimum && VelocityLoss.percent(best: best, current: pair) >= minimum
        }
        let first = rack && !hasCrossedThreshold
        if first { firstCrossing = mcvs.count }
        return RepFeedback(repCount: mcvs.count, mcv: mcv, bestMCV: best,
                           dropPercent: drop, rackIt: rack, firstRackIt: first)
    }
}
