import SwiftData
import SwiftUI
import VBTCore

/// Log a set by hand (no velocity data), or a tested max.
///
/// A tested max is a single the lifter says was all they had. It's stored as a manual 1-rep set
/// with "last rep was all I had" on, which the estimator treats as near ground truth.
struct HistoryManualSetSheet: View {
    enum Kind: String, CaseIterable, Identifiable {
        case set = "Set", testedMax = "Tested max"
        var id: String { rawValue }
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var date = Date.now
    @State private var weight: Double
    @State private var reps = 5
    @State private var exercise: Exercise = .benchPress
    @State private var kind: Kind

    init(defaultWeight: Double = 225, kind: Kind = .set) {
        _weight = State(initialValue: defaultWeight)
        _kind = State(initialValue: kind)
    }

    private var isMax: Bool { kind == .testedMax }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Kind", selection: $kind.animation(.snappy)) {
                        ForEach(Kind.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section {
                    Picker("Lift", selection: $exercise) {
                        ForEach(Exercise.allCases) { Text($0.name).tag($0) }
                    }
                    stepperRow(title: "Weight", value: Fmt.weight(weight), unit: "lb",
                               decrement: { weight = max(exercise.minWeightLb, weight - 5) },
                               increment: { weight = min(995, weight + 5) },
                               canDecrement: weight > exercise.minWeightLb, canIncrement: weight < 995)
                    if !isMax {
                        stepperRow(title: "Reps", value: "\(reps)", unit: reps == 1 ? "rep" : "reps",
                                   decrement: { reps = max(1, reps - 1) },
                                   increment: { reps = min(50, reps + 1) },
                                   canDecrement: reps > 1, canIncrement: reps < 50)
                    }
                } footer: {
                    if isMax {
                        Text("The heaviest single you completed on your own, with good form, after a proper warm-up. Your 1RM estimate and projections use it as the most reliable number they have.")
                    } else {
                        Text("Est. 1RM \(Fmt.weight(OneRepMax.epley(weightLb: weight, reps: reps).rounded())) lb if taken to failure · Volume \(Fmt.volume(weight * Double(reps))) lb")
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                }

                Section {
                    DatePicker("Date", selection: $date, in: ...Date.now)
                } footer: {
                    Text("Manual sets have no bar-speed data. They count toward volume and estimated 1RM.")
                }
            }
            .navigationTitle(isMax ? "Log a tested max" : "Log a set")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", role: .confirm) { save() }
                }
            }
            .sensoryFeedback(.selection, trigger: weight)
            .sensoryFeedback(.selection, trigger: reps)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func stepperRow(title: String, value: String, unit: String,
                            decrement: @escaping () -> Void, increment: @escaping () -> Void,
                            canDecrement: Bool, canIncrement: Bool) -> some View {
        HStack {
            Text(title)
            Spacer()
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(unit).font(.statUnit).foregroundStyle(.secondary)
            }
            .frame(minWidth: 80, alignment: .trailing)
            HStack(spacing: 8) {
                roundButton("minus", enabled: canDecrement) { withAnimation(.snappy) { decrement() } }
                roundButton("plus", enabled: canIncrement) { withAnimation(.snappy) { increment() } }
            }
            .padding(.leading, 8)
        }
    }

    private func roundButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.bold))
                .frame(width: 36, height: 36)
                .background(Theme.accent.opacity(0.15), in: Circle())
                .foregroundStyle(Theme.accent)
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }

    private func save() {
        let set = BenchSet(date: date, weightLb: weight, reps: isMax ? 1 : reps, isManualEntry: true, exercise: exercise)
        if isMax { set.setLastRepWasMax(true) }
        modelContext.insert(set)
        try? modelContext.save()
        PhoneSync.shared.send([set])
        dismiss()
    }
}
