import SwiftUI
import VBTCore

struct DashboardSessionCard: View {
    let session: WorkoutDay
    let estimate: (lift: Exercise, estimate: E1RMEstimate)?

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Text(Calendar.current.isDateInToday(session.day) ? "Today’s session" : "Session · \(Fmt.day(session.day))")
                    .font(.headline)
                AdaptiveStack(spacing: 10) {
                    StatTile(title: "Sets", value: "\(session.sets.filter { $0.reps > 0 }.count)")
                    StatTile(title: "Reps", value: "\(session.totalReps)")
                    StatTile(title: "Volume", value: SetFormat.compactVolume(session.volumeLb), unit: "lb")
                }
                if let top = session.topSet {
                    Divider()
                    LabeledContent("Top set", value: "\(top.exercise.shortName) · \(top.loadLabel)")
                        .font(.subheadline.weight(.medium))
                }
                if let estimate {
                    AdaptiveStack {
                        Text("\(estimate.lift.shortName) · Session est. 1RM")
                        Spacer(minLength: 0)
                        Text("\(E1RMFormat.value(estimate.estimate)) lb").bold().monospacedDigit()
                    }.font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct FirstRepComparison: View {
    let current: SetRecord
    let previous: SetRecord
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        AdaptiveStack(spacing: 10, verticalSpacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                Text("First rep at \(Fmt.weight(current.weightLb)) lb")
                    .font(.subheadline.weight(.semibold))
                Text("\(Fmt.day(previous.date)) · \(previous.reps) reps")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
            VStack(alignment: size.isAccessibilitySize ? .leading : .trailing, spacing: 4) {
                if let v = current.firstRepMCV, let old = previous.firstRepMCV, old > 0 {
                    let change = v - old
                    Text("\(Fmt.delta(change)) m/s")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(change >= 0 ? Theme.accent : Theme.accentSecondary)
                    Text("\(Fmt.mcv(old)) → \(Fmt.mcv(v)) m/s")
                        .font(.caption).foregroundStyle(Theme.muted)
                } else {
                    Text("First speed unavailable").font(.caption).foregroundStyle(Theme.muted)
                }
            }.monospacedDigit()
        }.accessibilityElement(children: .combine)
    }
}

/// A compact report on Today, with a taller chart and the actual cue metadata in History.
struct SetReport: View {
    let metrics: SetVelocityMetrics
    var detailed = false
    var previous: SetRecord? = nil
    var compact = false

    var body: some View {
        let r = metrics.record
        let event = r.targetEvent
        ReportCard(padding: compact ? 15 : 20) {
            VStack(alignment: .leading, spacing: detailed ? 15 : compact ? 7 : 12) {
                AdaptiveStack(verticalSpacing: 4) {
                    ReportLabel(r.exercise.name, color: Theme.mint)
                    Spacer(minLength: 0)
                    HStack(spacing: 5) {
                        let day = Calendar.current.isDateInToday(r.date) && !detailed ? "Last set" : Fmt.relativeDay(r.date)
                        Text("\(day) · \(SetFormat.time(r.date))")
                        if !detailed { Image(systemName: "chevron.right").font(.caption2.bold()) }
                    }.font(.caption.weight(.medium)).foregroundStyle(Theme.mist)
                }
                SetHeadline(weight: r.weightLb, reps: r.reps, size: detailed ? 50 : compact ? 39 : 44)
                if !r.outcomeSummary.isEmpty, r.missedReps == 0 || r.failedAttempts + r.spottedReps + r.correction.extra > 0 {
                    Text(r.outcomeSummary).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.amber)
                }
                if r.missedReps > 0 {
                    Text(r.completionSummary).font(.subheadline.weight(.medium))
                }
                if r.reps == 0 {
                    Text("No completed reps. This attempt stays in History and adds no volume, PR or strength estimate.")
                        .font(.footnote).foregroundStyle(Theme.mist)
                } else if r.isManualEntry {
                    Label(r.isTestedMax ? "Tested max" : "Logged by hand", systemImage: r.isTestedMax ? "trophy.fill" : "pencil")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mist)
                } else if r.missedReps > 0, detailed {
                    Text("The added reps have no measured speed or known position. First rep and final loss are unavailable.")
                        .font(.footnote).foregroundStyle(Theme.mist)
                }
                if r.mayHaveShortLastRep {
                    Label("Short last rep. Check the count.", systemImage: "ruler")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.amber)
                }
                if metrics.hasVelocity {
                    if detailed {
                        AdaptiveStack(verticalSpacing: 3) {
                            ReportLabel("Rep speed")
                            Spacer(minLength: 0)
                            Text("Mean concentric · m/s").font(.caption).foregroundStyle(Theme.mist)
                        }
                    }
                    SetRepChart(mcvs: metrics.mcvs, rackLine: metrics.rackLine, labelsAllBars: true,
                                height: detailed ? 165 : compact ? 110 : 126, targetRep: event.firstRep,
                                detectionNumbers: metrics.detectionNumbers)
                    if detailed {
                        AdaptiveStack(alignment: .top, spacing: 12) {
                            StatTile(title: "Best speed", value: Fmt.mcv(metrics.best), unit: "m/s", tint: Theme.mint)
                            StatTile(title: "Final loss", value: Fmt.percent(metrics.velocityLoss))
                        }
                        if let line = metrics.rackLine { SetRackLineLegend(rackLine: line, threshold: metrics.threshold) }
                    } else {
                        AdaptiveStack(alignment: .firstTextBaseline, spacing: 8, verticalSpacing: 4) {
                            Text("Best \(Fmt.mcv(metrics.best)) m/s")
                                .foregroundStyle(Theme.mint)
                            Spacer(minLength: 0)
                            if let loss = metrics.velocityLoss {
                                Text("Final loss \(Fmt.percent(loss))")
                            }
                        }.font(.system(.subheadline, design: .rounded, weight: .semibold)).monospacedDigit()
                    }
                }
                if let status = r.targetDescription {
                    Label(status, systemImage: metrics.crossedThreshold ? "flag.fill" : "scope")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(metrics.crossedThreshold ? Theme.amber : Theme.mist)
                    if event.firstRep == nil, r.edits == nil, r.spottedReps == 0 {
                        TwoRepContext(speeds: r.repMCVs, threshold: metrics.threshold)
                    }
                    if detailed {
                        if let requested = event.hapticRep {
                            Text("Watch buzz requested on detection \(requested).")
                                .font(.caption).foregroundStyle(Theme.mist)
                        } else if event.firstRep != nil && !event.isEstimate && r.measurement?.build != "sample" {
                            Text("No live target buzz was requested.").font(.caption).foregroundStyle(Theme.mist)
                        }
                    }
                }
                if detailed, r.edits != nil, metrics.hasVelocity {
                    Text(event.enabled
                         ? "Bars show completed detections. The target uses the original watch readings."
                         : "Bars use the original detection numbers for completed reps.")
                        .font(.caption).foregroundStyle(Theme.mist)
                }
                if let previous, metrics.hasVelocity {
                    Rectangle().fill(.white.opacity(0.15)).frame(height: 1)
                    FirstRepComparison(current: r, previous: previous)
                }
            }
            .contentShape(Rectangle())
        }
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
            let s = sets.filter { $0.reps > 0 && $0.date >= from && $0.date <= to }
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
        if !sync.isWatchAppInstalled { return "Install Repvel on your Apple Watch" }
        guard let last = sync.lastReceived else { return "Waiting for the first set from Apple Watch" }
        let ago = now.timeIntervalSince(last) < 60 ? "just now"
            : last.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
        return "Synced from Apple Watch · \(ago)"
    }
}
