import Foundation

// "Best estimate" 1RM (v1.3). Plain Epley assumes every set went to failure, and a load–velocity
// profile solved at a borrowed MVT explodes when the loads are close together (a 90 lb curl
// set read as a 221 lb max). This combines what a set actually tells us:
//   1. reps + reps-in-reserve (RIR) read from how slow the last rep was compared with your own
//      near-failure speed,
//   2. the load–velocity profile, only when the loads are spread far enough apart, and only for
//      lifts with a published minimum velocity threshold,
// and blends them by expected error into a point estimate with a range.

extension OneRepMax {
    /// Epley for fractional reps (reps + estimated reps in reserve). Matches `epley(weightLb:reps:)`
    /// at whole reps ≥ 2 and at a single, and interpolates between a single and a double so the
    /// estimate doesn't jump.
    public static func epley(weightLb: Double, totalReps reps: Double) -> Double {
        guard reps > 0 else { return 0 }
        guard reps > 1 else { return weightLb }
        if reps < 2 {
            let double = weightLb * (1 + 2.0 / 30)
            return weightLb + (double - weightLb) * (reps - 1)
        }
        return weightLb * (1 + reps / 30)
    }
}

extension Exercise {
    /// Lifts whose minimum velocity threshold comes from the literature for this kind of
    /// measurement (vertical bar speed). Curl speed is measured along the wrist's arc and the
    /// pulldown and row thresholds are borrowed, so their load–velocity profile isn't solved
    /// for a 1RM.
    public var hasPublishedMVT: Bool {
        switch self {
        case .benchPress, .squat, .overheadPress, .deadlift: true
        case .latPulldown, .tricepsPushdown, .row, .tBarRow, .curl, .curlOneArm: false
        }
    }
}

/// How the speed of a last rep compares with "nothing left": learned from your own hardest sets
/// once there are enough of them, otherwise the lift's default.
public struct FailureVelocity: Sendable, Equatable {
    /// Mean concentric velocity of a rep you couldn't have followed with another, m/s.
    public var velocity: Double
    /// Sets that showed they ended at or very near failure.
    public var grinderSets: Int
    /// true = learned from your own sets, false = the lift's default.
    public var isPersonal: Bool
    /// Learned from sets you marked "last rep was all I had", not just inferred from slowdown.
    /// Only then is an estimate's range narrowed for having a personal failure speed.
    public var isConfirmed: Bool

    /// Grinder sets needed before your own speed replaces the default.
    public static let setsNeeded = 3
    /// Velocity loss (best rep to last rep) that counts as failure evidence without the toggle.
    /// Deliberately well above the 20–40% loss targets people end sets at with reps still left,
    /// so a set stopped on target can't teach a failure speed. One conservative value for every
    /// lift rather than a per-lift number the research doc doesn't give.
    public static let failureLossPercent = 50.0
    /// A learned speed above this multiple of the default is treated as a misread, not a fact.
    public static let maxRatioToDefault = 1.5

    public init(velocity: Double, grinderSets: Int, isPersonal: Bool, isConfirmed: Bool = false) {
        self.velocity = velocity
        self.grinderSets = grinderSets
        self.isPersonal = isPersonal
        self.isConfirmed = isConfirmed
    }

    /// A set "ended at failure" if you said so, a spotter had to help, or bar speed fell by at
    /// least `failureLossPercent` over 3+ reps.
    public static func isGrinder(_ s: SetRecord) -> Bool {
        guard s.hasCompleteSpeeds else { return false }
        if s.lastRepWasMax || s.endedWithAssistance { return true }
        guard s.reps >= 3, let loss = s.velocityLossPercent ?? s.cleanMCVs.max().flatMap({ best in
            s.cleanMCVs.last.map { VelocityLoss.percent(best: best, current: $0) } }) else { return false }
        return loss >= failureLossPercent
    }

    /// Median of the three slowest last reps (one misread rep can't set it), or `fallback` until
    /// there are `setsNeeded` grinder sets. Once `setsNeeded` of them were marked "all I had",
    /// only those are used. A result above `maxRatioToDefault` × `fallback` falls back.
    public static func learn(from sets: [SetRecord], fallback: Double) -> FailureVelocity {
        let grinders = sets.filter(isGrinder)
        func lastReps(_ s: [SetRecord]) -> [Double] { s.compactMap { $0.cleanMCVs.last }.filter { $0 > 0.02 }.sorted() }
        let all = lastReps(grinders)
        let maxed = lastReps(grinders.filter(\.lastRepWasMax))
        let confirmed = maxed.count >= setsNeeded
        let lasts = confirmed ? maxed : all
        guard lasts.count >= setsNeeded, lasts[1] <= fallback * maxRatioToDefault else {
            return FailureVelocity(velocity: fallback, grinderSets: all.count, isPersonal: false)
        }
        return FailureVelocity(velocity: lasts[1], grinderSets: all.count, isPersonal: true, isConfirmed: confirmed)
    }
}

/// An estimated 1RM with its likely range.
public struct E1RMEstimate: Sendable, Equatable {
    public struct Sources: OptionSet, Sendable, Hashable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        /// Weight × reps.
        public static let reps = Sources(rawValue: 1)
        /// Reps in reserve read from last-rep speed.
        public static let velocityRIR = Sources(rawValue: 2)
        /// Load–velocity profile.
        public static let profile = Sources(rawValue: 4)
        /// A tested max logged before the recent window, weighted by how recent it is.
        public static let testedMax = Sources(rawValue: 8)
    }

    public var value: Double
    public var low: Double
    public var high: Double
    public var sources: Sources
    /// Reps in reserve read from bar speed (nil = unknown, e.g. a manual set).
    public var repsInReserve: Double?
    /// The reps part assumes the set went to failure (no speed to say otherwise).
    public var assumesFailure: Bool
    /// Relative standard error (0.08 = ±8%).
    public var relativeError: Double
    /// Only light sets (bar speed said far from failure) and no usable profile: the real max is
    /// probably higher. Show as "at least".
    public var isLowerBound: Bool

    public init(value: Double, low: Double, high: Double, sources: Sources, repsInReserve: Double? = nil,
                assumesFailure: Bool = false, relativeError: Double, isLowerBound: Bool = false) {
        self.isLowerBound = isLowerBound
        self.value = value
        self.low = low
        self.high = high
        self.sources = sources
        self.repsInReserve = repsInReserve
        self.assumesFailure = assumesFailure
        self.relativeError = relativeError
    }

    public var range: ClosedRange<Double> { low...high }

    init(value: Double, relativeError: Double, sources: Sources, repsInReserve: Double? = nil,
         assumesFailure: Bool = false) {
        self.init(value: value, low: value * (1 - relativeError), high: value * (1 + relativeError),
                  sources: sources, repsInReserve: repsInReserve, assumesFailure: assumesFailure,
                  relativeError: relativeError)
    }
}

/// Reps-in-reserve read from one set's rep speeds.
public struct RepsInReserve: Sendable, Equatable {
    public var reps: Double
    /// Speed said "far from failure": the real RIR is at least `reps`, and probably more.
    public var isCapped: Bool

    /// Beyond this the velocity read is too far from failure to mean much.
    public static let cap = 6.0
    /// Smallest per-rep slowdown assumed, m/s (flat or one-rep sets would otherwise divide by ~0).
    public static let minDropPerRep = 0.025

    /// Extrapolates the set's slowdown per rep until the speed reaches `failureVelocity`.
    /// The "last" speed is the mean of the last two reps (when there are 3+), so a single misread
    /// rep can't fake a grinder.
    public static func estimate(cleanMCVs v: [Double], failureVelocity: Double) -> RepsInReserve? {
        guard let last = v.last, let best = v.max(), let bestIndex = v.firstIndex(of: best) else { return nil }
        var endSpeed = last
        var endPosition = Double(v.count - 1)
        if v.count >= 3 {
            endSpeed = (v[v.count - 1] + v[v.count - 2]) / 2
            endPosition = Double(v.count) - 1.5
        }
        let span = endPosition - Double(bestIndex)
        let observedDrop = span >= 1 ? (best - endSpeed) / span : 0
        let drop = max(observedDrop, minDropPerRep)
        // Speed of the final rep itself on the fitted slowdown.
        let lastRepSpeed = v.count >= 3 ? endSpeed - drop * 0.5 : last
        let raw = max(0, (lastRepSpeed - failureVelocity) / drop)
        return raw > cap ? RepsInReserve(reps: cap, isCapped: true) : RepsInReserve(reps: raw, isCapped: false)
    }
}

/// The estimator for one lift.
public struct StrengthEstimator: Sendable {
    public var exercise: Exercise
    /// Minimum velocity threshold the load–velocity profile is solved at.
    public var mvt: Double

    /// Days of sets the load–velocity profile uses.
    public static let profileDays = 14
    /// The heaviest load must be at least this much heavier than the lightest (1.25 = 25%).
    public static let minLoadSpreadRatio = 1.25

    /// `mvt` overrides the lift's default (bench MVT is user-tunable).
    public init(exercise: Exercise, mvt: Double? = nil) {
        self.exercise = exercise
        self.mvt = mvt ?? exercise.defaultMVT
    }

    // MARK: Method 1: reps + reps in reserve

    /// e1RM from one set's weight, reps and (when there's bar speed) how close it ended to failure.
    public func repsEstimate(for s: SetRecord, failure: FailureVelocity) -> (estimate: E1RMEstimate, rirCapped: Bool)? {
        guard s.reps >= 1, s.weightLb > 0 else { return nil }
        let w = s.weightLb
        let reps = Double(s.reps)

        if s.lastRepWasMax {
            let e = OneRepMax.epley(weightLb: w, totalReps: reps)
            return (E1RMEstimate(value: e, relativeError: reps <= 1 ? 0.02 : 0.04, sources: [.reps],
                                 repsInReserve: 0), false)
        }

        // Machine handle speeds have no calibrated near-failure reference yet.
        guard exercise != .tricepsPushdown, s.hasCompleteSpeeds,
              let rir = RepsInReserve.estimate(cleanMCVs: s.cleanMCVs, failureVelocity: failure.velocity) else {
            // No speed: assume failure. Likely low, so the range leans up (up to 3 reps left).
            let e = OneRepMax.epley(weightLb: w, totalReps: reps)
            let hi = OneRepMax.epley(weightLb: w, totalReps: reps + 3)
            return (E1RMEstimate(value: e, low: e * 0.97, high: hi, sources: [.reps], repsInReserve: nil,
                                 assumesFailure: true, relativeError: 0.12), false)
        }

        if rir.isCapped && !s.endedWithAssistance {
            // Speed says far from failure: all we know is the max is at least weight × reps.
            let floor = OneRepMax.epley(weightLb: w, totalReps: reps)
            return (E1RMEstimate(value: floor, low: floor, high: OneRepMax.epley(weightLb: w, totalReps: reps + rir.reps),
                                 sources: [.reps, .velocityRIR], repsInReserve: rir.reps, relativeError: 0.25,
                                 isLowerBound: true), true)
        }

        // Spotter-assisted reps mean the set really did end at failure.
        let r = s.endedWithAssistance ? 0 : rir.reps
        let total = reps + r
        let e = OneRepMax.epley(weightLb: w, totalReps: total)
        var err = 0.05 + 0.02 * r
        if !failure.isConfirmed { err += 0.02 }
        if total > 10 { err += 0.01 * (total - 10) }
        err = min(err, 0.25)
        return (E1RMEstimate(value: e, relativeError: err, sources: [.reps, .velocityRIR], repsInReserve: r), false)
    }

    /// Combines several sets' reps estimates: the sets that ended closest to failure carry the
    /// most information, so only those within a little of the most certain one are averaged
    /// (weighted by certainty). Sets whose speed said "far from failure" are only used if
    /// nothing else exists, and then only as a floor.
    func combinedRepsEstimate(_ sets: [SetRecord], failure: FailureVelocity) -> (estimate: E1RMEstimate, isFloor: Bool)? {
        let all = sets.compactMap { repsEstimate(for: $0, failure: failure) }
        guard !all.isEmpty else { return nil }
        let usable = all.filter { !$0.rirCapped }.map(\.estimate)
        guard !usable.isEmpty else {
            // Every set was light: the best of them is a lower bound.
            return (all.map(\.estimate).max { $0.value < $1.value }!, true)
        }
        let minErr = usable.map(\.relativeError).min()!
        let chosen = usable.filter { $0.relativeError <= minErr + 0.02 }
        let weights = chosen.map { 1 / ($0.relativeError * $0.relativeError) }
        let total = weights.reduce(0, +)
        let value = zip(chosen, weights).map { $0.value * $1 }.reduce(0, +) / total
        let sources = chosen.reduce(into: E1RMEstimate.Sources()) { $0.formUnion($1.sources) }
        let rir = chosen.compactMap(\.repsInReserve)
        if chosen.allSatisfy(\.assumesFailure) {
            let low = chosen.map(\.low).min()!, high = chosen.map(\.high).max()!
            return (E1RMEstimate(value: value, low: min(low, value), high: max(high, value), sources: sources,
                                 repsInReserve: nil, assumesFailure: true, relativeError: minErr), false)
        }
        return (E1RMEstimate(value: value, relativeError: minErr, sources: sources,
                             repsInReserve: rir.isEmpty ? nil : rir.reduce(0, +) / Double(rir.count)), false)
    }

    // MARK: Method 2: load–velocity profile

    /// Whether these velocity sets span enough load for a profile: the heaviest at least 25%
    /// heavier than the lightest.
    public static func hasLoadSpread(_ sets: [SetRecord]) -> Bool {
        let loads = sets.filter { $0.reps > 0 && !$0.isManualEntry && $0.bestMCV != nil }.map(\.weightLb)
        guard let lo = loads.min(), let hi = loads.max(), lo > 0 else { return false }
        return hi >= lo * minLoadSpreadRatio
    }

    /// 1RM from the load–velocity profile of `sets`, or nil when it can't be trusted: the lift has
    /// no published MVT, the loads are too close together, the fit is poor, or the answer is
    /// implausible. `reference` (a reps-based estimate) tightens the spread rule to the
    /// two-point evidence: loads ≥ 25% of 1RM apart, the heaviest ≥ 75% of 1RM.
    public func profileEstimate(_ sets: [SetRecord], reference: Double? = nil) -> (estimate: E1RMEstimate, profile: LoadVelocityProfile)? {
        guard exercise.hasPublishedMVT else { return nil }
        let velocitySets = sets.filter { $0.reps > 0 && !$0.isManualEntry && $0.bestMCV != nil && $0.exercise == exercise }
        guard Self.hasLoadSpread(velocitySets), let p = LoadVelocityProfile.fit(sets: velocitySets) else { return nil }
        let e = p.estimatedOneRepMax(mvt: mvt)
        let lo = p.weightRange.lowerBound, hi = p.weightRange.upperBound
        guard e.isFinite, e > 0, e >= hi * 0.9, e <= hi * 2.5, p.r2 >= 0.5 else { return nil }
        let ref = reference ?? e
        guard hi - lo >= 0.25 * ref, hi >= 0.75 * ref else { return nil }
        var err = 0.10
        if p.r2 < 0.8 { err *= 1.5 }
        let reach = e / hi - 1 // how far past the heaviest set the line is stretched
        if reach > 0.3 { err += 0.05 }
        return (E1RMEstimate(value: e, relativeError: min(err, 0.25), sources: [.profile]), p)
    }

    // MARK: Blend

    /// Inverse-variance blend. The range is the blended error, widened to cover half the gap
    /// when the methods disagree.
    public static func blend(_ parts: [E1RMEstimate]) -> E1RMEstimate? {
        guard let first = parts.first else { return nil }
        if parts.count == 1 { return first }
        let weights = parts.map { 1 / ($0.relativeError * $0.relativeError) }
        let total = weights.reduce(0, +)
        let value = zip(parts, weights).map { $0.value * $1 }.reduce(0, +) / total
        let err = 1 / total.squareRoot()
        let gap = (parts.map(\.value).max()! - parts.map(\.value).min()!) / 2 / value
        let half = max(err, gap)
        let sources = parts.reduce(into: E1RMEstimate.Sources()) { $0.formUnion($1.sources) }
        return E1RMEstimate(value: value, low: value * (1 - half), high: value * (1 + half), sources: sources,
                            repsInReserve: parts.compactMap(\.repsInReserve).first,
                            assumesFailure: parts.allSatisfy(\.assumesFailure), relativeError: half)
    }

    // MARK: Entry points

    private func history(_ sets: [SetRecord], upTo end: Date) -> [SetRecord] {
        sets.filter { $0.exercise == exercise && $0.reps > 0 && $0.date <= end }
    }

    private func profileWindow(_ sets: [SetRecord], endingAt end: Date) -> [SetRecord] {
        let start = end.addingTimeInterval(-Double(Self.profileDays) * 86_400)
        return sets.filter { $0.date >= start && $0.date <= end }
    }

    /// Best estimate for one set: its reps + speed, blended with the profile of the two weeks
    /// up to it. `history` may hold any sets; only this lift's sets up to the set's date are used.
    public func estimate(for s: SetRecord, history all: [SetRecord]) -> E1RMEstimate? {
        let past = history(all, upTo: s.date)
        let failure = FailureVelocity.learn(from: past, fallback: mvt)
        var window = profileWindow(past, endingAt: s.date)
        if !window.contains(where: { $0.id == s.id }) { window.append(s) }
        return estimate(for: s, failure: failure, window: window)
    }

    func estimate(for s: SetRecord, failure: FailureVelocity, window: [SetRecord]) -> E1RMEstimate? {
        guard let reps = repsEstimate(for: s, failure: failure) else { return nil }
        let repsPart = reps.rirCapped ? nil : reps.estimate
        let profile = profileEstimate(window, reference: repsPart?.value)?.estimate
        if let blended = Self.blend([repsPart, profile].compactMap { $0 }) { return blended }
        // Light set and no usable profile: weight × reps is all there is, as a lower bound.
        return reps.estimate
    }

    /// What went into a current estimate, for showing the parts side by side.
    public struct Breakdown: Sendable {
        /// The blended best estimate.
        public var estimate: E1RMEstimate?
        /// Reps + speed part (may be a lower bound if every set was light).
        public var reps: E1RMEstimate?
        /// Load–velocity part, when the profile passed its guards.
        public var profile: E1RMEstimate?
        public var fittedProfile: LoadVelocityProfile?
        /// The profile window had loads ≥ 25% apart (false = "need a heavier or lighter set").
        public var hasLoadSpread: Bool
        public var failure: FailureVelocity
        /// Sets the reps part looked at.
        public var setCount: Int
    }

    // MARK: Tested max anchor

    /// How much one tested max counts, relative to one training session's estimate, when fresh.
    public static let testedMaxWeight = 3.0
    /// The extra weight halves every this many weeks: strength moves, so an old test says less.
    public static let testedMaxHalfLifeWeeks = 6.0
    /// Older tests are ignored.
    public static let testedMaxMaxAgeWeeks = 24.0
    /// Typical error of one session's estimate, the yardstick for the anchor's weight.
    static let sessionRelativeError = 0.06

    /// The latest tested max before `from` (the recent window already counts tests inside it),
    /// as an extra estimate whose weight is `testedMaxWeight` × ½^(age / half-life) sessions.
    /// Why an anchor and not the answer: a 1RM test itself varies about 4% from day to day, and
    /// strength keeps changing after it.
    public func testedMaxAnchor(_ past: [SetRecord], before from: Date, asOf date: Date) -> E1RMEstimate? {
        guard let t = past.filter({ $0.isTestedMax && $0.date < from && $0.exercise == exercise })
            .max(by: { $0.date < $1.date }) else { return nil }
        let ageWeeks = date.timeIntervalSince(t.date) / (7 * 86_400)
        guard ageWeeks >= 0, ageWeeks <= Self.testedMaxMaxAgeWeeks else { return nil }
        let weight = Self.testedMaxWeight * pow(0.5, ageWeeks / Self.testedMaxHalfLifeWeeks)
        return E1RMEstimate(value: t.weightLb, relativeError: Self.sessionRelativeError / weight.squareRoot(),
                            sources: [.testedMax], repsInReserve: 0)
    }

    /// Best current estimate as of `date`, with its parts: reps-based sets since `since` (default:
    /// the profile window) blended with the profile of the last two weeks and any recent tested max.
    public func breakdown(history all: [SetRecord], asOf date: Date, since: Date? = nil) -> Breakdown {
        let past = history(all, upTo: date)
        let failure = FailureVelocity.learn(from: past, fallback: mvt)
        let from = since ?? date.addingTimeInterval(-Double(Self.profileDays) * 86_400)
        let recent = past.filter { $0.date >= from }
        let window = profileWindow(past, endingAt: date)
        var result = Breakdown(hasLoadSpread: Self.hasLoadSpread(window), failure: failure, setCount: recent.count)
        guard !recent.isEmpty else { return result }
        let reps = combinedRepsEstimate(recent, failure: failure)
        let repsIsFloor = reps?.isFloor ?? true
        let profile = profileEstimate(window, reference: repsIsFloor ? nil : reps?.estimate.value)
        let anchor = testedMaxAnchor(past, before: from, asOf: date)
        let parts = [repsIsFloor && (profile != nil || anchor != nil) ? nil : reps?.estimate,
                     profile?.estimate, anchor].compactMap { $0 }
        result.reps = reps?.estimate
        result.profile = profile?.estimate
        result.fittedProfile = profile?.profile
        result.estimate = Self.blend(parts)
        return result
    }

    /// Best current estimate as of `date`. nil when there are no sets in the window.
    public func estimate(history all: [SetRecord], asOf date: Date, since: Date? = nil) -> E1RMEstimate? {
        breakdown(history: all, asOf: date, since: since).estimate
    }
}
