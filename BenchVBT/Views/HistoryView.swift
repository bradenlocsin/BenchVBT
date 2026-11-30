import SwiftData
import SwiftUI
import VBTCore

struct HistoryView: View {
    @Query(sort: \BenchSet.date, order: .reverse) private var sets: [BenchSet]
    @Environment(\.modelContext) private var context

    private struct DayGroup: Identifiable {
        let day: Date
        let sets: [BenchSet]
        var id: Date { day }
    }

    private var groups: [DayGroup] {
        let cal = Calendar.current
        return Dictionary(grouping: sets) { cal.startOfDay(for: $0.date) }
            .map { DayGroup(day: $0.key, sets: $0.value.sorted { $0.date > $1.date }) }
            .sorted { $0.day > $1.day }
    }

    var body: some View {
        List {
            NavigationLink {
                Tracker225View()
            } label: {
                Label("Weight Tracker", systemImage: "chart.line.uptrend.xyaxis")
            }

            ForEach(groups) { group in
                Section(group.day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())) {
                    ForEach(group.sets) { set in
                        NavigationLink {
                            SetDetailView(set: set)
                        } label: {
                            SetRow(set: set)
                        }
                    }
                    .onDelete { offsets in
                        let doomed = offsets.map { group.sets[$0] }
                        let ids = doomed.map(\.uuid)
                        WatchSync.shared.sendDeletion(ids)
                        doomed.forEach(context.delete)
                        try? context.save()
                        SetSession.shared.setsDeleted(ids)
                    }
                }
            }
        }
        .navigationTitle("History")
        .overlay {
            if sets.isEmpty {
                ContentUnavailableView("No sets yet", systemImage: "dumbbell")
            }
        }
    }
}

struct SetRow: View {
    let set: BenchSet

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(set.loadLabel)
                .font(.headline.monospacedDigit())
            if set.exercise != .benchPress {
                Text(set.exercise.name).font(.caption2.weight(.semibold)).foregroundStyle(.green)
            }
            if let best = set.bestMCV {
                Text(String(format: "best %.2f · VL %.0f%%", best, set.velocityLossPercent ?? 0))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            } else if set.isManualEntry {
                Text("logged (no velocity)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct SetDetailView: View {
    let set: BenchSet
    @Environment(\.modelContext) private var context

    var body: some View {
        List {
            Section {
                LabeledContent("Lift", value: set.exercise.name)
                LabeledContent("Date", value: set.date.formatted(date: .abbreviated, time: .shortened))
                if let best = set.bestMCV { LabeledContent("Best MCV", value: String(format: "%.2f m/s", best)) }
                if let vl = set.velocityLossPercent { LabeledContent("Velocity loss", value: String(format: "%.0f%%", vl)) }
                if let th = set.thresholdPercent { LabeledContent("Threshold", value: String(format: "%.0f%%", th)) }
            }
            Section {
                Stepper(value: Binding(get: { set.spottedReps }, set: { n in
                    set.setSpotted(n)
                    try? context.save()
                    WatchSync.shared.send([set])
                }), in: 0...set.totalReps) {
                    LabeledContent("Spotted", value: "\(set.spottedReps)")
                }
            } footer: {
                Text("Reps your spotter helped with. Not counted toward PRs.")
            }
            if !set.repMCVs.isEmpty {
                Section("Reps · MCV / peak / time") {
                    ForEach(Array(set.repMCVs.enumerated()), id: \.offset) { i, mcv in
                        HStack {
                            Text(i < set.reps ? "\(i + 1)" : "S").foregroundStyle(i < set.reps ? .secondary : Color.orange)
                            Spacer()
                            Text(String(format: "%.2f", mcv)).bold()
                            Text(String(format: "%.2f", value(set.repPeakVelocities, i)))
                                .foregroundStyle(.secondary)
                            Text(String(format: "%.1fs", value(set.repDurations, i)))
                                .foregroundStyle(.secondary)
                        }
                        .font(.footnote.monospacedDigit())
                    }
                }
            }
        }
        .navigationTitle(set.loadLabel)
    }

    private func value(_ a: [Double], _ i: Int) -> Double { i < a.count ? a[i] : 0 }
}
