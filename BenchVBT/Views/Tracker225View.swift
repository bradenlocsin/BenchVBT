import Charts
import SwiftData
import SwiftUI

/// Plateau check: every 225 set — reps, best MCV, first-rep MCV. If first-rep MCV at 225
/// is trending up, you're getting stronger even when reps don't move.
struct Tracker225View: View {
    @Query(filter: #Predicate<BenchSet> { $0.weightLb == 225 && $0.exerciseRaw == "bench" }, sort: \BenchSet.date)
    private var sets: [BenchSet]

    private var repPR: Int { sets.map(\.reps).max() ?? 0 }

    private struct Point: Identifiable {
        let date: Date
        let first: Double
        var id: Date { date }
    }

    private struct Row: Identifiable {
        let index: Int
        let set: BenchSet
        var id: Int { index }
    }

    private var velocityPoints: [Point] {
        sets.compactMap { s in s.firstRepMCV.map { Point(date: s.date, first: $0) } }
    }

    private var rows: [Row] {
        sets.enumerated().map { Row(index: $0.offset, set: $0.element) }.reversed()
    }

    var body: some View {
        List {
            Section {
                LabeledContent("Rep PR", value: repPR > 0 ? "225 × \(repPR)" : "—")
                if let last = sets.last {
                    LabeledContent("Last", value: last.loadLabel)
                }
            }

            if velocityPoints.count >= 2 {
                Section("1st-rep MCV (m/s)") {
                    Chart {
                        ForEach(velocityPoints) { p in
                            LineMark(x: .value("Date", p.date), y: .value("1st rep", p.first))
                            PointMark(x: .value("Date", p.date), y: .value("1st rep", p.first))
                        }
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 90)
                }
            }

            Section("Sets") {
                ForEach(rows) { row in
                    let i = row.index, s = row.set
                    VStack(alignment: .leading, spacing: 1) {
                        HStack {
                            Text("× \(s.reps)" + (s.spottedReps > 0 ? " +\(s.spottedReps)" : "")).font(.headline.monospacedDigit())
                            Spacer()
                            Text(s.date.formatted(.dateTime.month(.abbreviated).day()))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if let f = s.firstRepMCV, let b = s.bestMCV {
                            HStack(spacing: 6) {
                                Text(String(format: "1st %.2f", f))
                                Text(String(format: "best %.2f", b))
                                if let d = delta(at: i) {
                                    Text(String(format: "%+.2f", d))
                                        .foregroundStyle(d >= 0 ? .green : .red)
                                }
                            }
                            .font(.caption2.monospacedDigit())
                        } else {
                            Text("no velocity data").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("225 Tracker")
    }

    /// First-rep MCV change vs. the previous 225 set that had velocity data.
    private func delta(at index: Int) -> Double? {
        guard let current = sets[index].firstRepMCV else { return nil }
        let previous = sets[..<index].last { $0.firstRepMCV != nil }?.firstRepMCV
        return previous.map { current - $0 }
    }
}
