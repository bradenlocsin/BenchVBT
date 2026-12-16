import SwiftData
import SwiftUI
import VBTCore

struct HistoryView: View {
    @Query(sort: \BenchSet.date, order: .reverse) private var sets: [BenchSet]
    @Environment(\.modelContext) private var context

    @State private var lift: Exercise?
    @State private var errorMessage: String?

    private struct DayGroup: Identifiable {
        let day: Date
        let sets: [BenchSet]
        var id: Date { day }
    }

    private var groups: [DayGroup] {
        let cal = Calendar.current
        return Dictionary(grouping: sets.filter { lift == nil || $0.exercise == lift }) { cal.startOfDay(for: $0.date) }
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

            Picker("Lift", selection: $lift) {
                Text("All lifts").tag(nil as Exercise?)
                ForEach(Exercise.allCases) { e in Text(e.shortName).tag(Optional(e)) }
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
                        do {
                            try context.deleteSets(withIDs: ids)
                            WatchSync.shared.sendDeletion(ids)
                            SetSession.shared.setsDeleted(ids)
                        } catch { errorMessage = error.localizedDescription }
                    }
                }
            }
        }
        .navigationTitle("History")
        .alert("Couldn’t delete set", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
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
            if !set.record.outcomeSummary.isEmpty { Text(set.record.outcomeSummary).font(.caption2).foregroundStyle(.orange) }
            if set.exercise != .benchPress {
                Text(set.exercise.name).font(.caption2.weight(.semibold)).foregroundStyle(.green)
            }
            if let best = set.bestMCV {
                Text(String(format: "Best %.2f m/s", best) + (set.velocityLossPercent.map { String(format: " · −%.0f%%", $0) } ?? ""))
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
    @State private var correcting = false

    var body: some View {
        List {
            Section {
                LabeledContent("Lift", value: set.exercise.name)
                LabeledContent("Date", value: set.date.formatted(date: .abbreviated, time: .shortened))
                if let best = set.bestMCV { LabeledContent("Best speed", value: String(format: "%.2f m/s", best)) }
                if let vl = set.velocityLossPercent { LabeledContent("Velocity loss", value: String(format: "%.0f%%", vl)) }
                if let description = set.record.targetDescription { Text(description) }
                if !set.record.outcomeSummary.isEmpty { Text(set.record.outcomeSummary).foregroundStyle(.orange) }
                Text(set.record.completionSummary).font(.caption2)
                Button("Fix set") { correcting = true }
                if SetSession.shared.availableTraceID == set.uuid {
                    Button("Keep trace on iPhone") {
                        do { try SetSession.shared.keepTrace(for: set) }
                        catch { SetSession.shared.syncIssue = error.localizedDescription }
                    }
                }
            }
            if !set.repMCVs.isEmpty {
                Section("Reps · Speed / peak / time") {
                    ForEach(Array(set.repMCVs.enumerated()), id: \.offset) { i, mcv in
                        HStack {
                            let outcome = set.record.correction.outcomes[i]
                            Text(outcome == .completed ? "\(i + 1)" : outcome.label)
                                .foregroundStyle(outcome == .completed ? Color.secondary : .orange)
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
        .sheet(isPresented: $correcting) { FixSetSheet(set: set) }
    }

    private func value(_ a: [Double], _ i: Int) -> Double { i < a.count ? a[i] : 0 }
}
