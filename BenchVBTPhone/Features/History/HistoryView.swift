import SwiftData
import SwiftUI
import VBTCore

/// Every saved set, grouped by training day, newest first.
struct HistoryView: View {
    @Query(sort: \BenchSet.date, order: .reverse) private var sets: [BenchSet]
    @Environment(\.modelContext) private var modelContext
    @Environment(PhoneSync.self) private var sync
    @AppStorage(PhoneSettingsKeys.threshold) private var threshold: Double = 20

    @State private var filter = HistoryFilter.all
    @State private var loadFilter: Double?
    @State private var liftFilter: Exercise?
    @State private var deleteError: String?
    @State private var showingAdd = false
    @State private var addKind = HistoryManualSetSheet.Kind.set

    private var filtered: [BenchSet] {
        sets.filter { s in
            switch filter {
            case .all: true
            case .velocity: !s.isManualEntry && !s.repMCVs.isEmpty
            case .manual: s.isManualEntry
            }
        }
        .filter { s in liftFilter.map { s.exercise == $0 } ?? true }
        .filter { s in loadFilter.map { s.weightLb == $0 } ?? true }
    }

    var body: some View {
        NavigationStack {
            Group {
                if sets.isEmpty {
                    ScrollView {
                        Card {
                            EmptyStateView(title: "No sets yet",
                                           message: "Sets you record on Apple Watch appear here. You can also log one by hand with +.",
                                           systemImage: "list.bullet.rectangle.portrait")
                        }
                        .padding(Theme.screenPadding)
                    }
                    .screenBackground()
                } else {
                    list
                }
            }
            .navigationTitle("History")
            .navigationDestination(for: BenchSet.self) { SetDetailView(set: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { filterMenu }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Log a set", systemImage: "square.and.pencil") { addKind = .set; showingAdd = true }
                        Button("Log a tested max", systemImage: "trophy") { addKind = .testedMax; showingAdd = true }
                    } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Log a set")
                }
            }
            .alert("Couldn’t delete set", isPresented: Binding(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } })) {
                Button("OK") { deleteError = nil }
            } message: { Text(deleteError ?? "") }
            .onAppear {
                guard DemoData.isRequested else { return }
                // `-logSet` opens the manual-entry sheet on launch (for screenshots).
                let args = ProcessInfo.processInfo.arguments
                if args.contains("-logSet") { showingAdd = true }
                if args.contains("-logMax") { addKind = .testedMax; showingAdd = true }
            }
            .sheet(isPresented: $showingAdd, onDismiss: { addKind = .set }) {
                HistoryManualSetSheet(exercise: liftFilter ?? NextSetStore.exercise, kind: addKind)
            }
        }
    }

    // MARK: List

    private var list: some View {
        let days = Analytics.days(filtered)
        return List {
            if isFiltering {
                Section {
                    HStack {
                        Text("\(filtered.count) of \(sets.count) sets")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Clear filter") {
                            withAnimation { filter = .all; loadFilter = nil; liftFilter = nil }
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                    .font(.subheadline)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                }
            }
            if days.isEmpty {
                Section {
                    EmptyStateView(title: "Nothing matches", message: "Try a different filter.",
                                   systemImage: "line.3.horizontal.decrease.circle")
                        .listRowBackground(Theme.card)
                }
            }
            ForEach(days) { day in
                Section {
                    ForEach(day.sets.reversed()) { set in
                        NavigationLink(value: set) {
                            HistorySetRow(set: set, threshold: threshold)
                        }
                        .listRowBackground(Theme.card)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) { delete(set) } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                } header: {
                    HistoryDayHeader(day: day)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(Theme.sectionSpacing)
        .scrollContentBackground(.hidden)
        .screenBackground()
        .animation(.default, value: filtered.count)
    }

    private var isFiltering: Bool { filter != .all || loadFilter != nil || liftFilter != nil }

    private var filterMenu: some View {
        Menu {
            Picker("Show", selection: $filter.animation()) {
                ForEach(HistoryFilter.allCases) { f in
                    Label(f.title, systemImage: f.systemImage).tag(f)
                }
            }
            Picker("Lift", selection: $liftFilter.animation()) {
                Text("All lifts").tag(Exercise?.none)
                ForEach(Exercise.allCases.filter { e in sets.contains { $0.exercise == e } }) { e in
                    Text(e.name).tag(Optional(e))
                }
            }.pickerStyle(.menu)
            Picker("Load", selection: $loadFilter.animation()) {
                Text("All loads").tag(Double?.none)
                ForEach(Analytics.loads(sets.filter { liftFilter == nil || $0.exercise == liftFilter }), id: \.weightLb) { load in
                    Text("\(Fmt.weight(load.weightLb)) lb  ·  \(load.count) sets").tag(Double?.some(load.weightLb))
                }
            }
            .pickerStyle(.menu)
        } label: {
            Image(systemName: isFiltering ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
        }
        .accessibilityLabel("Filter")
        .onChange(of: liftFilter) { loadFilter = nil }
    }

    private func delete(_ set: BenchSet) {
        let id = set.uuid
        do {
            modelContext.delete(set)
            try modelContext.commitChanges()
            sync.sendDeletion([id])
        } catch { deleteError = error.localizedDescription }
    }
}

// MARK: - Filter

private enum HistoryFilter: String, CaseIterable, Identifiable {
    case all, velocity, manual
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "All sets"
        case .velocity: "With velocity"
        case .manual: "Manual only"
        }
    }
    var systemImage: String {
        switch self {
        case .all: "list.bullet"
        case .velocity: "speedometer"
        case .manual: "pencil"
        }
    }
}

// MARK: - Day header

private struct HistoryDayHeader: View {
    let day: WorkoutDay

    var body: some View {
        AdaptiveStack(alignment: .firstTextBaseline, verticalSpacing: 2) {
            Text(Fmt.relativeDay(day.day))
                .font(.system(.title3, design: .rounded, weight: .bold))
                .foregroundStyle(Color.primary)
            Spacer(minLength: 8)
            Text(summary)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.muted)
                .monospacedDigit()
        }
        .textCase(nil)
        .padding(.horizontal, -12)
        .padding(.bottom, 2)
    }

    private var summary: String {
        let s = day.sets.count
        return "\(s) \(s == 1 ? "set" : "sets") · \(day.totalReps) reps · \(Fmt.volume(day.volumeLb)) lb"
    }
}
