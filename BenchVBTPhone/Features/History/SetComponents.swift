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

    let record: SetRecord

    init(set: BenchSet, fallbackThreshold: Double) {
        self.set = set
        self.fallbackThreshold = fallbackThreshold
        self.record = set.record
    }

    var hasVelocity: Bool { !mcvs.isEmpty }
    var mcvs: [Double] { record.cleanMCVs }
    var allMCVs: [Double] { record.repMCVs }
    var best: Double? { mcvs.max() }
    var first: Double? { record.firstRepMCV }
    var detectionNumbers: [Int] { record.cleanIndices.map { $0 + 1 } }
    var average: Double? {
        mcvs.isEmpty ? nil : mcvs.reduce(0, +) / Double(mcvs.count)
    }
    var peakMax: Double? { record.cleanPeaks.max() }
    var averageDuration: Double? {
        let d = record.cleanDurations
        return d.isEmpty ? nil : d.reduce(0, +) / Double(d.count)
    }
    var velocityLoss: Double? {
        guard record.hasCompleteSpeeds else { return nil }
        if let v = self.set.velocityLossPercent { return v }
        guard let best, let last = mcvs.last else { return nil }
        return VelocityLoss.percent(best: best, current: last)
    }
    /// Threshold in effect for this set, %.
    var threshold: Double { self.set.thresholdPercent ?? fallbackThreshold }
    /// MCV at which the set reaches its velocity-loss target.
    var rackLine: Double? {
        guard record.targetEvent.enabled, let recorded = self.set.thresholdPercent else { return nil }
        return allMCVs.max().map { $0 * (1 - recorded / 100) }
    }
    var bestRepIndex: Int? { best.flatMap { b in mcvs.firstIndex(of: b) } }
    var zone: VelocityZone? { self.set.exercise == .benchPress ? best.map(VelocityZone.init(mcv:)) : nil }
    var estimatedOneRepMax: Double { OneRepMax.epley(weightLb: set.weightLb, reps: set.reps) }
    var volume: Double { self.set.weightLb * Double(set.reps) }
    var crossedThreshold: Bool { record.targetEvent.firstRep != nil }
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

/// Zero-based live and saved speeds. Cut the grid away under each number so
/// no line can cross the text, even over the report’s subtle gradient.
struct SetRepChart: View {
    let mcvs: [Double]
    let rackLine: Double?
    var labelsAllBars = false
    var height: CGFloat = 160
    var targetRep: Int?
    var detectionNumbers: [Int] = []
    var followLast = false
    @ScaledMetric(relativeTo: .caption) private var labelSize: CGFloat = 12
    @Environment(\.dynamicTypeSize) private var size

    private var fontSize: CGFloat { min(23, labelSize) }
    private var bestIndex: Int? { mcvs.max().flatMap { mcvs.firstIndex(of: $0) } }
    private func number(_ i: Int) -> Int { detectionNumbers.indices.contains(i) ? detectionNumbers[i] : i + 1 }

    var body: some View {
        let h = size.isAccessibilitySize ? max(210, height) : height
        GeometryReader { proxy in
            // Keep a five-rep set in view even on a small phone at accessibility sizes.
            let minBarWidth = fontSize * (labelsAllBars ? (size.isAccessibilitySize ? 2.56 : 3.05) : 2.3)
            let width = max(proxy.size.width, CGFloat(mcvs.count) * minBarWidth)
            ScrollView(.horizontal) {
                plot(width: width, height: h)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .scrollIndicators(width > proxy.size.width ? .automatic : .hidden, axes: .horizontal)
            .defaultScrollAnchor(followLast ? .trailing : .leading)
        }
        .frame(height: h)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Rep speeds")
    }

    private func plot(width: CGFloat, height: CGFloat) -> some View {
        let top = max(0.001, max(mcvs.max() ?? 0, rackLine ?? 0))
        let baseline = height - fontSize * 1.9
        let scale = max(12, baseline - fontSize * 2.8) / top
        let y = rackLine.map { baseline - $0 * scale }
        let step = width / CGFloat(max(mcvs.count, 1))
        func labelCenter(_ value: Double) -> CGFloat {
            let label = baseline - max(3, scale * value) - fontSize * 1.05
            guard let y, abs(y - label) < fontSize * 0.85 else { return label }
            return max(fontSize, y - fontSize)
        }
        return ZStack(alignment: .topLeading) {
            ZStack {
                ForEach(0..<4) { index in
                    Rectangle().fill(Color.primary.opacity(index == 0 ? 0.24 : 0.085))
                        .frame(width: width, height: index == 0 ? 1 : 0.75)
                        .position(x: width / 2, y: baseline - CGFloat(index) * scale * top / 3)
                }
                if let y {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: width, y: y))
                    }.stroke(Theme.chartAmber.opacity(0.85), style: StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
                }
            }
            .frame(width: width, height: height)
            .mask {
                Path { path in
                    path.addRect(CGRect(x: 0, y: 0, width: width, height: height))
                    let w = min(step, fontSize * 2.75)
                    for i in mcvs.indices where labelsAllBars || i == bestIndex {
                        path.addRect(CGRect(x: step * (CGFloat(i) + 0.5) - w / 2, y: labelCenter(mcvs[i]) - fontSize * 0.65,
                                            width: w, height: fontSize * 1.3))
                    }
                }.fill(style: FillStyle(eoFill: true))
            }
            .accessibilityHidden(true)
            HStack(spacing: 0) {
                ForEach(Array(mcvs.enumerated()), id: \.offset) { i, v in
                    let best = i == bestIndex
                    let hit = number(i) == targetRep
                    let bar = max(3, scale * v)
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(hit ? Theme.chartAmber : best ? Theme.chartMint : Theme.chartBlue)
                            .frame(width: min(49, step * 0.72), height: bar)
                            .position(x: step / 2, y: baseline - bar / 2)
                        if labelsAllBars || best {
                            Text(Fmt.mcv(v))
                                .font(.system(size: fontSize, weight: best ? .bold : .semibold, design: .rounded))
                                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.72)
                                .foregroundStyle(best ? Theme.accent : Color.primary)
                                .padding(.horizontal, 2)
                                .position(x: step / 2, y: labelCenter(v))
                        }
                        Text("\(number(i))")
                            .font(.system(size: fontSize, weight: hit || best ? .bold : .medium, design: .rounded))
                            .foregroundStyle(hit ? Theme.warning : best ? Theme.accent : Theme.muted)
                            .position(x: step / 2, y: baseline + fontSize * 1.1)
                    }
                    .frame(width: step, height: height)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Rep \(number(i))\(best ? ", fastest" : "")\(hit ? ", target reached" : "")")
                    .accessibilityValue("\(Fmt.mcv(v)) meters per second")
                }
            }
        }.frame(width: width, height: height)
    }
}

/// Legend line under a rep chart: "– – Target  0.42 m/s · 20% loss".
struct SetRackLineLegend: View {
    let rackLine: Double
    let threshold: Double

    var body: some View {
        HStack(spacing: 6) {
            Capsule()
                .stroke(Theme.warning, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                .frame(width: 18, height: 1.5)
            Text("Target")
                .foregroundStyle(Theme.warning)
                .fontWeight(.semibold)
            Text("\(Fmt.mcv(rackLine)) m/s · \(Fmt.percent(threshold)) loss")
                .foregroundStyle(Theme.muted)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption)
    }
}

/// Explain the one case in which the latest bar is below the target line
/// but the tracker has not yet crossed. Use unrounded speeds for the check.
struct TwoRepContext: View {
    let speeds: [Double]
    let threshold: Double

    var body: some View {
        if let latest = speeds.last, let best = speeds.max(), speeds.count >= 2,
           VelocityLoss.percent(best: best, current: latest) >= threshold {
            let mean = speeds.suffix(2).reduce(0, +) / 2
            let loss = VelocityLoss.percent(best: best, current: mean)
            if loss < threshold {
                let rounded = (loss * 10).rounded() / 10
                Text(rounded < threshold
                     ? "Last two reps averaged \(String(format: "%.1f", loss))% loss, below \(Fmt.percent(threshold))."
                     : "The last two reps averaged just under \(Fmt.percent(threshold)) loss.")
                    .font(.caption).foregroundStyle(Theme.mist)
            }
        }
    }
}

// MARK: - Mini bars

/// Tiny inline rep-velocity bars for list rows.
struct HistoryMiniBars: View {
    let mcvs: [Double]
    var height: CGFloat = 22
    var targetIndex: Int?

    var body: some View {
        let top = mcvs.max() ?? 1
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(mcvs.prefix(15).enumerated()), id: \.offset) { i, v in
                Capsule(style: .continuous)
                    .fill(i == targetIndex ? Theme.chartAmber : v == top ? Theme.chartMint : Theme.chartBlue)
                    .frame(width: 4, height: max(3, height * v / max(top, 0.01)))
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
                                HistoryMiniBars(mcvs: m.mcvs, targetIndex: m.record.targetEvent.firstRep.flatMap { m.detectionNumbers.firstIndex(of: $0) })
                                bestMCV(m).fixedSize()
                                lossPill(m)
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(alignment: .center, spacing: 12) {
                                    HistoryMiniBars(mcvs: m.mcvs, targetIndex: m.record.targetEvent.firstRep.flatMap { m.detectionNumbers.firstIndex(of: $0) })
                                    bestMCV(m)
                                }
                                lossPill(m)
                            }
                        }
                    } else {
                        if !set.isManualEntry {
                            Pill(text: set.reps == 0 ? "0 completed" : "No speeds", color: Theme.warning)
                        } else if set.isTestedMax {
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
                        HistoryMiniBars(mcvs: m.mcvs, targetIndex: m.record.targetEvent.firstRep.flatMap { m.detectionNumbers.firstIndex(of: $0) })
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 4) {
                            bestMCV(m)
                            lossPill(m)
                        }
                        .frame(minWidth: 64, alignment: .trailing)
                    } else {
                        if !set.isManualEntry {
                            Pill(text: set.reps == 0 ? "0 completed" : "No speeds", color: Theme.warning)
                        } else if set.isTestedMax {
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
            if !set.record.outcomeSummary.isEmpty {
                Text(set.record.outcomeSummary).font(.caption).foregroundStyle(Theme.warning)
            }
            Text("\(set.exercise.shortName) · "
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
            Text("−\(Fmt.percent(loss))")
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .foregroundStyle(Theme.muted)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
        }
    }
}
