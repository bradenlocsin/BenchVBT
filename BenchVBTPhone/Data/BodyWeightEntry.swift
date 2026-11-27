import Foundation
import SwiftData

/// A body-weight reading (phone only).
@Model
final class BodyWeightEntry {
    var uuid: UUID = UUID()
    var date: Date
    var weightLb: Double
    /// Set when the reading was saved to / imported from Apple Health.
    var healthSampleID: UUID?

    init(date: Date, weightLb: Double, healthSampleID: UUID? = nil) {
        self.date = date
        self.weightLb = weightLb
        self.healthSampleID = healthSampleID
    }
}

enum BodyWeightMath {
    /// Mean of readings in the `days` days ending at `end` (inclusive).
    static func average(_ entries: [BodyWeightEntry], days: Int = 7, endingAt end: Date = .now) -> Double? {
        guard let start = Calendar.current.date(byAdding: .day, value: -days, to: end) else { return nil }
        let window = entries.filter { $0.date > start && $0.date <= end }
        guard !window.isEmpty else { return nil }
        return window.reduce(0) { $0 + $1.weightLb } / Double(window.count)
    }

    /// Trailing 7-day average at each reading (entries sorted ascending).
    static func movingAverage(_ sorted: [BodyWeightEntry], days: Int = 7) -> [(date: Date, lb: Double)] {
        sorted.map { e in (e.date, average(sorted, days: days, endingAt: e.date) ?? e.weightLb) }
    }

    /// Reading closest to `daysAgo` days before the latest one (within ±3 days).
    static func reading(_ sortedDesc: [BodyWeightEntry], daysBeforeLatest daysAgo: Int) -> BodyWeightEntry? {
        guard let latest = sortedDesc.first,
              let target = Calendar.current.date(byAdding: .day, value: -daysAgo, to: latest.date) else { return nil }
        return sortedDesc
            .filter { abs($0.date.timeIntervalSince(target)) <= 3 * 86_400 }
            .min { abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target)) }
    }
}
