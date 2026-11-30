import Foundation

/// "At this rate" projection of a lift's estimated 1RM, 4 and 12 weeks out.
///
/// Lifters gain fastest early and slower later, so the trend is fitted against log(weeks + 1)
/// rather than a straight line, with a Theil–Sen fit (median of pairwise slopes) so one bad day
/// can't swing it. The projected gain is capped at a plausible weekly rate, nothing is projected
/// past 12 weeks, and a flat or falling trend is reported as such instead of projected.
public enum PRProjection {
    public struct Point: Sendable, Equatable {
        public var date: Date
        /// That session's best estimated 1RM, lb.
        public var value: Double
        public init(date: Date, value: Double) {
            self.date = date
            self.value = value
        }
    }

    public struct Target: Sendable, Equatable {
        public var weeksAhead: Int
        public var date: Date
        public var value: Double
        public var low: Double
        public var high: Double
        /// The fitted trend was faster than the cap allows and was held back.
        public var isCapped: Bool
    }

    public enum Result: Sendable, Equatable {
        /// Needs ≥ `minSessions` sessions spread over ≥ `minDays` days, the latest recent.
        case notEnoughData(sessions: Int, days: Int)
        /// Trend is flat or falling: no projection. `change` is the fitted lb change over the
        /// span of the data.
        case flat(current: Double, change: Double, sessions: Int)
        case rising(current: Double, targets: [Target], sessions: Int)
    }

    public static let minSessions = 6
    public static let minDays = 28
    /// Projections stop at this many weeks ahead.
    public static let horizons = [4, 12]
    /// The latest session must be at most this many days old.
    public static let maxStaleDays = 28
    /// Largest projected gain per week, as a fraction of the current estimate.
    public static let maxWeeklyGain = 0.01

    private static let day = 86_400.0

    public static func project(_ input: [Point], now: Date = .now) -> Result {
        let points = input.filter { $0.value.isFinite && $0.value > 0 && $0.date <= now }.sorted { $0.date < $1.date }
        guard let first = points.first, let last = points.last else { return .notEnoughData(sessions: 0, days: 0) }
        let spanDays = Int((last.date.timeIntervalSince(first.date) / day).rounded(.down))
        guard points.count >= minSessions, spanDays >= minDays,
              now.timeIntervalSince(last.date) <= Double(maxStaleDays) * day
        else { return .notEnoughData(sessions: points.count, days: spanDays) }

        func x(_ d: Date) -> Double { log(max(0, d.timeIntervalSince(first.date)) / (7 * day) + 1) }
        let xs = points.map { x($0.date) }, ys = points.map(\.value)
        guard let (slope, intercept) = theilSen(xs, ys) else { return .notEnoughData(sessions: points.count, days: spanDays) }
        func fit(_ d: Date) -> Double { intercept + slope * x(d) }

        let current = fit(now)
        let residuals = zip(xs, ys).map { $1 - (intercept + slope * $0) }
        let spread = max(1.4826 * median(residuals.map(abs)), 0.015 * current)
        let twelve = fit(now.addingTimeInterval(12 * 7 * day)) - current
        guard slope > 0, twelve >= 0.005 * current else {
            return .flat(current: current, change: fit(last.date) - fit(first.date), sessions: points.count)
        }

        let spanWeeks = max(Double(spanDays) / 7, 1)
        let targets = horizons.map { weeks -> Target in
            let date = now.addingTimeInterval(Double(weeks) * 7 * day)
            let fitted = fit(date) - current
            let cap = current * maxWeeklyGain * Double(weeks)
            let gain = min(fitted, cap)
            let value = current + gain
            // Wider the further out, relative to how much history there is.
            let half = (spread + 0.25 * gain) * (1 + Double(weeks) / spanWeeks).squareRoot()
            return Target(weeksAhead: weeks, date: date, value: value,
                          low: max(current - spread, value - half), high: value + half, isCapped: fitted > cap)
        }
        return .rising(current: current, targets: targets, sessions: points.count)
    }

    /// Median of pairwise slopes; intercept = median of y − slope·x. nil if every x is equal.
    static func theilSen(_ xs: [Double], _ ys: [Double]) -> (slope: Double, intercept: Double)? {
        var slopes: [Double] = []
        for i in xs.indices {
            for j in xs.indices where j > i && abs(xs[j] - xs[i]) > 1e-9 {
                slopes.append((ys[j] - ys[i]) / (xs[j] - xs[i]))
            }
        }
        guard !slopes.isEmpty else { return nil }
        let slope = median(slopes)
        let intercept = median(zip(xs, ys).map { $1 - slope * $0 })
        return (slope, intercept)
    }

    static func median(_ v: [Double]) -> Double {
        guard !v.isEmpty else { return 0 }
        let s = v.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}

extension StrengthEstimator {
    /// One point per training day: the best estimate from that day's sets (blended with the
    /// profile of the two weeks before it). Days with only light sets are skipped. Input for
    /// `PRProjection`.
    public func dailyEstimates(_ sets: [SetRecord], calendar: Calendar = .current) -> [PRProjection.Point] {
        let mine = sets.filter { $0.exercise == exercise }
        let days = Set(mine.map { calendar.startOfDay(for: $0.date) }).sorted()
        return days.compactMap { start in
            guard let end = calendar.date(byAdding: .day, value: 1, to: start)?.addingTimeInterval(-1),
                  let e = estimate(history: mine, asOf: end, since: start), !e.isLowerBound else { return nil }
            return PRProjection.Point(date: start, value: e.value)
        }
    }
}
