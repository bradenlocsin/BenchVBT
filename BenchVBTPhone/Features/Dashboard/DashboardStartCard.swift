import SwiftUI
import VBTCore

struct WeightEntrySheet: View {
    let exercise: Exercise
    @Binding var weight: Double
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("Weight", text: $text)
                            .keyboardType(.decimalPad).focused($focused)
                            .font(.statNumber).monospacedDigit()
                            .accessibilityLabel("Weight in pounds").accessibilityIdentifier("weight.input")
                        Text("lb").font(.headline).foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("\(exercise.name) · \(LiftLoad.label(exercise.minWeightLb))–995 lb, up to one decimal place.")
                }
            }
            .navigationTitle("Enter weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", role: .confirm) {
                        if let value = LiftLoad.parse(text, for: exercise) { weight = value; dismiss() }
                    }.disabled(LiftLoad.parse(text, for: exercise) == nil).accessibilityIdentifier("weight.done")
                }
            }
            .onAppear { text = LiftLoad.label(weight); focused = true }
        }
        .presentationDetents([.height(245), .large])
        .presentationDragIndicator(.visible)
    }
}

struct DashboardStartCard: View {
    let history: [BenchSet]
    var compact = false
    @Environment(PhoneSync.self) private var sync
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(PhoneSettingsKeys.threshold) private var threshold: Double = 20
    @AppStorage(NextSetStore.exerciseKey) private var exerciseRaw = Exercise.benchPress.rawValue
    @State private var weight = NextSetStore.weight(for: NextSetStore.exercise)
    @State private var entering = false
    @State private var setup = false

    private var exercise: Exercise { Exercise(stored: exerciseRaw) }
    private var previous: SetRecord? {
        TrainingComparison.previous(exercise: exercise, weight: weight, before: .now,
                                    history: history.filter { $0.exercise == exercise && $0.weightLb == weight }.map(\.record))
    }

    var body: some View {
        Card(padding: compact ? 14 : Theme.cardPadding) {
            VStack(alignment: .leading, spacing: compact ? 8 : 12) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        nextLabel.fixedSize()
                        liftMenu.fixedSize()
                        Spacer(minLength: 0)
                        targetLabel.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        AdaptiveStack(verticalSpacing: 4) {
                            nextLabel
                            Spacer(minLength: 0)
                            targetLabel
                        }
                        liftMenu
                    }
                }
                if exercise.pickerLift.oneArmVariant != nil {
                    Picker("Arms", selection: Binding(get: { exercise.isOneArm }, set: { exerciseRaw = exercise.withOneArm($0).rawValue })) {
                        Text("Both arms").tag(false)
                        Text("One arm").tag(true)
                    }.pickerStyle(.segmented)
                }
                HStack(spacing: 8) {
                    stepper("minus", value: max(exercise.minWeightLb, weight - 5))
                    Spacer(minLength: 0)
                    Button { entering = true } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(LiftLoad.label(weight))
                                .scaledSystemFont(size: compact ? 46 : 53, weight: .bold, design: .rounded, relativeTo: .largeTitle)
                                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText())
                            Text("lb").font(.headline).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Enter weight, \(LiftLoad.label(weight)) pounds")
                    .accessibilityIdentifier("next.weight")
                    .accessibilityHint("Tap to type a weight")
                    Spacer(minLength: 0)
                    stepper("plus", value: min(LiftLoad.maximum, weight + 5))
                }

                Button {
                    if DemoData.isRequested { setup = true }
                    else if !sync.ready { setup = true }
                    else { Task { await sync.startOnWatch(exercise: exercise, weightLb: weight, thresholdPercent: threshold) } }
                } label: {
                    if sync.isStarting {
                        HStack { ProgressView().tint(Theme.ink); Text("Opening on watch…") }
                    } else if DemoData.isRequested {
                        Label("Try a sample set", systemImage: "play.fill")
                    } else if !sync.isPaired {
                        Label("Pair Apple Watch", systemImage: "applewatch")
                    } else if !sync.isWatchAppInstalled {
                        Label("Install Repvel on watch", systemImage: "arrow.down.circle")
                    } else {
                        Label("Start on Apple Watch", systemImage: "play.fill")
                    }
                }
                .buttonStyle(PrimaryAction()).disabled(sync.isStarting).accessibilityIdentifier("next.action")
                if sync.ready || DemoData.isRequested {
                    Text(exercise.setupCue)
                        .font(.footnote).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity).multilineTextAlignment(.center)
                }
                if let previous {
                    Divider()
                    AdaptiveStack(verticalSpacing: 3) {
                        Text("Last time · \(previous.reps) reps")
                        Spacer(minLength: 0)
                        if let speed = previous.firstRepMCV {
                            Text("First rep \(Fmt.mcv(speed)) m/s").monospacedDigit()
                        }
                    }.font(.footnote.weight(.medium)).foregroundStyle(Theme.muted)
                }
                if let error = sync.startError {
                    Label(error, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(Theme.warning)
                }
            }
        }
        .sheet(isPresented: $entering) { WeightEntrySheet(exercise: exercise, weight: Binding(get: { weight }, set: setWeight)) }
        .sheet(isPresented: $setup) {
            if DemoData.isRequested { SampleWorkoutView() }
            else {
                NavigationStack {
                    ScrollView { WatchSetupStatus().padding() }
                        .screenBackground().navigationTitle("Watch setup")
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { setup = false } } }
                }
            }
        }
        .onChange(of: exerciseRaw) { _, _ in
            loadWeight()
            if !DemoData.isRequested { LockScreenActivity.shared.nextSetChanged() }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in if phase == .active { loadWeight() } }
        .sensoryFeedback(.selection, trigger: weight)
    }

    private var nextLabel: some View {
        Label("NEXT SET", systemImage: "applewatch")
            .font(.eyebrow).foregroundStyle(Theme.accent)
    }

    private var targetLabel: some View {
        Text(exercise.hasVelocityTargetBuzz ? "Target −\(Int(threshold))%" : "Speed only")
            .font(.caption.weight(.medium)).foregroundStyle(Theme.muted)
    }

    private var liftMenu: some View {
        Menu {
            Picker("Lift", selection: Binding(get: { exercise.pickerLift }, set: { chosen in
                if chosen != exercise.pickerLift { exerciseRaw = chosen.rawValue }
            })) {
                ForEach(Exercise.pickerCases) { e in Text(e.name + (e.isBeta ? " (beta)" : "")).tag(e) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(exercise.pickerLift.name).font(.subheadline.weight(.semibold))
                if exercise.isBeta { Text("BETA").font(.caption2.bold()).foregroundStyle(Theme.warning) }
                Image(systemName: "chevron.up.chevron.down").font(.caption2.bold())
            }
            .padding(.vertical, 5).contentShape(Rectangle())
        }.tint(.primary).accessibilityIdentifier("next.lift")
    }

    private func loadWeight() { weight = NextSetStore.weight(for: exercise) }
    private func setWeight(_ value: Double) {
        weight = value
        NextSetStore.setWeight(value, for: exercise)
        if !DemoData.isRequested { LockScreenActivity.shared.nextSetChanged() }
    }

    private func stepper(_ symbol: String, value: Double) -> some View {
        Button { setWeight(value) } label: {
            Image(systemName: symbol).font(.title3.bold())
                .foregroundStyle(Theme.accent)
                .frame(width: 46, height: 46).background(Theme.mint.opacity(0.14), in: Circle())
        }
        .disabled(value == weight).buttonRepeatBehavior(.enabled)
        .accessibilityLabel(symbol == "plus" ? "Add 5 pounds" : "Remove 5 pounds")
    }

    static var demoLive: LiveSetState? {
        guard DemoData.isRequested else { return nil }
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-demoLive") else { return nil }
        let speeds = args.contains("-target") ? DemoData.sampleSpeeds : [0.41, 0.43, 0.39, 0.36, 0.33]
        return DemoData.live(speeds: speeds, exercise: args.contains("-ohp") ? .overheadPress : .benchPress,
                             start: .now.addingTimeInterval(-24))
    }
}

struct DashboardLiveCard: View {
    let live: LiveSetState
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let lift = live.exercise ?? .benchPress
        let targetRep = live.targetRep
        ReportCard {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    Image(systemName: "waveform").foregroundStyle(Theme.mint)
                    ReportLabel(live.phase == .starting ? "Starting" : lift.name, color: Theme.mint)
                    Spacer(minLength: 0)
                    if let start = live.startedAt {
                        Text(start, style: .timer).font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .monospacedDigit().fixedSize().foregroundStyle(Theme.mist)
                    }
                }
                if typeSize.isAccessibilitySize, let targetRep { targetStatus(targetRep) }
                AdaptiveStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(live.repCount)")
                            .scaledSystemFont(size: 68, weight: .bold, design: .rounded, relativeTo: .largeTitle)
                            .contentTransition(.numericText()).monospacedDigit()
                        Text("\(live.repCount == 1 ? "rep" : "reps") · \(Fmt.weight(live.weightLb)) lb")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mist)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(Fmt.mcv(live.lastMCV))
                                .scaledSystemFont(size: 36, weight: .bold, design: .rounded, relativeTo: .title)
                                .foregroundStyle(Theme.mint).monospacedDigit()
                            Text("m/s").font(.statUnit).foregroundStyle(Theme.mist)
                        }.lineLimit(1).minimumScaleFactor(0.7)
                        Text("Last rep").font(.subheadline.weight(.medium)).foregroundStyle(Theme.mist)
                    }
                }
                if !live.repMCVs.isEmpty {
                    let line = lift.hasVelocityTargetBuzz ? live.bestMCV.map { $0 * (1 - live.thresholdPercent / 100) } : nil
                    SetRepChart(mcvs: live.repMCVs, rackLine: line, labelsAllBars: true, height: 144,
                                targetRep: targetRep, followLast: true)
                    if let targetRep, !typeSize.isAccessibilitySize {
                        targetStatus(targetRep)
                    } else if let line, targetRep == nil {
                        SetRackLineLegend(rackLine: line, threshold: live.thresholdPercent)
                    }
                    AdaptiveStack {
                        Text("Best \(Fmt.mcv(live.bestMCV)) m/s")
                        Spacer(minLength: 0)
                        Text("Speed loss \(Fmt.percent(live.dropPercent))")
                    }.font(.subheadline.monospacedDigit()).foregroundStyle(Theme.mist)
                    if lift.hasVelocityTargetBuzz, targetRep == nil {
                        TwoRepContext(speeds: live.repMCVs, threshold: live.thresholdPercent)
                    }
                } else {
                    Text(live.phase == .starting ? "Opening Repvel on your watch…" : lift.setupCue).foregroundStyle(Theme.mist)
                }
            }
        }
    }

    private func targetStatus(_ rep: Int) -> some View {
        Label("Target reached on rep \(rep)", systemImage: "flag.fill")
            .foregroundStyle(Theme.amber).font(.subheadline.bold())
    }
}
