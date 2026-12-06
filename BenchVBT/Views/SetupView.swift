import SwiftData
import SwiftUI
import VBTCore

struct SetupView: View {
    @Environment(SetSession.self) private var session
    @Environment(\.modelContext) private var context
    @AppStorage(SettingsKeys.exercise) private var exerciseRaw = Exercise.benchPress.rawValue
    @State private var weight: Double = 225
    @State private var pickingExercise = false
    @AppStorage(SettingsKeys.threshold) private var threshold: Double = 20
    @AppStorage(SettingsKeys.debugDump) private var debugDump = false
    @State private var crown: Double = 225
    /// The crown changes the weight, so the weight readout holds focus by default; the
    /// ScrollView around it then scrolls by touch only.
    @FocusState private var weightFocused: Bool
    @Namespace private var focusNamespace

    private var exercise: Exercise { Exercise(stored: exerciseRaw) }

    private var subtitle: String {
        let base = exercise.hasVelocityTargetBuzz ? "Target −\(Int(threshold))% speed" : "Speed only · no target buzz"
        return debugDump ? base + " · debug" : base
    }

    var body: some View {
        // Scrolls by touch: with the spotted button, End Workout and a status line this is
        // taller than a 40/41 mm screen. The crown stays on the weight (it holds focus).
        ScrollView {
            VStack(spacing: 4) {
                Button { pickingExercise = true } label: {
                    HStack(spacing: 3) {
                        Text(exercise.name.uppercased())
                        if exercise.isBeta { Text("BETA").foregroundStyle(.orange) }
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                    }
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Lift: \(exercise.name)\(exercise.isBeta ? ", beta" : "")")
                .accessibilityHint("Choose a different lift")
                if exercise.pickerLift.oneArmVariant != nil {
                    armsButton
                }
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(Int(weight))")
                        .font(.system(size: 52, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText())
                    Text("lb")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Weight")
                .accessibilityValue("\(Int(weight)) pounds")
                .accessibilityHint("Turn the Digital Crown, or swipe up or down, to change")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: crown = min(995, weight + 5)
                    case .decrement: crown = max(exercise.minWeightLb, weight - 5)
                    @unknown default: break
                    }
                }
                .focusable()
                .focused($weightFocused)
                .prefersDefaultFocus(in: focusNamespace)
                .digitalCrownRotation($crown, from: exercise.minWeightLb, through: 995, by: 5,
                                      sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Button {
                    Task { await session.start(exercise: exercise, weightLb: weight, thresholdPercent: threshold, recordDebug: debugDump) }
                } label: {
                    Label("Start Set", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .tint(.green)

                if let last = session.lastSaved, let at = session.lastSavedAt,
                   Date.now.timeIntervalSince(at) < 15 * 60 {
                    spottedButton(last)
                }

                if session.workout.isRunning {
                    Button("End Workout", role: .destructive) {
                        Task { await session.endWorkout() }
                    }
                    .font(.footnote)
                }
                if let msg = session.statusMessage ?? session.workout.lastError {
                    Text(msg).font(.caption2).foregroundStyle(.orange).lineLimit(2)
                }
            }
        }
        .focusScope(focusNamespace)
        .onChange(of: crown) { _, newValue in
            weight = (newValue / 5).rounded() * 5
            UserDefaults.standard.set(weight, forKey: SettingsKeys.weight(for: exercise))
        }
        .onAppear {
            loadWeight()
            weightFocused = true
        }
        .onChange(of: exerciseRaw) { _, _ in loadWeight() }
        // Give the crown back to the weight after the lift picker closes.
        .onChange(of: pickingExercise) { _, picking in if !picking { weightFocused = true } }
        .sheet(isPresented: $pickingExercise) {
            List(Exercise.pickerCases) { e in
                Button {
                    // Re-picking the same lift keeps the arms choice.
                    if e != exercise.pickerLift { exerciseRaw = e.rawValue }
                    pickingExercise = false
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(e.name)
                            if e.isBeta { Text("Beta").font(.caption2).foregroundStyle(.orange) }
                        }
                        Spacer()
                        if e == exercise.pickerLift { Image(systemName: "checkmark").foregroundStyle(.green) }
                    }
                }
            }
            .navigationTitle("Lift")
        }
        .navigationTitle("BenchVBT")
    }

    /// Both arms ⇄ one arm, for lifts done either way. One-arm sets are kept as their own lift
    /// so the 1RM and PRs don't mix the two.
    private var armsButton: some View {
        Button {
            exerciseRaw = exercise.withOneArm(!exercise.isOneArm).rawValue
        } label: {
            HStack(spacing: 4) {
                Text(exercise.isOneArm ? "ONE ARM" : "BOTH ARMS")
                Image(systemName: "arrow.left.arrow.right").font(.system(size: 9, weight: .bold))
            }
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(.tint.opacity(0.2), in: Capsule())
        }
        .buttonStyle(.plain)
        .tint(exercise.isOneArm ? .orange : .blue)
        .accessibilityLabel(exercise.isOneArm ? "One arm" : "Both arms")
        .accessibilityHint("Switch between one arm and both arms")
    }

    private func loadWeight() {
        weight = UserDefaults.standard.object(forKey: SettingsKeys.weight(for: exercise)) as? Double ?? exercise.defaultWeightLb
        crown = weight
    }

    /// One tap after re-racking: "my spotter helped with the last rep". Tap again to undo.
    private func spottedButton(_ set: BenchSet) -> some View {
        let marked = set.spottedReps > 0
        return Button {
            session.markLastSetSpotted(marked ? 0 : 1, context: context)
        } label: {
            VStack(spacing: 0) {
                Text(marked ? "Last rep spotted ✓" : "Last rep spotted?")
                    .font(.footnote.weight(.semibold))
                Text(marked ? "\(set.loadLabel) · tap to undo" : "Saved \(set.loadLabel)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
        }
        .tint(marked ? .orange : .gray)
    }
}
