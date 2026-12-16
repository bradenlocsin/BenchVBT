import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct BenchVBTLockScreenBundle: WidgetBundle {
    var body: some Widget {
        WorkoutLiveActivity()
    }
}

/// Colours from the app's Theme (the extension doesn't link the app's design files).
private enum Palette {
    static let accent = Color(red: 0.18, green: 0.86, blue: 0.62)
    static let accentSecondary = Color(red: 0.10, green: 0.62, blue: 0.95)
    static let warning = Color(red: 1.00, green: 0.72, blue: 0.20)
    static let gradient = LinearGradient(colors: [accent, accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing)
}

private typealias State = WorkoutActivityAttributes.ContentState

struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            LockScreenView(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(Color.black.opacity(0.55))
                .activitySystemActionForegroundColor(Palette.accent)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.liftShortName.uppercased()).font(.caption2.weight(.semibold).width(.expanded)).foregroundStyle(Palette.accent)
                        Text("\(ActivityFmt.weight(s.weightLb)) lb").font(.headline.monospacedDigit())
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if s.phase == .resting, let since = s.restSince {
                        RestTimer(since: since, until: s.restUntil).font(.title2.weight(.bold).monospacedDigit())
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text("\(s.repCount)").font(.title.weight(.bold)).contentTransition(.numericText())
                            Text("reps").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if s.phase == .resting { NextSetControls(state: s) } else { RunningFooter(state: s) }
                }
            } compactLeading: {
                Image(systemName: s.phase == .resting ? "timer" : "dumbbell.fill").foregroundStyle(Palette.accent)
            } compactTrailing: {
                if s.phase == .resting, let since = s.restSince {
                    RestTimer(since: since, until: s.restUntil).frame(maxWidth: 44).monospacedDigit()
                } else {
                    Text("\(s.repCount)").monospacedDigit().contentTransition(.numericText())
                }
            } minimal: {
                if s.phase == .resting {
                    Image(systemName: "timer").foregroundStyle(Palette.accent)
                } else {
                    Text("\(s.repCount)").monospacedDigit().foregroundStyle(Palette.accent)
                }
            }
            .keylineTint(Palette.accent)
        }
    }
}

// MARK: - Lock screen

private struct LockScreenView: View {
    let state: State
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            switch state.phase {
            case .starting: starting
            case .running: running
            case .resting: resting
            }
        }
        .padding(14)
        .opacity(isStale ? 0.6 : 1)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "dumbbell.fill").font(.caption2)
            Text(state.liftShortName.uppercased())
            if state.phase != .resting {
                Text("·").foregroundStyle(.secondary)
                Text("\(ActivityFmt.weight(state.weightLb)) LB").foregroundStyle(.white)
            }
            Spacer()
            phaseBadge
        }
        .font(.caption2.weight(.semibold).width(.expanded))
        .foregroundStyle(Palette.accent)
    }

    @ViewBuilder private var phaseBadge: some View {
        switch state.phase {
        case .starting:
            Text("STARTING").foregroundStyle(.secondary)
        case .running:
            HStack(spacing: 4) {
                Circle().fill(state.targetHit ? Palette.warning : Palette.accent).frame(width: 6, height: 6)
                Text(state.targetRep.map { "TARGET · REP \($0)" } ?? (state.targetHit ? "TARGET REACHED" : "SET LIVE"))
            }
            .foregroundStyle(state.targetHit ? Palette.warning : Palette.accent)
        case .resting:
            if let since = state.restSince {
                HStack(spacing: 4) {
                    Text("REST")
                    RestTimer(since: since, until: state.restUntil).foregroundStyle(.white).frame(maxWidth: 52, alignment: .trailing)
                }
            }
        }
    }

    private var starting: some View {
        HStack {
            Text("Opening on Apple Watch…").font(.headline)
            Spacer()
            Button(intent: DismissActivityIntent()) { Image(systemName: "xmark") }
                .accessibilityLabel("Dismiss Repvel card")
                .accessibilityHint("Your watch workout will continue.")
                .buttonStyle(.bordered).tint(.secondary)
        }
    }

    // A set in progress: reps and speed, big enough to read at arm's length on a bench.
    private var running: some View {
        VStack(spacing: 10) {
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(state.repCount)")
                        .font(.system(size: 46, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(state.repCount == 1 ? "rep" : "reps").font(.caption).foregroundStyle(.secondary)
                }
                RepBars(mcvs: state.repMCVs, targetIndex: state.targetRep.map { $0 - 1 - (state.repCount - state.repMCVs.count) })
                    .frame(maxWidth: .infinity, maxHeight: 44)
                VStack(alignment: .trailing, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(ActivityFmt.mcv(state.lastMCV)).font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                        Text("m/s").font(.caption2).foregroundStyle(.secondary)
                    }
                    Text(dropLine).font(.caption.weight(.semibold)).foregroundStyle(dropColor)
                }
            }
            RunningFooter(state: state)
        }
    }

    private var dropLine: String {
        guard let d = state.dropPercent else { return "first rep" }
        return state.hasTarget ? "\(ActivityFmt.drop(d)) of −\(Int(state.thresholdPercent))%" : "\(ActivityFmt.drop(d)) speed"
    }

    private var dropColor: Color {
        state.hasTarget && state.targetHit ? Palette.warning : .secondary
    }

    // Between sets: what you just did, and one-tap controls for the next one.
    private var resting: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let reps = state.lastSetReps {
                HStack(spacing: 14) {
                    stat("\(reps)", "reps")
                    stat(ActivityFmt.mcv(state.lastSetBestMCV), "best m/s")
                    stat(ActivityFmt.drop(state.lastSetDropPercent), "drop")
                    if let w = state.lastSetWeightLb { stat(ActivityFmt.weight(w), "lb") }
                }
            } else {
                Text("Ready for your next set").font(.subheadline).foregroundStyle(.secondary)
            }
            NextSetControls(state: state)
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value).font(.system(.headline, design: .rounded)).monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

private struct RunningFooter: View {
    let state: State

    var body: some View {
        Button(intent: EndSetIntent(id: state.setID, start: state.setStart)) {
            HStack(spacing: 6) {
                Image(systemName: state.isEnding ? "hourglass" : "stop.fill")
                Text(state.isEnding ? "Ending…" : "End Set")
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(Palette.accent)
        .foregroundStyle(.black)
        .disabled(state.isEnding)
    }
}

/// −5 / weight / +5, Start, and Dismiss.
private struct NextSetControls: View {
    let state: State

    var body: some View {
        HStack(spacing: 8) {
            Button(intent: AdjustNextWeightIntent(deltaLb: -5)) { Image(systemName: "minus").frame(width: 18, height: 18) }
                .buttonStyle(.bordered).tint(.white)
            VStack(spacing: 0) {
                Text(ActivityFmt.weight(state.weightLb)).font(.system(.title3, design: .rounded, weight: .bold)).monospacedDigit()
                    .contentTransition(.numericText())
                Text("NEXT · LB").font(.system(size: 8, weight: .semibold).width(.expanded)).foregroundStyle(.secondary)
            }
            .frame(minWidth: 54)
            Button(intent: AdjustNextWeightIntent(deltaLb: 5)) { Image(systemName: "plus").frame(width: 18, height: 18) }
                .buttonStyle(.bordered).tint(.white)
            Button(intent: StartNextSetIntent()) {
                HStack(spacing: 5) {
                    Image(systemName: "play.fill")
                    Text("Start")
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Palette.accent)
            .foregroundStyle(.black)
            Button(intent: DismissActivityIntent()) { Image(systemName: "xmark").frame(width: 14, height: 18) }
                .buttonStyle(.bordered).tint(.secondary)
                .accessibilityLabel("Dismiss Repvel card")
                .accessibilityHint("Your watch workout will continue.")
        }
    }
}

/// Counts up from the end of the last set. Drawn by the system, so it ticks without updates.
/// Bound the timer even when the phone is suspended and the watch is out of range.
private struct RestTimer: View {
    let since: Date
    let until: Date?
    var body: some View {
        if let until, until > since {
            Text(timerInterval: since...until, countsDown: false)
                .multilineTextAlignment(.trailing)
        } else {
            Text("Rest")
        }
    }
}

/// One bar per rep, height = speed; the newest is brightest.
private struct RepBars: View {
    let mcvs: [Double]
    let targetIndex: Int?

    var body: some View {
        GeometryReader { geo in
            // Scaled from just under the slowest rep, so a 15% drop is visible.
            let top = max(mcvs.max() ?? 1, 0.01)
            let floor = (mcvs.min() ?? 0) * 0.7
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(mcvs.enumerated()), id: \.offset) { i, v in
                    let best = i == mcvs.firstIndex(of: top)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(i == targetIndex ? Palette.warning : best ? Palette.accent : Palette.accentSecondary.opacity(0.75))
                        .frame(height: max(4, geo.size.height * (v - floor) / max(top - floor, 0.01)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }
}
