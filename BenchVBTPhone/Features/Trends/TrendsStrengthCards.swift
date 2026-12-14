import Charts
import SwiftUI
import VBTCore

// MARK: - Hero

/// Best estimated 1RM (reps + last-rep speed, blended with the load–velocity profile when it can
/// be trusted), with its range and change vs. four weeks ago.
struct TrendsStrengthHeroCard: View {
    let model: TrendsStrengthModel

    private var exercise: Exercise { model.exercise }

    var body: some View {
        ReportCard {
            VStack(alignment: .leading, spacing: 14) {
                AdaptiveStack(spacing: 6, verticalSpacing: 8) {
                    HStack(spacing: 6) {
                        Text("\(exercise.shortName.uppercased()) · EST. 1RM")
                            .font(.eyebrow)
                            .foregroundStyle(Theme.mist)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        if !exercise.hasPublishedMVT {
                            Pill(text: "Beta", color: Theme.warning)
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }
                    Spacer(minLength: 0)
                    if let delta = model.delta {
                        Pill(text: "\(TrendsFormat.signedInt(delta)) lb vs 4 wks ago",
                             color: deltaColor(delta),
                             systemImage: delta >= 0.5 ? "arrow.up.right" : delta <= -0.5 ? "arrow.down.right" : "equal")
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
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

    private func deltaColor(_ d: Double) -> Color {
        d >= 0.5 ? Theme.accent : d <= -0.5 ? Theme.accentSecondary : .secondary
    }

    private func estimateBody(_ estimate: E1RMEstimate) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(E1RMFormat.value(estimate))
                        .heroNumberFont()
                        .foregroundStyle(Theme.accentGradient)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .contentTransition(.numericText())
                    Text("lb")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.mist)
                }
                if !estimate.isLowerBound {
                    Text("Likely \(E1RMFormat.range(estimate)) lb")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
                Text(caption(estimate))
                    .font(.footnote)
                    .foregroundStyle(Theme.mist)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            AdaptiveStack(alignment: .top, spacing: 12, verticalSpacing: 14) {
                StatTile(title: "Reps + speed",
                         value: model.breakdown.reps.map(E1RMFormat.value) ?? "—",
                         unit: "lb",
                         caption: failureCaption)
                StatTile(title: "Load–velocity",
                         value: model.breakdown.profile.map(E1RMFormat.value) ?? "—",
                         unit: model.breakdown.profile == nil ? nil : "lb",
                         caption: profileCaption,
                         tint: model.breakdown.profile == nil ? .secondary : .primary)
            }

            Text(footnote)
                .font(.caption)
                .foregroundStyle(Theme.mist)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func caption(_ e: E1RMEstimate) -> String {
        let when = model.asOf.map { "as of \(Fmt.shortDay($0))" } ?? "last 2 weeks"
        return "\(E1RMFormat.basis(e)) · \(when)"
    }

    private var failureCaption: String {
        let f = model.breakdown.failure
        return f.isPersonal ? "Your failure speed \(Fmt.mcv(f.velocity))" : "Default \(Fmt.mcv(f.velocity)) m/s"
    }

    private var profileCaption: String {
        if !exercise.hasPublishedMVT { return "Not used for \(exercise.shortName.lowercased())s" }
        if let p = model.breakdown.fittedProfile { return "r² \(String(format: "%.2f", p.r2)) · \(p.pointCount) sets" }
        return "Need a heavier set"
    }

    private var footnote: String {
        let f = model.breakdown.failure
        var text = "Your estimate uses the sets you’ve logged."
        if !f.isPersonal {
            let left = FailureVelocity.setsNeeded - f.grinderSets
            if left > 0 {
                text += " Repvel needs at least \(left) more set\(left == 1 ? "" : "s") near failure to estimate your failure speed."
            } else {
                text += " Your recent sets still give an uncertain failure speed, so the estimate uses the default."
            }
        }
        if exercise.hasPublishedMVT && model.breakdown.profile == nil {
            text += " The load–velocity profile joins in once the last 2 weeks include a set at 75%+ of your max and a load at least 25% lighter."
        }
        return text
    }

    private var notEnoughData: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "scalemass")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 44, height: 44)
                .background(Theme.accent.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 6) {
                Text("Not enough data yet")
                    .font(.headline)
                Text("Repvel estimates your 1RM from your reps and how slow your last reps get. Sets that end near failure give the best estimate.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mist)
                    .fixedSize(horizontal: false, vertical: true)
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
                PointMark(x: .value("Weight", p.weight), y: .value("Rep speed", p.mcv))
                    .foregroundStyle(VelocityZone(mcv: p.mcv).color.opacity(0.85))
                    .symbolSize(42)
            }

            // Fit over the lifted range…
            LineMark(x: .value("Weight", lo), y: .value("Rep speed", profile.velocity(atLoad: lo)), series: .value("Line", "Fit"))
                .foregroundStyle(Color.primary.opacity(0.75))
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            LineMark(x: .value("Weight", hi), y: .value("Rep speed", profile.velocity(atLoad: hi)), series: .value("Line", "Fit"))
                .foregroundStyle(Color.primary.opacity(0.75))
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))

            // …projected out to the MVT.
            LineMark(x: .value("Weight", hi), y: .value("Rep speed", profile.velocity(atLoad: hi)), series: .value("Line", "Projection"))
                .foregroundStyle(Color.primary.opacity(0.45))
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 5]))
            LineMark(x: .value("Weight", e1rm), y: .value("Rep speed", mvt), series: .value("Line", "Projection"))
                .foregroundStyle(Color.primary.opacity(0.45))
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 5]))

            RuleMark(y: .value("MVT", mvt))
                .foregroundStyle(Theme.accentSecondary.opacity(0.6))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .annotation(position: .top, alignment: .leading, spacing: 3) {
                    Text("MVT \(Fmt.mcv(mvt))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.accentSecondary)
                }

            PointMark(x: .value("Weight", e1rm), y: .value("Rep speed", mvt))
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
