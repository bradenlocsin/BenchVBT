import Foundation
import VBTCore

/// One training day: all sets logged on the same calendar day.
struct WorkoutDay: Identifiable, Hashable {
    let day: Date
    /// Chronological.
    let sets: [BenchSet]

    var id: Date { day }
    var totalReps: Int { sets.reduce(0) { $0 + $1.reps } }
    var volumeLb: Double { sets.reduce(0) { $0 + $1.weightLb * Double($1.reps) } }
    /// Heaviest set (most reps breaks ties).
    var topSet: BenchSet? { sets.max { ($0.weightLb, $0.reps) < ($1.weightLb, $1.reps) } }
    var bestMCV: Double? { sets.compactMap(\.bestMCV).max() }
    var bestEstimatedOneRepMax: Double? { sets.map { OneRepMax.epley(weightLb: $0.weightLb, reps: $0.reps) }.max() }
}

enum Analytics {
    /// Sets grouped by calendar day, newest day first; sets within a day chronological.
    static func days(_ sets: [BenchSet]) -> [WorkoutDay] {
        let cal = Calendar.current
        return Dictionary(grouping: sets) { cal.startOfDay(for: $0.date) }
            .map { WorkoutDay(day: $0.key, sets: $0.value.sorted { $0.date < $1.date }) }
            .sorted { $0.day > $1.day }
    }

    /// Distinct loads with how many sets were done at each, heaviest first.
    static func loads(_ sets: [BenchSet]) -> [(weightLb: Double, count: Int)] {
        Dictionary(grouping: sets, by: \.weightLb)
            .map { ($0.key, $0.value.count) }
            .sorted { $0.0 > $1.0 }
    }

    /// Load–velocity profile from velocity sets in a window (default: last 6 weeks).
    static func profile(_ sets: [BenchSet], days window: Int? = 42, now: Date = .now) -> LoadVelocityProfile? {
        let cutoff = window.flatMap { Calendar.current.date(byAdding: .day, value: -$0, to: now) }
        let recent = sets.filter { s in !s.isManualEntry && cutoff.map { s.date >= $0 } ?? true }
        return LoadVelocityProfile.fit(sets: recent.map(\.record))
    }

    /// Sets at exactly this load, chronological.
    static func sets(_ sets: [BenchSet], atLoad weightLb: Double) -> [BenchSet] {
        sets.filter { $0.weightLb == weightLb }.sorted { $0.date < $1.date }
    }

    /// Best Epley e1RM across all sets.
    static func bestEstimatedOneRepMax(_ sets: [BenchSet]) -> Double? {
        sets.map { OneRepMax.epley(weightLb: $0.weightLb, reps: $0.reps) }.max()
    }
}

enum PhoneSettingsKeys {
    /// Velocity-loss threshold % (mirrored to the watch).
    static let threshold = SettingsKeys.threshold
    /// Minimum velocity threshold for e1RM from the load–velocity profile, m/s.
    static let mvt = "analysis.mvt"
    /// Load highlighted in the Trends tracker (default 225).
    static let trackedLoad = "trends.trackedLoad"
}
