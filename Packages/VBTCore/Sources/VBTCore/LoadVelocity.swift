import Foundation

public enum OneRepMax {
    /// Epley: w × (1 + reps/30); a single is its own 1RM.
    public static func epley(weightLb: Double, reps: Int) -> Double {
        guard reps > 0 else { return 0 }
        guard reps > 1 else { return weightLb }
        return weightLb * (1 + Double(reps) / 30)
    }

    /// Typical bench-press minimum velocity threshold (velocity of a true 1RM), m/s.
    public static let benchMVT = 0.17
}

public struct LoadVelocityPoint: Sendable, Hashable {
    public var weightLb: Double
    public var mcv: Double
    public init(weightLb: Double, mcv: Double) {
        self.weightLb = weightLb
        self.mcv = mcv
    }
}

/// Linear load–velocity profile: v = intercept + slope × load.
/// Velocity falls as load rises, so a usable profile has slope < 0.
public struct LoadVelocityProfile: Sendable, Equatable {
    public let slope: Double
    public let intercept: Double
    /// Coefficient of determination of the fit, 0…1.
    public let r2: Double
    public let pointCount: Int
    public let weightRange: ClosedRange<Double>

    /// Least-squares fit. Needs ≥ 3 points over ≥ 2 distinct loads and a negative slope.
    public static func fit(_ points: [LoadVelocityPoint]) -> LoadVelocityProfile? {
        guard points.count >= 3 else { return nil }
        let n = Double(points.count)
        let mx = points.map(\.weightLb).reduce(0, +) / n
        let my = points.map(\.mcv).reduce(0, +) / n
        var sxx = 0.0, sxy = 0.0, syy = 0.0
        for p in points {
            let dx = p.weightLb - mx, dy = p.mcv - my
            sxx += dx * dx; sxy += dx * dy; syy += dy * dy
        }
        guard sxx > 1e-9 else { return nil } // all one load
        let slope = sxy / sxx
        guard slope < 0 else { return nil }
        let intercept = my - slope * mx
        let r2 = syy > 1e-12 ? (sxy * sxy) / (sxx * syy) : 1
        let ws = points.map(\.weightLb)
        return LoadVelocityProfile(slope: slope, intercept: intercept, r2: r2,
                                   pointCount: points.count, weightRange: ws.min()!...ws.max()!)
    }

    public func velocity(atLoad weightLb: Double) -> Double { intercept + slope * weightLb }

    public func load(atVelocity v: Double) -> Double { (v - intercept) / slope }

    /// Load at which velocity reaches the minimum velocity threshold.
    public func estimatedOneRepMax(mvt: Double = OneRepMax.benchMVT) -> Double {
        load(atVelocity: mvt)
    }

    /// Build from sets: each set contributes its best (fastest) rep's MCV at its load.
    public static func fit(sets: [SetRecord]) -> LoadVelocityProfile? {
        fit(sets.filter { $0.reps > 0 }.compactMap { s in s.bestMCV.map { LoadVelocityPoint(weightLb: s.weightLb, mcv: $0) } })
    }
}
