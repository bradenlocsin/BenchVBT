import Charts
import SwiftUI

private struct WeekBucket: Identifiable {
    let start: Date
    let volume: Double
    let reps: Int
    let sets: Int
    let avgVelocityLoss: Double?
    var id: Date { start }
}

/// Weekly training volume (lb lifted) with this-week / average / velocity-loss summary.
struct TrendsWeeklyCard: View {
    let sets: [BenchSet]
    let cutoff: Date?
    let range: TrendsRange

    @AppStorage(PhoneSettingsKeys.threshold) private var threshold: Double = 20

    var body: some View {
        let weeks = buckets
        let currentWeek = Calendar.current.dateInterval(of: .weekOfYear, for: .now)?.start
        let thisWeek = weeks.first { $0.start == currentWeek }
        let avg = weeks.isEmpty ? 0 : weeks.map(\.volume).reduce(0, +) / Double(weeks.count)
        let losses = sets.filter { s in cutoff.map { s.date >= $0 } ?? true }.compactMap(\.velocityLossPercent)
        let avgLoss = losses.isEmpty ? nil : losses.reduce(0, +) / Double(losses.count)

        return Card {
            VStack(alignment: .leading, spacing: 16) {
                TrendsCardHeader(title: "Weekly volume",
                                 subtitle: "Total weight moved per week (weight × reps).",
                                 systemImage: "chart.bar.fill")

                HStack(alignment: .top, spacing: 12) {
                    StatTile(title: "This week", value: Self.short(thisWeek?.volume ?? 0), unit: "lb",
                             caption: "\(thisWeek?.sets ?? 0) sets · \(thisWeek?.reps ?? 0) reps")
                    StatTile(title: "Weekly avg", value: Self.short(avg), unit: "lb", caption: range.phrase)
                    StatTile(title: "Avg VL", value: Fmt.percent(avgLoss),
                             caption: "threshold \(Int(threshold))%",
                             tint: avgLoss.map { velocityLossColor($0, threshold: threshold) } ?? .primary)
                }

                if weeks.isEmpty {
                    Text("No sets in the \(range.phrase).")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    chart(weeks, current: currentWeek, average: avg)
                        .frame(height: 170)
                }
            }
        }
    }

    private func chart(_ weeks: [WeekBucket], current: Date?, average: Double) -> some View {
        Chart {
            ForEach(weeks) { w in
                BarMark(x: .value("Week", w.start, unit: .weekOfYear),
                        y: .value("Volume", w.volume))
                    .foregroundStyle(w.start == current ? AnyShapeStyle(Theme.accentGradient)
                                                        : AnyShapeStyle(Theme.accent.opacity(0.35)))
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .accessibilityLabel("Week of \(w.start.formatted(.dateTime.month(.wide).day()))")
                    .accessibilityValue("\(Fmt.volume(w.volume)) pounds, \(w.sets) sets, \(w.reps) reps")
            }
            if weeks.count > 1 {
                RuleMark(y: .value("Average", average))
                    .foregroundStyle(Color.secondary.opacity(0.6))
                    .accessibilityLabel("Weekly average")
                    .accessibilityValue("\(Fmt.volume(average)) pounds")
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .annotation(position: .top, alignment: .trailing, spacing: 2) {
                        Text("avg")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
            }
        }
        .chartYScale(domain: 0...max(1000, (weeks.map(\.volume).max() ?? 0) * 1.15))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day(), centered: true)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.12))
                AxisValueLabel {
                    if let v = value.as(Double.self) { Text(Self.short(v)) }
                }
            }
        }
    }

    private var buckets: [WeekBucket] {
        let cal = Calendar.current
        let inRange = sets.filter { s in cutoff.map { s.date >= $0 } ?? true }
        let grouped = Dictionary(grouping: inRange) { cal.dateInterval(of: .weekOfYear, for: $0.date)?.start ?? $0.date }
        return grouped.map { start, sets in
            let losses = sets.compactMap(\.velocityLossPercent)
            return WeekBucket(start: start,
                              volume: sets.reduce(0) { $0 + $1.weightLb * Double($1.reps) },
                              reps: sets.reduce(0) { $0 + $1.reps },
                              sets: sets.count,
                              avgVelocityLoss: losses.isEmpty ? nil : losses.reduce(0, +) / Double(losses.count))
        }
        .sorted { $0.start < $1.start }
    }

    /// "12.4k" / "860".
    static func short(_ v: Double) -> String {
        if v >= 10_000 { return String(format: "%.0fk", v / 1000) }
        if v >= 1000 { return String(format: "%.1fk", v / 1000) }
        return Fmt.volume(v)
    }
}
