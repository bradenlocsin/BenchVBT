import Charts
import SwiftUI
import VBTCore

/// Top of Today: start a set on the watch from the phone, or — while one is running —
/// a live mirror of it.
struct DashboardStartCard: View {
    @Environment(PhoneSync.self) private var sync
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(PhoneSettingsKeys.threshold) private var threshold: Double = 20
    @AppStorage(NextSetStore.exerciseKey) private var exerciseRaw = Exercise.benchPress.rawValue
    /// Remembered per lift (see `NextSetStore`).
    @State private var weight: Double = NextSetStore.weight(for: NextSetStore.exercise)

    private var exercise: Exercise { Exercise(stored: exerciseRaw) }

    var body: some View {
        Group {
            if let live = sync.live ?? DashboardStartCard.demoLive {
                DashboardLiveCard(live: live, isEnding: sync.isEnding, endError: sync.endError) { sync.endSetOnWatch() }
                    .transition(.asymmetric(insertion: .scale(scale: 0.96).combined(with: .opacity), removal: .opacity))
            } else {
                startCard
                    .transition(.opacity)
            }
        }
        .animation(.snappy, value: sync.live?.phase)
        .onAppear { sync.pingWatch() }
        // The lock-screen buttons may have changed the weight while the app was in the background.
        .onChange(of: scenePhase) { _, phase in if phase == .active { sync.pingWatch(); loadWeight() } }
        .onChange(of: exerciseRaw) { _, _ in loadWeight(); LockScreenActivity.shared.nextSetChanged() }
        .onAppear(perform: loadWeight)
    }

    // MARK: Start

    private func setWeight(_ w: Double) {
        weight = w
        NextSetStore.setWeight(w, for: exercise)
        LockScreenActivity.shared.nextSetChanged()
    }

    private func loadWeight() {
        weight = NextSetStore.weight(for: exercise)
    }

    private var startCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                AdaptiveStack(verticalSpacing: 6) {
                    Label("NEXT SET", systemImage: "applewatch")
                        .font(.eyebrow)
                        .foregroundStyle(Theme.accent)
                    Menu {
                        Picker("Lift", selection: liftSelection) {
                            ForEach(Exercise.pickerCases) { e in
                                Text(e.isBeta ? "\(e.name) (beta)" : e.name).tag(e.rawValue)
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(exercise.pickerLift.name)
                            Image(systemName: "chevron.up.chevron.down").font(.caption2)
                        }
                        .font(.caption.weight(.semibold))
                    }
                    .tint(.primary)
                    Spacer(minLength: dynamicTypeSize.isAccessibilitySize ? 0 : nil)
                    Text(exercise.hasVelocityTargetBuzz ? "Target −\(Int(threshold))%" : "Speed only")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                if exercise.pickerLift.oneArmVariant != nil {
                    Picker("Arms", selection: oneArmSelection) {
                        Text("Both arms").tag(false)
                        Text("One arm").tag(true)
                    }
                    .pickerStyle(.segmented)
                }

                HStack(spacing: 16) {
                    stepper("minus") { setWeight(max(exercise.minWeightLb, weight - 5)) }
                    Spacer(minLength: 0)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(Fmt.weight(weight))
                            .heroNumberFont()
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.4)
                            .contentTransition(.numericText())
                            .animation(.snappy(duration: 0.2), value: weight)
                        Text("lb").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .layoutPriority(1)
                    Spacer(minLength: 0)
                    stepper("plus") { setWeight(min(995, weight + 5)) }
                }

                Button {
                    Task { await sync.startOnWatch(exercise: exercise, weightLb: weight, thresholdPercent: threshold) }
                } label: {
                    HStack(spacing: 10) {
                        if sync.isStarting {
                            ProgressView().tint(.white)
                            Text("Opening on watch…")
                        } else {
                            Image(systemName: "play.fill")
                            Text("Start on Apple Watch")
                        }
                    }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: Theme.innerCornerRadius, style: .continuous))
                    .opacity(canStart ? 1 : 0.45)
                }
                .buttonStyle(DashboardCardButtonStyle())
                .disabled(!canStart || sync.isStarting)

                if let error = sync.startError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.warning)
                } else if !sync.isPaired {
                    Text("Pair an Apple Watch with BenchVBT installed to start sets from here.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Opens BenchVBT on your watch and starts recording. Unrack, hold still, press.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// The lift picker lists two-arm lifts only; re-picking the same lift keeps the arms choice.
    private var liftSelection: Binding<String> {
        Binding(get: { exercise.pickerLift.rawValue }, set: { raw in
            let picked = Exercise(stored: raw)
            if picked != exercise.pickerLift { exerciseRaw = picked.rawValue }
        })
    }

    /// One-arm sets are their own lift (see `Exercise.curlOneArm`), so the 1RM and PRs don't
    /// mix them with two-arm sets. The weight is remembered for each.
    private var oneArmSelection: Binding<Bool> {
        Binding(get: { exercise.isOneArm }, set: { exerciseRaw = exercise.withOneArm($0).rawValue })
    }

    private var canStart: Bool { sync.isPaired || DemoData.isRequested }

    private func stepper(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3.weight(.bold))
                .frame(width: 46, height: 46)
                .background(Theme.accent.opacity(0.14), in: Circle())
                .foregroundStyle(Theme.accent)
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .sensoryFeedback(.selection, trigger: weight)
        .accessibilityLabel(symbol == "plus" ? "Add 5 pounds" : "Remove 5 pounds")
    }

    /// `-demoLive` shows the live card with sample data (screenshots only).
    static var demoLive: LiveSetState? {
        guard ProcessInfo.processInfo.arguments.contains("-demoLive") else { return nil }
        let reps = [0.41, 0.43, 0.39, 0.36, 0.33]
        return LiveSetState(phase: .running, weightLb: 225, repCount: reps.count, lastMCV: reps.last, bestMCV: 0.43,
                            dropPercent: 23, thresholdPercent: 20, rackIt: true, repMCVs: reps,
                            startedAt: .now.addingTimeInterval(-24))
    }
}

/// Live mirror of the set running on the watch.
struct DashboardLiveCard: View {
    let live: LiveSetState
    var isEnding = false
    var endError: String?
    let onEnd: () -> Void
    @State private var pulse = false

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(live.rackIt ? Theme.danger : Theme.accent)
                            .frame(width: 8, height: 8)
                            .scaleEffect(pulse ? 1.35 : 0.85)
                            .opacity(pulse ? 1 : 0.6)
                        Text(live.phase == .starting ? "STARTING ON WATCH" : "LIVE ON APPLE WATCH")
                            .font(.eyebrow)
                            .foregroundStyle(live.rackIt ? Theme.danger : Theme.accent)
                    }
                    Spacer()
                    if let start = live.startedAt {
                        Text(start, style: .timer)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(live.repCount)")
                            .scaledSystemFont(size: 72, weight: .heavy, design: .rounded, relativeTo: .largeTitle)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .animation(.snappy, value: live.repCount)
                        Text("\(live.repCount == 1 ? "rep" : "reps") · \(Fmt.weight(live.weightLb)) lb · \((live.exercise ?? .benchPress).shortName)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(Fmt.mcv(live.lastMCV))
                                .font(.statNumber)
                                .monospacedDigit()
                                .foregroundStyle(live.lastMCV.map { VelocityZone(mcv: $0).color } ?? .secondary)
                            Text("m/s").font(.statUnit).foregroundStyle(.secondary)
                        }
                        if let drop = live.dropPercent {
                            Text("−\(Int(drop.rounded()))% vs best")
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(velocityLossColor(drop, threshold: live.thresholdPercent))
                        } else {
                            Text("waiting for first rep").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                if !live.repMCVs.isEmpty {
                    Chart {
                        ForEach(Array(live.repMCVs.enumerated()), id: \.offset) { i, v in
                            BarMark(x: .value("Rep", "\(i + 1)"), y: .value("MCV", v), width: .ratio(0.62))
                                .foregroundStyle(VelocityZone(mcv: v).color.gradient)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        if let best = live.bestMCV {
                            RuleMark(y: .value("Target", best * (1 - live.thresholdPercent / 100)))
                                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                                .foregroundStyle(Theme.danger)
                        }
                    }
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .frame(height: 70)
                    .animation(.snappy, value: live.repMCVs)
                }

                if live.rackIt {
                    Label("TARGET HIT", systemImage: "flag.checkered")
                        .font(.headline.weight(.black))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Theme.danger, in: RoundedRectangle(cornerRadius: Theme.innerCornerRadius, style: .continuous))
                        .transition(.scale.combined(with: .opacity))
                }

                Button(role: .destructive, action: onEnd) {
                    HStack(spacing: 8) {
                        if isEnding { ProgressView().tint(Theme.danger) }
                        Text(isEnding ? "Ending…" : "End Set")
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Theme.danger.opacity(0.14), in: RoundedRectangle(cornerRadius: Theme.innerCornerRadius, style: .continuous))
                    .foregroundStyle(Theme.danger)
                }
                .buttonStyle(DashboardCardButtonStyle())
                .disabled(isEnding)

                if let endError {
                    Label(endError, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.warning)
                }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .strokeBorder(live.rackIt ? Theme.danger.opacity(0.6) : Theme.accent.opacity(0.35), lineWidth: 1.5)
        )
        .animation(.snappy, value: live.rackIt)
        .sensoryFeedback(.warning, trigger: live.rackIt) { old, new in !old && new }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}
