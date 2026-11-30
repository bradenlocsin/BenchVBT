import SwiftUI
import VBTCore

// MARK: - Hero

/// The most recent session: best rep velocity, zone, top set and totals.
struct DashboardHeroCard: View {
    let session: WorkoutDay
    /// Best estimated 1RM for the top set's lift, from this session.
    var estimate: E1RMEstimate? = nil
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Accessibility text sizes stack the card's side-by-side halves.
    private var large: Bool { dynamicTypeSize.isAccessibilitySize }

    private var isToday: Bool { Calendar.current.isDateInToday(session.day) }

    /// "Fastest rep · 135 lb" — the load gives the number context.
    private var fastestLabel: String {
        guard let best = session.bestMCV,
              let set = session.sets.first(where: { $0.bestMCV == best }) else { return "Fastest rep" }
        return "Fastest rep · \(Fmt.weight(set.weightLb)) lb"
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                AdaptiveStack(verticalSpacing: 4) {
                    Label(isToday ? "TODAY'S SESSION" : "LAST SESSION · \(Fmt.relativeDay(session.day).uppercased())",
                          systemImage: isToday ? "flame.fill" : "clock.arrow.circlepath")
                        .font(.eyebrow)
                        .foregroundStyle(isToday ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(.secondary))
                    Spacer()
                    if let start = session.sets.first?.date {
                        Text(SetFormat.time(start))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                AdaptiveStack(alignment: .bottom, verticalSpacing: 16) {
                    if let best = session.bestMCV {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(fastestLabel)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(Fmt.mcv(best))
                                    .heroNumberFont()
                                    .foregroundStyle(Theme.accentGradient)
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                                Text("m/s")
                                    .font(.system(.title3, design: .rounded, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            let zone = VelocityZone(mcv: best)
                            Pill(text: zone.name, color: zone.color, systemImage: "bolt.fill")
                                .lineLimit(1)
                                .fixedSize()
                        }
                        // The headline speed keeps its width; the top-set caption wraps instead.
                        .layoutPriority(1)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Logged manually")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                            Text(session.topSet.map(SetFormat.load) ?? "—")
                                .heroNumberFont()
                                .monospacedDigit()
                            Pill(text: "No velocity data", color: .secondary, systemImage: "pencil")
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    }
                    Spacer(minLength: large ? 0 : 12)
                    if let top = session.topSet {
                        VStack(alignment: large ? .leading : .trailing, spacing: 4) {
                            Text("TOP SET").font(.eyebrow).foregroundStyle(.secondary)
                            Text(SetFormat.load(top))
                                .font(.system(.title2, design: .rounded, weight: .bold))
                                .monospacedDigit()
                            if let estimate {
                                // Labelled per set so it doesn't read as a contradiction of the
                                // lift-wide "Likely …" range on Trends. The number gets its own
                                // line so a range never breaks across lines.
                                VStack(alignment: large ? .leading : .trailing, spacing: 0) {
                                    Text("This set: est. 1RM")
                                    Text(estimate.isLowerBound ? "\(E1RMFormat.value(estimate)) lb"
                                                               : "\(E1RMFormat.range(estimate)) lb")
                                        .monospacedDigit()
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .accessibilityElement(children: .combine)
                            }
                        }
                        .padding(.bottom, 4)
                    }
                }

                Divider()

                AdaptiveStack(spacing: 12) {
                    StatTile(title: "Sets", value: "\(session.sets.count)")
                    StatTile(title: "Reps", value: "\(session.totalReps)")
                    StatTile(title: "Volume", value: SetFormat.compactVolume(session.volumeLb), unit: "lb")
                }
            }
        }
    }
}

// MARK: - Latest set

/// Rep-by-rep bars for the most recent velocity set. Tapping opens the detail.
struct DashboardLatestSetCard: View {
    let set: BenchSet
    let threshold: Double
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var large: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        let m = SetVelocityMetrics(set: set, fallbackThreshold: threshold)
        Card {
            VStack(alignment: .leading, spacing: 14) {
                AdaptiveStack(alignment: .top, verticalSpacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("LATEST SET").font(.eyebrow).foregroundStyle(.secondary)
                        Text(SetFormat.load(set))
                            .font(.system(.title2, design: .rounded, weight: .bold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: large ? 0 : nil)
                    if let loss = m.velocityLoss {
                        VStack(alignment: large ? .leading : .trailing, spacing: 4) {
                            Text("VELOCITY LOSS").font(.eyebrow).foregroundStyle(.secondary)
                            Text(Fmt.percent(loss))
                                .font(.statNumber)
                                .foregroundStyle(velocityLossColor(loss, threshold: m.threshold))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                            Text(m.crossedThreshold ? "Hit your \(Fmt.percent(m.threshold)) target" : "Target \(Fmt.percent(m.threshold))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                SetRepChart(mcvs: m.mcvs, rackLine: m.rackLine, height: 150)
                    .id(set.uuid)

                AdaptiveStack(verticalSpacing: 8) {
                    if let rack = m.rackLine {
                        SetRackLineLegend(rackLine: rack, threshold: m.threshold)
                    }
                    Spacer(minLength: large ? 0 : nil)
                    HStack(spacing: 3) {
                        Text("Details")
                        Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                }
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
    }

    private var subtitle: String {
        let day = Calendar.current.isDateInToday(set.date) ? SetFormat.time(set.date)
            : "\(Fmt.relativeDay(set.date)) · \(SetFormat.time(set.date))"
        let best = SetVelocityMetrics(set: set, fallbackThreshold: threshold).best
        return "\(set.exercise.shortName) · \(day) · best \(Fmt.mcv(best)) m/s"
    }
}

// MARK: - This week

/// Sessions / reps / volume this calendar week vs. the same point last week.
struct DashboardWeekCard: View {
    let sets: [BenchSet]

    private struct Totals {
        var sessions = 0, reps = 0
        var volume = 0.0
    }

    var body: some View {
        let (this, last, range) = totals()
        Card {
            VStack(alignment: .leading, spacing: 14) {
                AdaptiveStack(alignment: .firstTextBaseline, verticalSpacing: 2) {
                    Text("This week").font(.headline)
                    Spacer(minLength: 0)
                    Text(range).font(.caption).foregroundStyle(.secondary)
                }
                AdaptiveStack(spacing: 12) {
                    StatTile(title: "Sessions", value: "\(this.sessions)")
                    StatTile(title: "Reps", value: "\(this.reps)")
                    StatTile(title: "Volume", value: SetFormat.compactVolume(this.volume), unit: "lb")
                }
                comparison(this: this, last: last)
            }
        }
    }

    @ViewBuilder
    private func comparison(this: Totals, last: Totals) -> some View {
        HStack(spacing: 8) {
            if last.volume > 0 {
                let change = (this.volume - last.volume) / last.volume * 100
                let up = change >= 0
                Image(systemName: up ? "arrow.up.right" : "arrow.down.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(up ? Theme.accent : Color.secondary)
                    .frame(width: 22, height: 22)
                    .background((up ? Theme.accent : Color.secondary).opacity(0.15), in: Circle())
                Text("\(up ? "+" : "−")\(Fmt.percent(abs(change))) volume")
                    .fontWeight(.semibold)
                    .monospacedDigit()
                Text("vs this point last week")
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "sparkles")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.accent)
                Text(this.sessions > 0 ? "Nothing logged by now last week — nice start."
                                       : "No sessions yet this week.")
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .font(.footnote)
        .padding(10)
        .background(Theme.cardInset, in: RoundedRectangle(cornerRadius: Theme.innerCornerRadius, style: .continuous))
    }

    private func totals(now: Date = .now) -> (Totals, Totals, String) {
        let cal = Calendar.current
        guard let week = cal.dateInterval(of: .weekOfYear, for: now),
              let lastStart = cal.date(byAdding: .weekOfYear, value: -1, to: week.start) else {
            return (Totals(), Totals(), "")
        }
        let elapsed = now.timeIntervalSince(week.start)
        func sum(_ from: Date, _ to: Date) -> Totals {
            let s = sets.filter { $0.date >= from && $0.date <= to }
            return Totals(sessions: Set(s.map { cal.startOfDay(for: $0.date) }).count,
                          reps: s.reduce(0) { $0 + $1.reps },
                          volume: s.reduce(0) { $0 + $1.weightLb * Double($1.reps) })
        }
        let end = week.end.addingTimeInterval(-1)
        let range = "\(Fmt.shortDay(week.start)) – \(end.formatted(.dateTime.day()))"
        return (sum(week.start, now), sum(lastStart, lastStart.addingTimeInterval(elapsed)), range)
    }
}

// MARK: - Sync status

/// One subtle line saying where the data comes from.
struct DashboardSyncStatus: View {
    @Environment(PhoneSync.self) private var sync

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .foregroundStyle(tint)
                Text(text(now: context.date))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        if !sync.isPaired { return "applewatch.slash" }
        if !sync.isWatchAppInstalled { return "exclamationmark.applewatch" }
        return sync.isReachable ? "checkmark.applewatch" : "applewatch"
    }

    private var tint: Color {
        if sync.isPaired && sync.isWatchAppInstalled { return sync.isReachable ? Theme.accent : .secondary }
        return .secondary
    }

    private func text(now: Date) -> String {
        if !sync.isPaired { return "Apple Watch not paired" }
        if !sync.isWatchAppInstalled { return "Install BenchVBT on your Apple Watch" }
        guard let last = sync.lastReceived else { return "Waiting for the first set from Apple Watch" }
        let ago = now.timeIntervalSince(last) < 60 ? "just now"
            : last.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
        return "Synced from Apple Watch · \(ago)"
    }
}
