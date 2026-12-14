import Foundation

public enum LiftLoad {
    public static let maximum = 995.0

    public static func parse(_ text: String, for exercise: Exercise, locale: Locale = .current) -> Double? {
        var input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if locale.decimalSeparator == "," { input = input.replacingOccurrences(of: ",", with: ".") }
        let pieces = input.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count <= 2, !pieces[0].isEmpty, pieces.allSatisfy({ $0.allSatisfy(\.isNumber) }),
              pieces.count == 1 || pieces[1].count == 1, let value = Double(input),
              (exercise.minWeightLb...maximum).contains(value) else { return nil }
        return value
    }

    public static func label(_ value: Double, locale: Locale = .current) -> String {
        value.formatted(.number.locale(locale).precision(.fractionLength(0...1)).grouping(.never))
    }
}

public enum TrainingComparison {
    /// Use the first matching successful set on the last day this load was trained.
    /// Never substitute today's warm-up, a different exercise, or a failed attempt.
    public static func previous(exercise: Exercise, weight: Double, before date: Date, history: [SetRecord],
                                calendar: Calendar = .current) -> SetRecord? {
        let cutoff = calendar.startOfDay(for: date)
        let eligible = history.filter {
            $0.exercise == exercise && $0.weightLb == weight && $0.reps > 0 && $0.date < cutoff
        }
        guard let day = eligible.map(\.date).max().map(calendar.startOfDay(for:)) else { return nil }
        return eligible.filter { $0.date >= day }.min { $0.date < $1.date }
    }
}

public enum PersonalBest: Hashable, Sendable {
    case mostReps(Int)
    case firstRepSpeed(Double)
    case heaviest(Double)
    case estimatedMax(Double)

    public var title: String {
        switch self {
        case .mostReps: "Most reps at this weight"
        case .firstRepSpeed: "Fastest first rep"
        case .heaviest: "Heaviest lift"
        case .estimatedMax: "Highest estimated 1RM"
        }
    }

    public var value: String {
        switch self {
        case .mostReps(let n): "\(n) \(n == 1 ? "rep" : "reps")"
        case .firstRepSpeed(let v): String(format: "%.2f m/s", v)
        case .heaviest(let w), .estimatedMax(let w): "\(LiftLoad.label(w)) lb"
        }
    }

    /// Compare displayed precision. A tie, lower bound, first observation, or zero
    /// successful reps cannot earn a record. History includes only strictly earlier sets.
    public static func earned(by set: SetRecord, history: [SetRecord], benchMVT: Double? = nil) -> [Self] {
        guard set.reps > 0 else { return [] }
        let prior = history.filter {
            $0.exercise == set.exercise && $0.reps > 0 && $0.date < set.date && $0.id != set.id
        }.sorted { $0.date < $1.date }
        guard !prior.isEmpty else { return [] }
        var result: [Self] = []
        let same = prior.filter { $0.weightLb == set.weightLb }
        if let high = same.map(\.reps).max(), set.reps > high { result.append(.mostReps(set.reps)) }
        if let high = same.compactMap(\.firstRepMCV).max(), let speed = set.firstRepMCV,
           (speed * 100).rounded() > (high * 100).rounded() { result.append(.firstRepSpeed(speed)) }
        if let high = prior.map(\.weightLb).max(), set.weightLb > high { result.append(.heaviest(set.weightLb)) }
        let estimator = StrengthEstimator(exercise: set.exercise, mvt: set.exercise == .benchPress ? benchMVT : nil)
        if let current = estimator.estimate(for: set, history: prior + [set]), !current.isLowerBound,
           let high = estimator.highestEstimate(in: prior), current.value.rounded() > high.rounded() {
            result.append(.estimatedMax(current.value.rounded()))
        }
        return result
    }
}

extension StrengthEstimator {
    /// A chronological pass over the same per-set estimator used in detail. Retain
    /// the active profile window and the three slowest qualifying speeds of each kind.
    func highestEstimate(in chronological: [SetRecord]) -> Double? {
        var high: Double?
        var window: [SetRecord] = []
        var confirmed: [SetRecord] = []
        var other: [SetRecord] = []
        func add(_ set: SetRecord, to group: inout [SetRecord]) {
            group.append(set)
            group.sort { ($0.cleanMCVs.last ?? 0) < ($1.cleanMCVs.last ?? 0) }
            if group.count > FailureVelocity.setsNeeded { group.removeLast() }
        }
        for s in chronological {
            if FailureVelocity.isGrinder(s), let v = s.cleanMCVs.last, v > 0.02 {
                if s.lastRepWasMax { add(s, to: &confirmed) } else { add(s, to: &other) }
            }
            let cutoff = s.date.addingTimeInterval(-Double(Self.profileDays) * 86_400)
            window.removeAll { $0.date < cutoff }
            window.append(s)
            let failure = FailureVelocity.learn(from: confirmed + other, fallback: mvt)
            if let e = estimate(for: s, failure: failure, window: window), !e.isLowerBound {
                high = max(high ?? e.value, e.value)
            }
        }
        return high
    }
}
