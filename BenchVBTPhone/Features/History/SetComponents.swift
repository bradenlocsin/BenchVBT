import Charts
import SwiftUI
import VBTCore

// Building blocks shared by the Today and History tabs and the set detail screen.
// Everything here is prefixed (`Set…` / `History…`) so it can't collide with other features.

// MARK: - Derived metrics

/// Read-only numbers derived from one `BenchSet`, computed once per render.
struct SetVelocityMetrics {
    let set: BenchSet
    /// The app-wide threshold, used when the set doesn't record its own.
    let fallbackThreshold: Double

    var hasVelocity: Bool { !set.repMCVs.isEmpty }
    /// Clean (unassisted) reps — what every stat is computed from.
    var mcvs: [Double] { self.set.cleanMCVs }
    /// Every rep including spotted ones, for the rep table.
    var allMCVs: [Double] { self.set.repMCVs }
    var best: Double? { self.set.bestMCV ?? mcvs.max() }
    var first: Double? { self.set.firstRepMCV }
    var average: Double? {
        mcvs.isEmpty ? nil : mcvs.reduce(0, +) / Double(mcvs.count)
    }
    var peakMax: Double? { self.set.repPeakVelocities.prefix(set.reps).max() }
    var averageDuration: Double? {
        let d = self.set.repDurations.prefix(set.reps)
        return d.isEmpty ? nil : d.reduce(0, +) / Double(d.count)
    }
    var velocityLoss: Double? {
        if let v = self.set.velocityLossPercent { return v }
        guard let best, let last = mcvs.last else { return nil }
        return VelocityLoss.percent(best: best, current: last)
    }
    /// Threshold in effect for this set, %.
    var threshold: Double { self.set.thresholdPercent ?? fallbackThreshold }
    /// MCV at which the set reaches its velocity-loss target.
    var rackLine: Double? { best.map { $0 * (1 - threshold / 100) } }
    var bestRepIndex: Int? { best.flatMap { b in mcvs.firstIndex(of: b) } }
    var zone: VelocityZone? { best.map(VelocityZone.init(mcv:)) }
    var estimatedOneRepMax: Double { OneRepMax.epley(weightLb: set.weightLb, reps: set.reps) }
    var volume: Double { self.set.weightLb * Double(set.reps) }
    var crossedThreshold: Bool { (velocityLoss ?? 0) >= threshold }
}

enum SetFormat {
    /// "225 × 6"
    static func load(_ set: BenchSet) -> String {
        "\(Fmt.weight(set.weightLb)) × \(set.reps)" + (set.spottedReps > 0 ? " +\(set.spottedReps)" : "")
    }
    /// "5:42 PM"
    static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
    /// "9,875" below 10k, "12.4k" above — fits a third-width tile.
    static func compactVolume(_ v: Double) -> String {
        v >= 10_000 ? String(format: "%.1fk", v / 1000) : Fmt.volume(v)
    }
    /// "1.42 s"
    static func seconds(_ s: Double?) -> String { s.map { String(format: "%.1f", $0) } ?? "—" }
}

// MARK: - Rep chart

/// Rep-by-rep MCV bars, coloured by velocity zone, with the dashed target line.
struct SetRepChart: View {
    let mcvs: [Double]
    let rackLine: Double?
    /// Label every bar (detail screen) instead of only the best rep.
    var labelsAllBars = false
    var height: CGFloat = 160

    @State private var grown = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Axis labels get huge at accessibility sizes: fewer of them, and a taller plot to hold them.
        let large = dynamicTypeSize.isAccessibilitySize
        let best = mcvs.max() ?? 1
        let bestIndex = mcvs.firstIndex(of: best)
        let top = max(best, rackLine ?? 0) * 1.22

        Chart {
            ForEach(Array(mcvs.enumerated()), id: \.offset) { i, v in
                BarMark(x: .value("Rep", "\(i + 1)"),
                        y: .value("MCV", grown ? v : 0),
                        width: .ratio(mcvs.count > 8 ? 0.68 : 0.5))
                    .foregroundStyle(VelocityZone(mcv: v).color.gradient)
                    .cornerRadius(6, style: .continuous)
                    .annotation(position: .top, spacing: 4) {
                        if labelsAllBars || i == bestIndex {
                            Text(Fmt.mcv(v))
                                .scaledSystemFont(size: 10, weight: i == bestIndex ? .bold : .medium, design: .rounded, relativeTo: .caption2)
                                .monospacedDigit()
                                .foregroundStyle(i == bestIndex ? .primary : .secondary)
                                .padding(.horizontal, 3)
                                .background(Theme.card, in: Capsule())
                                .opacity(grown ? 1 : 0)
                        }
                    }
            }
            if let rackLine {
                RuleMark(y: .value("Target", rackLine))
                    .foregroundStyle(Theme.danger.opacity(0.85))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 4]))
            }
        }
        .chartYScale(domain: 0...top)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: large ? 2 : 4)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.quaternary)
                AxisValueLabel(format: FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1)))
                    .font(.caption2)
            }
        }
        .chartXAxis {
            AxisMarks { _ in
                AxisValueLabel().font(.caption2)
            }
        }
        .frame(height: large ? height * 1.4 : height)
        .task {
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation(.spring(duration: 0.7, bounce: 0.15)) { grown = true }
        }
        .accessibilityLabel("Rep velocities")
        .accessibilityValue(mcvs.enumerated().map { "Rep \($0.offset + 1): \(Fmt.mcv($0.element)) metres per second" }
            .joined(separator: ", "))
    }
}

/// Legend line under a rep chart: "– – Target  0.42 m/s · 20% loss".
struct SetRackLineLegend: View {
    let rackLine: Double
    let threshold: Double

    var body: some View {
        HStack(spacing: 6) {
            Capsule()
                .stroke(Theme.danger, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                .frame(width: 18, height: 1.5)
            Text("Target")
                .foregroundStyle(Theme.danger)
                .fontWeight(.semibold)
            Text("\(Fmt.mcv(rackLine)) m/s · \(Fmt.percent(threshold)) loss")
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption)
    }
}

// MARK: - Mini bars

/// Tiny inline rep-velocity bars for list rows.
struct HistoryMiniBars: View {
    let mcvs: [Double]
    var height: CGFloat = 22

    var body: some View {
        let top = mcvs.max() ?? 1
        let low = (mcvs.min() ?? 0) * 0.6
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(mcvs.prefix(15).enumerated()), id: \.offset) { _, v in
                Capsule(style: .continuous)
                    .fill(VelocityZone(mcv: v).color)
                    .frame(width: 3.5, height: max(3, height * (v - low) / max(top - low, 0.01)))
            }
        }
        .frame(height: height, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

// MARK: - Set row

/// One set in a list: load, time, mini bars, best MCV and velocity-loss pill.
/// At accessibility text sizes the velocity half drops below the load so no number has to wrap.
struct HistorySetRow: View {
    let set: BenchSet
    let threshold: Double
    var showsDate = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let m = SetVelocityMetrics(set: set, fallbackThreshold: threshold)
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    loadColumn
                    if m.hasVelocity {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .center, spacing: 12) {
                                HistoryMiniBars(mcvs: m.mcvs)
                                bestMCV(m).fixedSize()
                                lossPill(m)
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(alignment: .center, spacing: 12) {
                                    HistoryMiniBars(mcvs: m.mcvs)
                                    bestMCV(m)
                                }
                                lossPill(m)
                            }
                        }
                    } else {
                        if set.isTestedMax {
                            Pill(text: "Tested max", color: Theme.accent, systemImage: "trophy.fill")
                        } else {
                            Pill(text: "Manual", color: .secondary, systemImage: "pencil")
                        }
                    }
                }
            } else {
                HStack(spacing: 12) {
                    loadColumn
                        .frame(minWidth: 84, alignment: .leading)

                    Spacer(minLength: 4)

                    if m.hasVelocity {
                        HistoryMiniBars(mcvs: m.mcvs)
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 4) {
                            bestMCV(m)
                            lossPill(m)
                        }
                        .frame(minWidth: 64, alignment: .trailing)
                    } else {
                        if set.isTestedMax {
                            Pill(text: "Tested max", color: Theme.accent, systemImage: "trophy.fill")
                        } else {
                            Pill(text: "Manual", color: .secondary, systemImage: "pencil")
                        }
                    }
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var loadColumn: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(Fmt.weight(set.weightLb))
                    .font(.system(.title3, design: .rounded, weight: .bold))
                Text("×")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("\(set.reps)")
                    .font(.system(.title3, design: .rounded, weight: .bold))
                if set.spottedReps > 0 {
                    Text("+\(set.spottedReps)")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(Theme.warning)
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            Text((set.exercise == .benchPress ? "" : "\(set.exercise.shortName) · ")
                 + (showsDate ? "\(Fmt.shortDay(set.date)) · \(SetFormat.time(set.date))" : SetFormat.time(set.date)))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private func bestMCV(_ m: SetVelocityMetrics) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(Fmt.mcv(m.best))
                .font(.system(.body, design: .rounded, weight: .semibold))
                .monospacedDigit()
            Text("m/s").font(.caption2.weight(.medium)).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    @ViewBuilder
    private func lossPill(_ m: SetVelocityMetrics) -> some View {
        if let loss = m.velocityLoss {
            Pill(text: "−\(Fmt.percent(loss))", color: velocityLossColor(loss, threshold: m.threshold))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
        }
    }
}
