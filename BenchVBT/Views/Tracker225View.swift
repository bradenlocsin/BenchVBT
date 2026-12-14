import Charts
import SwiftData
import SwiftUI
import VBTCore

/// Plateau check at one bench weight: reps, best MCV, first-rep MCV. If first-rep MCV at the
/// same weight is trending up, you're getting stronger even when reps don't move.
///
/// Why not a fixed 225: it only helped people whose working weight is 225. It now defaults to
/// the bench weight you've done most often (heaviest on a tie), and you can pick another.
struct Tracker225View: View {
    @Query(filter: #Predicate<BenchSet> { $0.exerciseRaw == "bench" && $0.reps > 0 }, sort: \BenchSet.date)
    private var benchSets: [BenchSet]
    @AppStorage("tracker.weightLb") private var picked: Double = 0

    /// Bench weights with how many sets each, most-used first.
    private var loads: [(weight: Double, count: Int)] {
        Dictionary(grouping: benchSets, by: \.weightLb)
            .map { (weight: $0.key, count: $0.value.count) }
            .sorted { ($0.count, $0.weight) > ($1.count, $1.weight) }
    }

    private var load: Double {
        if picked > 0, loads.contains(where: { $0.weight == picked }) { return picked }
        return loads.first?.weight ?? 225
    }

    private var sets: [BenchSet] { benchSets.filter { $0.weightLb == load } }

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
                if loads.count > 1 {
                    Picker("Weight", selection: Binding(get: { load }, set: { picked = $0 })) {
                        ForEach(loads, id: \.weight) { l in
                            Text("\(Self.lb(l.weight)) lb · \(l.count)").tag(l.weight)
                        }
                    }
                }
                LabeledContent("Rep PR", value: repPR > 0 ? "\(Self.lb(load)) × \(repPR)" : "—")
                if let last = sets.last {
                    LabeledContent("Last", value: last.loadLabel)
                }
            }

            if velocityPoints.count >= 2 {
                Section("First speed (m/s)") {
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
                                        .foregroundStyle(d >= 0 ? .mint : .secondary)
                                }
                            }
                            .font(.caption2.monospacedDigit())
                        } else {
                            Text("First speed unavailable").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("\(Self.lb(load)) Tracker")
    }

    private static func lb(_ w: Double) -> String {
        w.rounded() == w ? String(Int(w)) : String(format: "%.1f", w)
    }

    /// First-rep MCV change vs. the previous set at this weight that had velocity data.
    private func delta(at index: Int) -> Double? {
        guard let current = sets[index].firstRepMCV else { return nil }
        let previous = TrainingComparison.previous(exercise: .benchPress, weight: load, before: sets[index].date,
                                                   history: sets.map(\.record))?.firstRepMCV
        return previous.map { current - $0 }
    }
}
