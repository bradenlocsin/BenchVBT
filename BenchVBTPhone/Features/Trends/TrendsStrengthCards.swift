import Charts
import SwiftUI
import VBTCore

// MARK: - Hero

/// Estimated 1RM from the load–velocity profile, with change vs. four weeks ago.
struct TrendsStrengthHeroCard: View {
    let model: TrendsStrengthModel
    let epleyBest: Double?
    let mvt: Double

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("ESTIMATED 1RM")
                        .font(.eyebrow)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let delta {
                        Pill(text: "\(TrendsFormat.signedInt(delta)) lb vs 4 wks ago",
                             color: deltaColor(delta),
                             systemImage: delta >= 0.5 ? "arrow.up.right" : delta <= -0.5 ? "arrow.down.right" : "equal")
                    }
                }

                if let estimate = model.estimate {
                    estimateBody(estimate)
                } else {
                    notEnoughData
                }
            }
        }
    }

    private var delta: Double? {
        guard let now = model.estimate, let then = model.previousEstimate else { return nil }
        return now - then
    }

    private func deltaColor(_ d: Double) -> Color {
        d >= 0.5 ? Theme.accent : d <= -0.5 ? Theme.danger : .secondary
    }

    private func estimateBody(_ estimate: Double) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(Fmt.weight(estimate.rounded()))
                        .font(.heroNumber)
                        .foregroundStyle(Theme.accentGradient)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("lb")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Text(caption)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            HStack(alignment: .top, spacing: 12) {
                StatTile(title: "Epley best",
                         value: epleyBest.map { Fmt.weight($0.rounded()) } ?? "—",
                         unit: "lb",
                         caption: "from weight × reps")
                StatTile(title: "Profile fit",
                         value: model.profile.map { String(format: "%.2f", $0.r2) } ?? "—",
                         unit: "r²",
                         caption: fitCaption,
                         tint: (model.profile?.r2 ?? 1) < 0.6 ? Theme.warning : .primary)
            }
        }
    }

    private var caption: String {
        let window = model.windowDays.map { "last \($0 / 7) weeks" } ?? "all your sets"
        return "From your load–velocity profile at \(Fmt.mcv(mvt)) m/s · \(window)"
    }

    private var fitCaption: String {
        guard let p = model.profile else { return "" }
        if p.r2 < 0.6 { return "Noisy — add more weights" }
        return "\(p.pointCount) velocity sets"
    }

    private var notEnoughData: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "scalemass")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Theme.accentGradient)
                .frame(width: 44, height: 44)
                .background(Theme.accent.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 6) {
                Text("Not enough velocity data yet")
                    .font(.headline)
                Text("BenchVBT estimates your 1RM from how bar speed falls as weight rises. Log velocity sets at two or more different weights — a light, medium and heavy set is ideal.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let epleyBest {
                    Text("Best Epley estimate so far: **\(Fmt.weight(epleyBest.rounded())) lb**")
                        .font(.subheadline)
                        .padding(.top, 2)
                }
            }
        }
    }
}

// MARK: - Load–velocity chart

struct TrendsProfileChartCard: View {
    let profile: LoadVelocityProfile
    let points: [TrendsLVPoint]
    let mvt: Double

    private var e1rm: Double { profile.estimatedOneRepMax(mvt: mvt) }
    private var lo: Double { min(profile.weightRange.lowerBound, points.map(\.weight).min() ?? .infinity) }
    private var hi: Double { profile.weightRange.upperBound }

    private var xDomain: ClosedRange<Double> {
        let lower = (floor((lo - 10) / 25) * 25)
        let upper = ceil((e1rm + 12) / 25) * 25
        return max(0, lower)...upper
    }

    private var yDomain: ClosedRange<Double> {
        let top = max(points.map(\.mcv).max() ?? 0, profile.velocity(atLoad: xDomain.lowerBound))
        return 0...(ceil(top * 10 + 0.5) / 10)
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                TrendsCardHeader(title: "Load–velocity profile",
                                 subtitle: "Bar speed falls as weight rises. Where the line meets your MVT is your estimated max.",
                                 systemImage: "chart.dots.scatter")
                chart
                    .frame(height: 230)
                legend
            }
        }
    }

    private var chart: some View {
        Chart {
            ForEach(points) { p in
                PointMark(x: .value("Weight", p.weight), y: .value("MCV", p.mcv))
                    .foregroundStyle(VelocityZone(mcv: p.mcv).color.opacity(0.85))
                    .symbolSize(42)
            }

            // Fit over the lifted range…
            LineMark(x: .value("Weight", lo), y: .value("MCV", profile.velocity(atLoad: lo)), series: .value("Line", "Fit"))
                .foregroundStyle(Color.primary.opacity(0.75))
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            LineMark(x: .value("Weight", hi), y: .value("MCV", profile.velocity(atLoad: hi)), series: .value("Line", "Fit"))
                .foregroundStyle(Color.primary.opacity(0.75))
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))

            // …projected out to the MVT.
            LineMark(x: .value("Weight", hi), y: .value("MCV", profile.velocity(atLoad: hi)), series: .value("Line", "Projection"))
                .foregroundStyle(Color.primary.opacity(0.45))
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 5]))
            LineMark(x: .value("Weight", e1rm), y: .value("MCV", mvt), series: .value("Line", "Projection"))
                .foregroundStyle(Color.primary.opacity(0.45))
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 5]))

            RuleMark(y: .value("MVT", mvt))
                .foregroundStyle(Theme.danger.opacity(0.6))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .annotation(position: .top, alignment: .leading, spacing: 3) {
                    Text("MVT \(Fmt.mcv(mvt))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.danger)
                }

            PointMark(x: .value("Weight", e1rm), y: .value("MCV", mvt))
                .symbol {
                    Circle()
                        .fill(Theme.accentGradient)
                        .frame(width: 13, height: 13)
                        .overlay(Circle().stroke(Theme.card, lineWidth: 2.5))
                }
                .annotation(position: .bottom, alignment: .trailing, spacing: 6) {
                    Text("≈ \(Fmt.weight(e1rm.rounded())) lb")
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Theme.cardInset, in: Capsule())
                }
        }
        .chartXScale(domain: xDomain)
        .chartYScale(domain: yDomain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                AxisValueLabel()
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                AxisValueLabel {
                    if let v = value.as(Double.self) { Text(String(format: "%.1f", v)) }
                }
            }
        }
        .chartXAxisLabel("Weight (lb)", alignment: .trailing)
        .chartYAxisLabel("m/s", position: .topLeading)
    }

    private var legend: some View {
        HStack(spacing: 14) {
            HStack(spacing: 4) {
                ForEach(VelocityZone.allCases) { z in
                    Circle().fill(z.color).frame(width: 6, height: 6)
                }
                Text("Best rep per set")
            }
            HStack(spacing: 5) {
                Capsule().fill(Color.primary.opacity(0.7)).frame(width: 14, height: 2)
                Text("Fit")
            }
            Spacer()
            Text("r² \(String(format: "%.2f", profile.r2))")
                .monospacedDigit()
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }
}
