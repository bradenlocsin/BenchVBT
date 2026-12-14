import SwiftData
import SwiftUI
import VBTCore

enum WatchPalette {
    static let mint = Color(red: 0.19, green: 0.88, blue: 0.67)
    static let sky = Color(red: 0.34, green: 0.77, blue: 1)
    static let amber = Color(red: 1, green: 0.78, blue: 0.35)
    static let ink = Color(red: 0.03, green: 0.075, blue: 0.11)
    static let muted = Color(red: 0.66, green: 0.75, blue: 0.80)
}

struct WatchSetButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded, weight: .semibold))
            .foregroundStyle(WatchPalette.ink)
            .frame(maxWidth: .infinity, minHeight: 42)
            .background(LinearGradient(colors: [WatchPalette.mint, WatchPalette.sky], startPoint: .leading, endPoint: .trailing), in: Capsule())
            .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.72 : 1)
            .contentShape(Capsule())
    }
}

struct SetupView: View {
    @Environment(SetSession.self) private var session
    @Environment(\.modelContext) private var context
    @AppStorage(SettingsKeys.exercise) private var exerciseRaw = Exercise.benchPress.rawValue
    @State private var weight: Double = 225
    @State private var pickingExercise = false
    @State private var correcting = false
    @State private var reviewingEmpty = false
    @State private var discardConfirmation = false
    @State private var traceError: String?
    @State private var enteringWeight = false
    @State private var weightText = ""
    @AppStorage(SettingsKeys.threshold) private var threshold: Double = 20
    @AppStorage(SettingsKeys.debugDump) private var debugDump = false
    @State private var crown: Double = 225
    /// The crown changes the weight, so the weight readout holds focus by default; the
    /// ScrollView around it then scrolls by touch only.
    @FocusState private var weightFocused: Bool
    @Namespace private var focusNamespace

    private var exercise: Exercise { Exercise(stored: exerciseRaw) }

    private var recent: BenchSet? {
        guard let at = session.lastSavedAt, Date.now.timeIntervalSince(at) < 15 * 60 else { return nil }
        return session.lastSaved
    }

    private var subtitle: String {
        let base = exercise.hasVelocityTargetBuzz ? "Target −\(Int(threshold))%" : "Speed only"
        return debugDump ? base + " · debug" : base
    }

    var body: some View {
        // Scrolls by touch: with corrections, End Workout and a status line this is
        // taller than a 40/41 mm screen. The crown stays on the weight (it holds focus).
        ScrollView {
            VStack(spacing: recent == nil ? 4 : 1) {
                if session.pendingSave != nil || session.emptyDraft != nil { recovery }
                if let last = recent {
                    lastSet(last)
                }
                Button { pickingExercise = true } label: {
                    HStack(spacing: 3) {
                        Text(exercise.name.uppercased())
                        if exercise.isBeta { Text("BETA").foregroundStyle(.orange) }
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                    }
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(WatchPalette.mint)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Lift: \(exercise.name)\(exercise.isBeta ? ", beta" : "")")
                .accessibilityHint("Choose a different lift")
                if exercise.pickerLift.oneArmVariant != nil {
                    armsButton
                }
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(LiftLoad.label(weight))")
                        .font(.system(size: recent == nil ? 52 : 37, weight: .bold, design: .rounded))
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
                .accessibilityValue("\(LiftLoad.label(weight)) pounds")
                .accessibilityHint("Turn the Digital Crown, or swipe up or down, to change")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: crown = min(995, weight + 5)
                    case .decrement: crown = max(exercise.minWeightLb, weight - 5)
                    @unknown default: break
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { weightText = LiftLoad.label(weight); enteringWeight = true }
                .accessibilityAction(named: "Enter weight") { weightText = LiftLoad.label(weight); enteringWeight = true }
                .focusable()
                .focused($weightFocused)
                .prefersDefaultFocus(in: focusNamespace)
                .digitalCrownRotation($crown, from: exercise.minWeightLb, through: 995, by: 5,
                                      sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
                if recent == nil {
                    Text(subtitle)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(WatchPalette.muted)
                }

                Button {
                    Task { await session.start(exercise: exercise, weightLb: weight, thresholdPercent: threshold, recordDebug: debugDump) }
                } label: {
                    Label("Start Set", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(WatchSetButton())
                .padding(.horizontal, 6)
                .disabled(session.pendingSave != nil || session.emptyDraft != nil)
                if recent != nil {
                    Text(subtitle).font(.caption2).foregroundStyle(WatchPalette.muted)
                }
                if let last = recent, session.availableTraceID == last.uuid {
                    Button("Keep trace on iPhone") {
                        do { try session.keepTrace(for: last) }
                        catch { traceError = error.localizedDescription }
                    }.font(.caption2).tint(WatchPalette.sky).padding(.top, 8)
                }
                Text(exercise == .benchPress ? "Hold still at lockout" : exercise.setupCue)
                    .font(.caption2).multilineTextAlignment(.center).foregroundStyle(WatchPalette.muted)
                    .padding(.top, 2)
                if let syncIssue = session.syncIssue {
                    Text(syncIssue).font(.caption2).foregroundStyle(.orange)
                    Button("Retry Sync") { WatchSync.shared.retrySync() }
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
            weight = (newValue * 10).rounded() / 10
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
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $correcting) {
            if let last = session.lastSaved { FixSetSheet(set: last) }
        }
        .sheet(isPresented: $reviewingEmpty) {
            if let draft = session.emptyDraft {
                CorrectionSheet(record: draft) { result in session.save(result, context: context) }
            }
        }
        .sheet(isPresented: $enteringWeight) {
            Form {
                TextField("Weight in lb", text: $weightText)
                if let value = LiftLoad.parse(weightText, for: exercise) {
                    Button("Use \(LiftLoad.label(value)) lb") {
                        crown = value
                        enteringWeight = false
                    }
                } else { Text("Enter \(LiftLoad.label(exercise.minWeightLb))–995 lb").font(.caption) }
            }
        }
        .confirmationDialog("Discard unsaved set?", isPresented: $discardConfirmation) {
            Button("Discard", role: .destructive) { session.clearDraft() }
        }
        .alert("Trace unavailable", isPresented: Binding(get: { traceError != nil }, set: { if !$0 { traceError = nil } })) {
            Button("OK") { traceError = nil }
        } message: { Text(traceError ?? "") }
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

    private var recovery: some View {
        VStack {
            if let pending = session.pendingSave {
                Text("Unsaved · \(pending.exercise.shortName) × \(pending.reps)").foregroundStyle(.orange)
                Button("Retry Save") { session.save(pending, context: context) }.tint(.mint)
            } else {
                Text("No reps detected").foregroundStyle(.orange)
                Button("Review Set") { reviewingEmpty = true }
            }
            Button("Discard", role: .destructive) { discardConfirmation = true }
        }
        .font(.footnote)
    }

    private func lastSet(_ last: BenchSet) -> some View {
        VStack(spacing: 3) {
            if let record = session.records.first {
                Label("PR · \(record.title)", systemImage: "trophy.fill")
                    .font(.caption2.bold()).foregroundStyle(.yellow)
            }
            Button { correcting = true } label: {
                VStack(spacing: 1) {
                    HStack(spacing: 4) {
                        Image(systemName: "slider.horizontal.3")
                        Text("Fix last set").fontWeight(.semibold)
                    }.foregroundStyle(WatchPalette.mint)
                    Text("\(last.exercise.shortName) · \(last.loadLabel)").monospacedDigit()
                    if !last.record.outcomeSummary.isEmpty {
                        Text(last.record.outcomeSummary).foregroundStyle(WatchPalette.amber)
                    }
                }
                .font(.caption2)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(Color.white.opacity(0.115), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            }.buttonStyle(.plain).padding(.horizontal, 6)
            if last.record.mayHaveShortLastRep {
                Text("Short last rep. Check the count.").font(.caption2).foregroundStyle(.orange)
            }
        }
    }
}
