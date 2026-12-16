import SwiftData
import SwiftUI
import VBTCore

/// Full breakdown of one set. Pushed from both Today and History.
struct SetDetailView: View {
    let set: BenchSet

    @Environment(\.modelContext) private var modelContext
    @AppStorage(PhoneSettingsKeys.threshold) private var threshold: Double = 20
    @AppStorage(PhoneSettingsKeys.mvt) private var benchMVT: Double = OneRepMax.benchMVT
    @Query(sort: \BenchSet.date) private var allSets: [BenchSet]

    @Environment(PhoneSync.self) private var sync
    @State private var fixing = false
    @State private var sharing = false
    @State private var reporting = false
    @State private var errorText: String?
    @State private var records: [PersonalBest] = []
    @State private var handledLaunch = false

    var body: some View {
        Group {
            if set.isDeleted || set.modelContext == nil {
                ContentUnavailableView("Set deleted", systemImage: "trash")
            } else { details }
        }
        .navigationTitle("Set details")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var details: some View {
        let m = SetVelocityMetrics(set: set, fallbackThreshold: threshold)
        let snapshot = m.record
        let history = allSets.filter { $0.exercise == snapshot.exercise }.map(\.record)
        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                SetReport(metrics: m, detailed: true)
                if !records.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Personal best", systemImage: "trophy.fill").font(.headline).foregroundStyle(Theme.accent)
                            ForEach(records, id: \.self) { item in
                                LabeledContent(item.title, value: item.value).font(.subheadline)
                            }
                        }
                    }
                }
                if set.reps > 0 {
                    if let previous = TrainingComparison.previous(exercise: set.exercise, weight: set.weightLb,
                                                                  before: set.date, history: history), m.hasVelocity {
                        Card { FirstRepComparison(current: snapshot, previous: previous) }
                    }
                    statsCard(m)
                    oneRepMaxCard
                }
                if set.exercise.pickerLift.oneArmVariant != nil { armsCard }
                if !m.allMCVs.isEmpty { repTable(m) }
                if sync.traceIDs.contains(set.uuid) { TraceLink(id: set.uuid) }
                Button("Report a problem", systemImage: "bubble.left.and.exclamationmark.bubble.right") {
                    reporting = true
                }
                .accessibilityIdentifier("detail.report")
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, Theme.screenPadding)
            .padding(.bottom, 32)
        }
        .defaultScrollAnchor(ProcessInfo.processInfo.arguments.contains("-scrollBottom") ? .bottom : .top)
        .screenBackground()
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Fix set") { fixing = true }
                    .font(.subheadline.weight(.semibold)).accessibilityIdentifier("detail.fix")
                Button("Share set", systemImage: "square.and.arrow.up") { sharing = true }
                    .accessibilityIdentifier("detail.share")
            }
        }
        .sheet(isPresented: $fixing) { FixSetSheet(set: set) }
        .sheet(isPresented: $reporting) { SetIssueSheet(set: snapshot) }
        .sheet(isPresented: $sharing) {
            ShareSetSheet(record: snapshot, records: records, sample: DemoData.isRequested)
        }
        .alert("Couldn’t save changes", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("OK") { errorText = nil }
        } message: { Text(errorText ?? "") }
        .task(id: history) {
            let mvt = benchMVT
            let results = await Task.detached {
                PersonalBest.earned(by: snapshot, history: history, benchMVT: mvt)
            }.value
            guard !Task.isCancelled else { return }
            records = results
            #if DEBUG
            if DemoData.isRequested && !handledLaunch {
                handledLaunch = true
                let args = ProcessInfo.processInfo.arguments
                if args.contains("-fixSet") { fixing = true }
                if args.contains("-shareSet") { sharing = true }
            }
            #endif
        }
    }

    private func statsCard(_ m: SetVelocityMetrics) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                if m.hasVelocity {
                    AdaptiveStack(verticalSpacing: 5) {
                        Text("Set stats").font(.headline)
                        Spacer(minLength: 0)
                        if let zone = m.zone { Pill(text: zone.name, color: Theme.accentSecondary) }
                        if let best = m.bestRepIndex {
                            Text("Fastest · #\(m.detectionNumbers[best])").font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                    AdaptiveStack(alignment: .top, spacing: 12) {
                        StatTile(title: "First rep", value: Fmt.mcv(m.first), unit: "m/s")
                        StatTile(title: "Average", value: Fmt.mcv(m.average), unit: "m/s")
                    }
                    AdaptiveStack(alignment: .top, spacing: 12) {
                        StatTile(title: "Peak speed", value: Fmt.mcv(m.peakMax), unit: "m/s")
                        StatTile(title: "Avg rep time", value: SetFormat.seconds(m.averageDuration), unit: "s")
                    }
                    Divider()
                }
                AdaptiveStack(alignment: .top, spacing: 12) {
                    StatTile(title: "Volume", value: Fmt.volume(m.volume), unit: "lb")
                    StatTile(title: "Epley", value: Fmt.weight(m.estimatedOneRepMax.rounded()), unit: "lb",
                             caption: "If taken to failure")
                }
            }
        }
    }

    private func saveChanges() {
        do {
            try modelContext.commitChanges()
            sync.send([set])
            sync.edited(set)
        } catch { errorText = error.localizedDescription }
    }

    // MARK: One arm / both arms

    /// For lifts done either way: fix a set logged with the wrong arms choice. One-arm sets are
    /// their own lift, so this moves the set between the two lifts' 1RMs, PRs and trends.
    private var armsCard: some View {
        let oneArm = Binding(get: { set.exercise.isOneArm }, set: { on in
            set.setExercise(set.exercise.withOneArm(on))
            saveChanges()
        })
        return Card {
            Toggle(isOn: oneArm.animation(.snappy)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("One arm at a time").font(.subheadline.weight(.semibold))
                    Text("One-arm sets get their own 1RM, PRs and trends. The weight is what one arm moved.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Theme.accent)
        }
    }

    // MARK: Estimated 1RM

    private var oneRepMaxCard: some View {
        let estimate = Analytics.estimate(for: set, among: allSets, benchMVT: benchMVT)
        let allIHad = Binding(get: { set.lastRepWasMax }, set: { on in
            set.setLastRepWasMax(on)
            saveChanges()
        })
        return Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("ESTIMATED 1RM").font(.eyebrow).foregroundStyle(.secondary)
                    Spacer()
                    if !set.exercise.hasPublishedMVT {
                        Pill(text: "Beta", color: Theme.warning)
                    }
                }
                if let estimate {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(E1RMFormat.value(estimate))
                            .font(.statNumber)
                            .foregroundStyle(Theme.accent)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("lb").font(.statUnit).foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        if !estimate.isLowerBound {
                            Text("Likely \(E1RMFormat.range(estimate)) lb")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    Text(caption(estimate))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                Toggle(isOn: allIHad.animation(.snappy)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Last rep was all I had").font(.subheadline.weight(.semibold))
                        Text("Turn on for a true max or a set to failure. Only complete speed data can teach your near-failure speed.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Theme.accent)
            }
        }
    }

    private func caption(_ e: E1RMEstimate) -> String {
        var text = E1RMFormat.basis(e)
        if let rir = e.repsInReserve, e.sources.contains(.velocityRIR), !e.isLowerBound {
            text += " · bar speed says \(E1RMFormat.repsInReserve(rir))"
        }
        return text + ". This is an estimate."
    }

    private func repTable(_ m: SetVelocityMetrics) -> some View {
        let tags = m.record.correction.outcomes
        return Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("Watch detections").font(.headline)
                Text("Original order · speed and peak in m/s").font(.caption).foregroundStyle(.secondary)
                ForEach(m.allMCVs.indices, id: \.self) { i in
                    if i > 0 { Divider() }
                    AdaptiveStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("#\(i + 1) · \(tags[i].label)").font(.subheadline.weight(.semibold))
                                .foregroundStyle(tags[i] == .completed ? Color.primary : Theme.warning)
                            if m.record.measurement?.detections.indices.contains(i) == true,
                               m.record.measurement?.detections[i].delivery == .endSet {
                                Text("Found at End Set").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("\(Fmt.mcv(m.allMCVs[i])) m/s").font(.body.weight(.semibold))
                            let peak = set.repPeakVelocities.indices.contains(i) ? set.repPeakVelocities[i] : nil
                            let time = set.repDurations.indices.contains(i) ? set.repDurations[i] : nil
                            let details = [peak.map { "Peak \(Fmt.mcv($0))" }, time.map { "\(SetFormat.seconds($0)) s" }].compactMap { $0 }
                            if !details.isEmpty {
                                Text(details.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.muted)
                            }
                        }.monospacedDigit()
                    }.accessibilityElement(children: .combine)
                }
            }
        }
    }
}
