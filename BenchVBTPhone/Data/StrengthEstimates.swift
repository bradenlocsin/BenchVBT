import Foundation
import VBTCore

/// Phone glue for `StrengthEstimator`: which MVT each lift uses and how estimates read on screen.
extension Analytics {
    /// The bench MVT is user-tunable in Settings; other lifts use their defaults.
    static func estimator(_ exercise: Exercise, benchMVT: Double) -> StrengthEstimator {
        StrengthEstimator(exercise: exercise, mvt: exercise == .benchPress ? benchMVT : nil)
    }

    /// Best estimate for one set, from its reps and speed plus the two weeks of that lift before it.
    static func estimate(for set: BenchSet, among sets: [BenchSet], benchMVT: Double) -> E1RMEstimate? {
        let lift = set.exercise
        let history = sets.filter { $0.exerciseRaw == lift.rawValue }.map(\.record)
        return estimator(lift, benchMVT: benchMVT).estimate(for: set.record, history: history)
    }

    /// Best estimate for a session's top-set lift, from that day's sets (plus the profile of the
    /// two weeks before).
    static func sessionEstimate(_ session: WorkoutDay, among sets: [BenchSet], benchMVT: Double) -> (lift: Exercise, estimate: E1RMEstimate)? {
        guard let lift = session.topSet?.exercise,
              let end = Calendar.current.date(byAdding: .day, value: 1, to: session.day)?.addingTimeInterval(-1)
        else { return nil }
        let history = sets.filter { $0.exerciseRaw == lift.rawValue }.map(\.record)
        return estimator(lift, benchMVT: benchMVT).estimate(history: history, asOf: end, since: session.day)
            .map { (lift, $0) }
    }
}

enum E1RMFormat {
    /// "283" or "≥ 285" for a lower bound.
    static func value(_ e: E1RMEstimate) -> String {
        (e.isLowerBound ? "≥ " : "") + Fmt.weight(e.value.rounded())
    }

    /// "270–296".
    static func range(_ e: E1RMEstimate) -> String {
        "\(Fmt.weight(e.low.rounded()))–\(Fmt.weight(e.high.rounded()))"
    }

    /// Short line saying what an estimate rests on.
    static func basis(_ e: E1RMEstimate) -> String {
        if e.isLowerBound { return "Bar speed says this set was far from failure, so this is a floor" }
        if e.assumesFailure && !e.sources.contains(.profile) { return "Weight × reps, assuming the set went to failure" }
        if e.repsInReserve == 0 && !e.sources.contains(.velocityRIR) && !e.sources.contains(.profile) {
            return "Weight × reps at true failure"
        }
        var parts: [String] = []
        if e.sources.contains(.velocityRIR) { parts.append("reps and last-rep speed") }
        else if e.sources.contains(.reps) { parts.append("weight × reps") }
        if e.sources.contains(.profile) { parts.append("your load–velocity profile") }
        if e.sources.contains(.testedMax) { parts.append("your last tested max") }
        if parts.isEmpty { return "From your tested max" }
        return "From " + parts.joined(separator: " + ")
    }

    /// "about 1 rep left" / "about 2.5 reps left" / "at or near failure".
    static func repsInReserve(_ r: Double) -> String {
        if r < 0.5 { return "at or near failure" }
        let rounded = (r * 2).rounded() / 2
        let text = rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
        return "about \(text) rep\(rounded == 1 ? "" : "s") left"
    }
}
