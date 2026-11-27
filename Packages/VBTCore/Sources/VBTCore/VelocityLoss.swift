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
    /// True when this rep crossed the velocity-loss threshold → "rack it" haptic.
    public var rackIt: Bool
    /// True only for the first rep that crossed the threshold this set.
    public var firstRackIt: Bool
}

/// Running per-set velocity tracking.
public struct SetVelocityTracker: Sendable {
    public var thresholdPercent: Double
    public private(set) var mcvs: [Double] = []
    public private(set) var hasCrossedThreshold = false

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
        let rack = drop >= thresholdPercent
        let first = rack && !hasCrossedThreshold
        if rack { hasCrossedThreshold = true }
        return RepFeedback(repCount: mcvs.count, mcv: mcv, bestMCV: best,
                           dropPercent: drop, rackIt: rack, firstRackIt: first)
    }
}
