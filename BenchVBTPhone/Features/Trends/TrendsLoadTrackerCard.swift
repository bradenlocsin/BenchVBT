import Charts
import SwiftUI

/// One training day at the tracked weight.
private struct LoadDay: Identifiable {
    let day: Date
    /// First rep of the first velocity set that day — the freshest read of speed at this weight.
    let firstRep: Double?
    let best: Double?
    /// Best set's reps that day.
    let reps: Int
    let isManualOnly: Bool
    var id: Date { day }
}

private struct Verdict {
    enum Kind { case faster, plateau, slower, needsData }
    let kind: Kind
    let title: String
    let detail: String

    var color: Color {
        switch kind {
        case .faster: Theme.accent
        case .plateau: Theme.warning
        case .slower: Theme.danger
        case .needsData: .secondary
        }
    }

    var symbol: String {
        switch kind {
        case .faster: "arrow.up.right"
        case .plateau: "equal"
        case .slower: "arrow.down.right"
        case .needsData: "ellipsis"
        }
    }
}

/// "Am I getting faster at 225?" — speed and reps over time at one weight.
struct TrendsLoadTrackerCard: View {
    let allSets: [BenchSet]
    let cutoff: Date?
    let range: TrendsRange

    @AppStorage(PhoneSettingsKeys.trackedLoad) private var trackedLoad: Double = 225

    private static let firstRepLabel = "First rep"
    private static let bestRepLabel = "Best rep"

    var body: some View {
        let loads = Analytics.loads(allSets)
        let load = effectiveLoad(loads)
        let atLoad = Analytics.sets(allSets, atLoad: load)
        let inRange = atLoad.filter { s in cutoff.map { s.date >= $0 } ?? true }
        let days = Self.loadDays(inRange)
        let velocityDays = days.filter { $0.firstRep != nil }

        return Card {
            VStack(alignment: .leading, spacing: 16) {
                TrendsCardHeader(title: "Weight tracker",
                                 subtitle: "Same weight, faster bar = stronger. Pick a weight to check for a plateau.",
                                 systemImage: "scope")

                loadPicker(loads, selected: load)

                let verdict = Self.verdict(velocityDays, load: load)
                verdictRow(verdict)

                if days.isEmpty {
                    Text("No sets at \(Fmt.weight(load)) lb in the \(range.phrase).")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 80)
                } else {
                    let domain = Self.xDomain(days)
                    if velocityDays.isEmpty {
                        Text("These sets were logged by hand, so there's no bar-speed data — only reps.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        speedChart(velocityDays, domain: domain)
                            .frame(height: 180)
                    }
                    repsChart(days, domain: domain, repPR: repPR(atLoad))
                        .frame(height: 96)
                }

                Divider()
                summary(atLoad: atLoad, inRange: inRange, velocityDays: velocityDays, load: load)
            }
        }
        .animation(.snappy, value: load)
    }

    // MARK: Picker

    private func effectiveLoad(_ loads: [(weightLb: Double, count: Int)]) -> Double {
        if loads.contains(where: { $0.weightLb == trackedLoad }) { return trackedLoad }
        return loads.max { $0.count < $1.count }?.weightLb ?? trackedLoad
    }

    private func loadPicker(_ loads: [(weightLb: Double, count: Int)], selected: Double) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(loads.sorted { $0.weightLb < $1.weightLb }, id: \.weightLb) { item in
                        let isOn = item.weightLb == selected
                        Button {
                            trackedLoad = item.weightLb
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text(Fmt.weight(item.weightLb))
                                    .font(.subheadline.weight(isOn ? .bold : .semibold))
                                    .monospacedDigit()
                                Text("×\(item.count)")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(isOn ? Theme.accent.opacity(0.8) : .secondary)
                                    .monospacedDigit()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .foregroundStyle(isOn ? Theme.accent : .primary)
                            .background(isOn ? Theme.accent.opacity(0.16) : Theme.cardInset, in: Capsule())
                            .overlay(Capsule().strokeBorder(isOn ? Theme.accent.opacity(0.6) : .clear, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .id(item.weightLb)
                        .accessibilityLabel("\(Fmt.weight(item.weightLb)) pounds, \(item.count) sets")
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                .padding(.vertical, 1)
            }
            .padding(.horizontal, -Theme.cardPadding)
            .contentMargins(.horizontal, Theme.cardPadding, for: .scrollContent)
            .onAppear { proxy.scrollTo(selected, anchor: .center) }
            .sensoryFeedback(.selection, trigger: selected)
        }
    }

    // MARK: Verdict

    private func verdictRow(_ v: Verdict) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: v.symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(v.kind == .needsData ? Color.secondary : Color.white)
                .frame(width: 30, height: 30)
                .background(v.kind == .needsData ? AnyShapeStyle(Theme.cardInset) : AnyShapeStyle(v.color.gradient),
                            in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(v.title).font(.subheadline.weight(.semibold))
                Text(v.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(v.kind == .needsData ? Theme.cardInset : v.color.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: Theme.innerCornerRadius, style: .continuous))
    }

    /// First-rep speed change across the range, from a least-squares fit over time
    /// (steadier than latest − first, which one off day can swing).
    private static func firstRepChange(_ days: [LoadDay]) -> Double? {
        let pts = days.compactMap { d in d.firstRep.map { (d.day, $0) } }
        guard pts.count >= 2, let first = pts.first, let last = pts.last else { return nil }
        let xs = pts.map { $0.0.timeIntervalSince(first.0) / 86_400 }
        let ys = pts.map(\.1)
        let mx = xs.reduce(0, +) / Double(xs.count), my = ys.reduce(0, +) / Double(ys.count)
        let sxx = zip(xs, xs).map { ($0 - mx) * ($1 - mx) }.reduce(0, +)
        let sxy = zip(xs, ys).map { ($0 - mx) * ($1 - my) }.reduce(0, +)
        guard sxx > 0 else { return nil }
        return sxy / sxx * last.0.timeIntervalSince(first.0) / 86_400
    }

    private static func verdict(_ days: [LoadDay], load: Double) -> Verdict {
        let w = Fmt.weight(load)
        let pts = days.compactMap { d in d.firstRep.map { (d.day, $0) } }
        guard pts.count >= 2, let first = pts.first, let last = pts.last else {
            return Verdict(kind: .needsData, title: "Not enough sessions at \(w) yet",
                           detail: "Log velocity sets at \(w) lb on two or more days to see whether you're getting faster.")
        }
        let change = firstRepChange(days) ?? 0
        let spanDays = last.0.timeIntervalSince(first.0) / 86_400
        let weeks = max(1, Int((spanDays / 7).rounded()))
        let span = weeks == 1 ? "1 week" : "\(weeks) weeks"

        if abs(change) < 0.02 {
            return Verdict(kind: .plateau,
                           title: "Plateau at \(w) — first-rep speed flat for \(span)",
                           detail: "Try a new rep target, a small load jump or a bench variation to break through.")
        }
        if change > 0 {
            return Verdict(kind: .faster,
                           title: "Getting faster at \(w): first rep \(Fmt.delta(change)) m/s over \(span)",
                           detail: "Same weight, more bar speed — your strength is going up.")
        }
        return Verdict(kind: .slower,
                       title: "Slowing at \(w): first rep \(Fmt.delta(change)) m/s over \(span)",
                       detail: "Often fatigue. Check sleep and recovery, or take a lighter week.")
    }

    // MARK: Charts

    private static func xDomain(_ days: [LoadDay]) -> ClosedRange<Date> {
        let cal = Calendar.current
        let lo = days.first?.day ?? .now
        let hi = days.last?.day ?? .now
        let a = cal.date(byAdding: .day, value: -2, to: lo) ?? lo
        let b = cal.date(byAdding: .day, value: 2, to: hi) ?? hi
        return a...b
    }

    private func speedChart(_ days: [LoadDay], domain: ClosedRange<Date>) -> some View {
        let values = days.flatMap { [$0.firstRep, $0.best].compactMap { $0 } }
        let lo = (values.min() ?? 0) - 0.04
        let hi = (values.max() ?? 1) + 0.04
        let yDomain = (floor(lo * 20) / 20)...(ceil(hi * 20) / 20)

        return Chart {
            ForEach(days) { d in
                if let v = d.best {
                    LineMark(x: .value("Day", d.day, unit: .day), y: .value("MCV", v))
                        .foregroundStyle(by: .value("Metric", Self.bestRepLabel))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    PointMark(x: .value("Day", d.day, unit: .day), y: .value("MCV", v))
                        .foregroundStyle(by: .value("Metric", Self.bestRepLabel))
                        .symbolSize(22)
                }
                if let v = d.firstRep {
                    LineMark(x: .value("Day", d.day, unit: .day), y: .value("MCV", v))
                        .foregroundStyle(by: .value("Metric", Self.firstRepLabel))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    PointMark(x: .value("Day", d.day, unit: .day), y: .value("MCV", v))
                        .foregroundStyle(by: .value("Metric", Self.firstRepLabel))
                        .symbolSize(30)
                }
            }
        }
        .chartForegroundStyleScale([Self.firstRepLabel: Theme.accent, Self.bestRepLabel: Theme.accentSecondary.opacity(0.7)])
        .chartLegend(position: .top, alignment: .leading, spacing: 10)
        .chartXScale(domain: domain)
        .chartYScale(domain: yDomain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.12))
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.12))
                AxisValueLabel {
                    if let v = value.as(Double.self) { Text(String(format: "%.2f", v)) }
                }
            }
        }
    }

    private func repsChart(_ days: [LoadDay], domain: ClosedRange<Date>, repPR: Int) -> some View {
        let top = max(repPR, days.map(\.reps).max() ?? 1)
        return VStack(alignment: .leading, spacing: 6) {
            Text("REPS PER SET")
                .font(.eyebrow)
                .foregroundStyle(.secondary)
            Chart {
                ForEach(days) { d in
                    BarMark(x: .value("Day", d.day, unit: .day), y: .value("Reps", d.reps), width: .fixed(10))
                        .foregroundStyle(d.isManualOnly ? AnyShapeStyle(Color.secondary.opacity(0.35))
                                                        : AnyShapeStyle(Theme.accentGradient))
                        .clipShape(Capsule())
                        .annotation(position: .top, spacing: 2) {
                            Text(d.isManualOnly ? "" : "\(d.reps)")
                                .scaledSystemFont(size: 9, weight: .semibold, design: .rounded, relativeTo: .caption2)
                                .foregroundStyle(.secondary)
                        }
                }
                if repPR > 0 {
                    RuleMark(y: .value("PR", repPR))
                        .foregroundStyle(Theme.warning.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .annotation(position: .top, alignment: .leading, spacing: 1) {
                            Text("PR \(repPR)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Theme.warning)
                        }
                }
            }
            .chartXScale(domain: domain)
            .chartYScale(domain: 0...(Double(top) * 1.35))
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
        }
    }

    // MARK: Summary

    private func repPR(_ atLoad: [BenchSet]) -> Int {
        atLoad.map(\.reps).max() ?? 0
    }

    private func summary(atLoad: [BenchSet], inRange: [BenchSet], velocityDays: [LoadDay], load: Double) -> some View {
        let pr = repPR(atLoad)
        let prSet = atLoad.filter { $0.reps == pr }.last
        let trend = Self.firstRepChange(velocityDays)

        return HStack(alignment: .top, spacing: 12) {
            StatTile(title: "Rep PR",
                     value: pr > 0 ? "\(pr)" : "—",
                     unit: "reps",
                     caption: prSet.map { Fmt.shortDay($0.date) })
            StatTile(title: "First rep",
                     value: trend.map(Fmt.delta) ?? "—",
                     caption: velocityDays.first.map { "m/s since \(Fmt.shortDay($0.day))" },
                     tint: trend.map { $0 >= 0.005 ? Theme.accent : $0 <= -0.005 ? Theme.danger : .primary } ?? .primary)
            StatTile(title: "Sets",
                     value: "\(inRange.count)",
                     caption: range.phrase)
        }
    }

    // MARK: Aggregation

    private static func loadDays(_ sets: [BenchSet]) -> [LoadDay] {
        Analytics.days(sets).reversed().map { day in
            let velocity = day.sets.filter { !$0.isManualEntry && !$0.repMCVs.isEmpty }
            return LoadDay(day: day.day,
                           firstRep: velocity.first?.firstRepMCV,
                           best: velocity.compactMap(\.bestMCV).max(),
                           reps: day.sets.map(\.reps).max() ?? 0,
                           isManualOnly: velocity.isEmpty)
        }
    }
}
