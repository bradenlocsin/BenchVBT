import Foundation

/// "At this rate" projection of a lift's estimated 1RM, 4 and 12 weeks out.
///
/// Lifters gain fastest early and slower later, so the trend is fitted against log(weeks + 1)
/// rather than a straight line, with a Theil–Sen fit (median of pairwise slopes) so one bad day
/// can't swing it. Sessions are reduced to one point per training week first, so a burst of
/// sessions in one week can't pose as a trend, and "now" is the trend at the latest session,
/// kept within the recent weeks' range. Old data gets no projection. The projected gain is capped at a plausible weekly rate, nothing is projected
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
        /// Needs ≥ `minSessions` sessions in ≥ `minWeeks` separate training weeks spanning
        /// ≥ `minDays` days, with ≥ `minRecentWeeks` of those weeks in the last `recentDays`.
        /// `weeks` counts training weeks so far.
        case notEnoughData(sessions: Int, weeks: Int)
        /// The latest session is more than `maxStaleDays` old: the trend says nothing about now.
        case tooOld(daysSinceLast: Int)
        /// Trend is flat or falling: no projection. `change` is the fitted lb change over the
        /// span of the data.
        case flat(current: Double, change: Double, sessions: Int)
        case rising(current: Double, targets: [Target], sessions: Int)
    }

    public static let minSessions = 6
    /// Separate training weeks (one point each) the trend is fitted to.
    public static let minWeeks = 4
    public static let minDays = 28
    /// At least this many of the training weeks must fall in the `recentDays` before the latest
    /// session, so a trend can't rest on one recent day and an old cluster.
    public static let minRecentWeeks = 2
    public static let recentDays = 28
    /// Projections stop at this many weeks ahead.
    public static let horizons = [4, 12]
    /// The latest session must be at most this many days old.
    public static let maxStaleDays = 21
    /// Largest projected gain per week, as a fraction of the current estimate.
    public static let maxWeeklyGain = 0.01

    private static let day = 86_400.0
    private static let week = 7 * day

    /// One point per training week: walking forward, a session starts a new week once it's 7+
    /// days after the current week's first session, and each week keeps its best estimate (at
    /// that session's date). Several sessions in one week are one week of evidence, not several.
    /// `points` must be sorted by date.
    static func weekly(_ points: [Point]) -> [Point] {
        var weeks: [(start: Date, best: Point)] = []
        for p in points {
            if let w = weeks.last, p.date.timeIntervalSince(w.start) < week {
                if p.value > w.best.value { weeks[weeks.count - 1].best = p }
            } else {
                weeks.append((p.date, p))
            }
        }
        return weeks.map(\.best)
    }

    public static func project(_ input: [Point], now: Date = .now) -> Result {
        let points = input.filter { $0.value.isFinite && $0.value > 0 && $0.date <= now }.sorted { $0.date < $1.date }
        guard let first = points.first, let last = points.last else { return .notEnoughData(sessions: 0, weeks: 0) }
        let sinceLast = now.timeIntervalSince(last.date)
        guard sinceLast <= Double(maxStaleDays) * day else {
            return .tooOld(daysSinceLast: Int((sinceLast / day).rounded(.down)))
        }
        let weeks = weekly(points)
        let spanDays = Int((last.date.timeIntervalSince(first.date) / day).rounded(.down))
        let recentStart = last.date.addingTimeInterval(-Double(recentDays) * day)
        let recent = weeks.filter { $0.date >= recentStart }
        let short = Result.notEnoughData(sessions: points.count, weeks: weeks.count)
        guard points.count >= minSessions, weeks.count >= minWeeks, spanDays >= minDays,
              recent.count >= minRecentWeeks else { return short }

        func x(_ d: Date) -> Double { log(max(0, d.timeIntervalSince(first.date)) / week + 1) }
        let days = weeks.map { $0.date.timeIntervalSince(first.date) / day }
        let xs = weeks.map { x($0.date) }, ys = weeks.map(\.value)
        guard let (slope, intercept) = theilSen(xs, ys, days: days) else { return short }
        func fit(_ d: Date) -> Double { intercept + slope * x(d) }

        // "Now" is the trend at the latest session, never extrapolated past it, and never
        // outside what the recent weeks actually showed.
        let current = min(max(fit(last.date), recent.map(\.value).min()!), recent.map(\.value).max()!)
        let residuals = zip(xs, ys).map { $1 - (intercept + slope * $0) }
        let spread = max(1.4826 * median(residuals.map(abs)), 0.015 * current)
        /// Fitted gain over `weeks` more weeks of training after the latest session.
        func gain(_ weeks: Int) -> Double { fit(last.date.addingTimeInterval(Double(weeks) * week)) - fit(last.date) }
        guard slope > 0, gain(12) >= 0.005 * current else {
            return .flat(current: current, change: fit(last.date) - fit(first.date), sessions: points.count)
        }

        let spanWeeks = max(Double(spanDays) / 7, 1)
        let targets = horizons.map { weeks -> Target in
            let date = now.addingTimeInterval(Double(weeks) * week)
            let fitted = gain(weeks)
            let cap = current * maxWeeklyGain * Double(weeks)
            let g = min(fitted, cap)
            let value = current + g
            // Wider the further out, relative to how much history there is.
            let half = (spread + 0.25 * g) * (1 + Double(weeks) / spanWeeks).squareRoot()
            return Target(weeksAhead: weeks, date: date, value: value,
                          low: max(current - spread, value - half), high: value + half, isCapped: fitted > cap)
        }
        return .rising(current: current, targets: targets, sessions: points.count)
    }

    /// Median of pairwise slopes; intercept = median of y − slope·x. Pairs less than a week apart
    /// (by `days`, when given) are skipped: day-to-day noise isn't a trend. nil if no pair is left.
    static func theilSen(_ xs: [Double], _ ys: [Double], days: [Double]? = nil) -> (slope: Double, intercept: Double)? {
        var slopes: [Double] = []
        for i in xs.indices {
            for j in xs.indices where j > i && abs(xs[j] - xs[i]) > 1e-9 {
                if let days, abs(days[j] - days[i]) < 7 { continue }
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
