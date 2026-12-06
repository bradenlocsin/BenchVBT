import Charts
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

    var body: some View {
        let m = SetVelocityMetrics(set: set, fallbackThreshold: threshold)
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                header(m)
                if set.exercise.pickerLift.oneArmVariant != nil {
                    armsCard
                }
                if m.hasVelocity {
                    chartCard(m)
                    statsCard(m)
                    oneRepMaxCard
                    spotterCard(m)
                    repTable(m)
                } else {
                    oneRepMaxCard
                    spotterCard(m)
                    manualCard(m)
                }
            }
            .padding(.horizontal, Theme.screenPadding)
            .padding(.bottom, 32)
        }
        .defaultScrollAnchor(ProcessInfo.processInfo.arguments.contains("-scrollBottom") ? .bottom : .top)
        .screenBackground()
        .navigationTitle("Set details")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Header

    private func header(_ m: SetVelocityMetrics) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(set.exercise.name) · \(Fmt.relativeDay(set.date)) · \(SetFormat.time(set.date))".uppercased())
                .font(.eyebrow)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Fmt.weight(set.weightLb))
                    .heroNumberFont()
                Text("lb")
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("×")
                    .font(.system(.title, design: .rounded, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 2)
                Text("\(set.reps)")
                    .heroNumberFont()
                Text(set.reps == 1 ? "rep" : "reps")
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            HStack(spacing: 6) {
                if let zone = m.zone {
                    Pill(text: zone.name, color: zone.color, systemImage: "bolt.fill")
                }
                if m.hasVelocity {
                    if m.crossedThreshold {
                        Pill(text: "Hit target", color: Theme.danger, systemImage: "flag.checkered")
                    }
                } else if set.isTestedMax {
                    Pill(text: "Tested max", color: Theme.accent, systemImage: "trophy.fill")
                } else {
                    Pill(text: "Manual", color: .secondary, systemImage: "pencil")
                }
                if set.spottedReps > 0 {
                    Pill(text: "+\(set.spottedReps) spotted", color: Theme.warning, systemImage: "hands.sparkles.fill")
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 8)
    }

    // MARK: Chart

    private func chartCard(_ m: SetVelocityMetrics) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Rep velocity").font(.headline)
                    Spacer()
                    Text("Mean concentric, m/s").font(.caption).foregroundStyle(.secondary)
                }
                SetRepChart(mcvs: m.mcvs, rackLine: m.rackLine, labelsAllBars: m.mcvs.count <= 10, height: 220)
                if let rack = m.rackLine {
                    SetRackLineLegend(rackLine: rack, threshold: m.threshold)
                }
            }
        }
    }

    // MARK: Stats

    private func statsCard(_ m: SetVelocityMetrics) -> some View {
        let lossTint = m.velocityLoss.map { velocityLossColor($0, threshold: m.threshold) } ?? .primary
        let lossCaption = "Threshold \(Fmt.percent(m.threshold))"
        return Card {
            Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 18) {
                GridRow {
                    StatTile(title: "Best MCV", value: Fmt.mcv(m.best), unit: "m/s",
                             caption: m.bestRepIndex.map { "Rep \($0 + 1)" })
                    StatTile(title: "Velocity loss", value: Fmt.percent(m.velocityLoss),
                             caption: lossCaption, tint: lossTint)
                }
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    StatTile(title: "First rep", value: Fmt.mcv(m.first), unit: "m/s")
                    StatTile(title: "Average", value: Fmt.mcv(m.average), unit: "m/s")
                }
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    StatTile(title: "Peak velocity", value: Fmt.mcv(m.peakMax), unit: "m/s")
                    StatTile(title: "Avg rep time", value: SetFormat.seconds(m.averageDuration), unit: "s")
                }
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    StatTile(title: "Volume", value: Fmt.volume(m.volume), unit: "lb")
                    StatTile(title: "Epley", value: Fmt.weight(m.estimatedOneRepMax.rounded()), unit: "lb",
                             caption: "If taken to failure")
                }
            }
        }
    }

    // MARK: One arm / both arms

    /// For lifts done either way: fix a set logged with the wrong arms choice. One-arm sets are
    /// their own lift, so this moves the set between the two lifts' 1RMs, PRs and trends.
    private var armsCard: some View {
        let oneArm = Binding(get: { set.exercise.isOneArm }, set: { on in
            set.setExercise(set.exercise.withOneArm(on))
            try? modelContext.save()
            PhoneSync.shared.send([set])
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
            try? modelContext.save()
            PhoneSync.shared.send([set])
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
                            .foregroundStyle(Theme.accentGradient)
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
                        Text("Turn on for a true max or a set to failure. It teaches the estimate your own near-failure speed.")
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
        return text + ". An estimate, not a tested max."
    }

    // MARK: Spotter

    private func spotterCard(_ m: SetVelocityMetrics) -> some View {
        let binding = Binding(get: { set.spottedReps }, set: { n in
            set.setSpotted(n)
            try? modelContext.save()
            PhoneSync.shared.send([set])
        })
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                Stepper(value: binding, in: 0...set.totalReps) {
                    HStack(spacing: 10) {
                        Image(systemName: "hands.sparkles.fill")
                            .foregroundStyle(set.spottedReps > 0 ? Theme.warning : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Spotted reps").font(.headline)
                            Text(set.spottedReps == 0 ? "None" :
                                    "Last \(set.spottedReps == 1 ? "rep" : "\(set.spottedReps) reps")")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Text(spotterCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var spotterCaption: String {
        var text = "Reps your spotter helped with are left out of rep PRs, 1RM and velocity loss."
        if let fail = set.record.spottedMCVs.first {
            text += " Bar speed when you failed: \(Fmt.mcv(fail)) m/s."
        }
        return text
    }

    // MARK: Rep table

    private func repTable(_ m: SetVelocityMetrics) -> some View {
        let best = m.best ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Reps")
            Card {
                VStack(spacing: 0) {
                    repRow("REP", "MCV", "PEAK", "TIME") { Text("DROP") }
                        .font(.eyebrow)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 10)
                    ForEach(Array(m.allMCVs.enumerated()), id: \.offset) { i, v in
                        let drop = VelocityLoss.percent(best: best, current: v)
                        let isBest = i == m.bestRepIndex
                        let spotted = i >= set.reps
                        Divider()
                        repRow(nil, Fmt.mcv(v), Fmt.mcv(value(set.repPeakVelocities, i)),
                               value(set.repDurations, i).map { String(format: "%.2fs", $0) } ?? "—",
                               rep: i + 1, zone: spotted ? nil : VelocityZone(mcv: v), bold: isBest) {
                            if spotted {
                                Text("Spotted").foregroundStyle(Theme.warning)
                            } else if isBest {
                                Text("Best").foregroundStyle(Theme.accent)
                            } else {
                                Text("−\(Fmt.percent(drop))")
                                    .foregroundStyle(velocityLossColor(drop, threshold: m.threshold))
                            }
                        }
                        .font(.system(.subheadline, design: .rounded))
                        .monospacedDigit()
                        .padding(.vertical, 10)
                    }
                }
            }
        }
    }

    /// One table row; numeric columns share the width and align trailing.
    private func repRow<Drop: View>(_ header: String?, _ mcv: String, _ peak: String, _ time: String,
                                    rep: Int = 0, zone: VelocityZone? = nil, bold: Bool = false,
                                    @ViewBuilder drop: () -> Drop) -> some View {
        HStack(spacing: 8) {
            Group {
                if let header {
                    Text(header)
                } else {
                    HStack(spacing: 8) {
                        Circle().fill(zone?.color ?? .secondary).frame(width: 8, height: 8)
                        Text("\(rep)").fontWeight(.semibold)
                    }
                }
            }
            .frame(width: 48, alignment: .leading)
            Text(mcv).fontWeight(bold ? .bold : nil).frame(maxWidth: .infinity, alignment: .trailing)
            Text(peak).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text(time).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .trailing)
            drop().fontWeight(header == nil ? .semibold : nil).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func value(_ a: [Double], _ i: Int) -> Double? { a.indices.contains(i) ? a[i] : nil }

    // MARK: Manual

    private func manualCard(_ m: SetVelocityMetrics) -> some View {
        VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
            Card {
                HStack(alignment: .top, spacing: 16) {
                    StatTile(title: "Volume", value: Fmt.volume(m.volume), unit: "lb")
                    StatTile(title: "Reps", value: "\(set.reps)")
                }
            }
            Card {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "applewatch.radiowaves.left.and.right")
                        .font(.title2)
                        .foregroundStyle(Theme.accentGradient)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("No velocity data").font(.headline)
                        Text("This set was logged by hand, so there's no rep-by-rep bar speed. Record your next set with BenchVBT on Apple Watch to see velocity, fatigue and your rack-it point.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}
