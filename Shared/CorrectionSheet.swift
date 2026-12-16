import SwiftData
import SwiftUI
import VBTCore

/// Both devices apply corrections to the same immutable snapshot. Keep the editor
/// open on a save failure and refuse to silently overwrite a concurrent correction.
struct FixSetSheet: View {
    let set: BenchSet
    @Environment(\.modelContext) private var context
    @State private var original: SetRecord

    init(set: BenchSet) {
        self.set = set
        _original = State(initialValue: set.record)
    }

    var body: some View {
        CorrectionSheet(record: original) { result in
            guard !set.isDeleted, set.modelContext != nil, set.record.edits == original.edits,
                  set.spottedEditedAt == original.spottedEditedAt,
                  set.weightEditedAtSeconds == original.weightEditedAtSeconds else {
                throw CorrectionError.changed
            }
            set.update(from: result)
            try context.commitChanges()
            #if os(watchOS)
            WatchSync.shared.send([set])
            SetSession.shared.updateRecords(for: set, context: context)
            #else
            PhoneSync.shared.send([set])
            PhoneSync.shared.edited(set)
            #endif
        }
    }

    private enum CorrectionError: LocalizedError {
        case changed
        var errorDescription: String? { "This set changed on another device. Close and reopen it to review the latest version." }
    }
}

struct CorrectionSheet: View {
    let record: SetRecord
    var onSave: (SetRecord) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: RepCorrection
    @State private var weight: String
    @State private var issue: String?

    init(record: SetRecord, onSave: @escaping (SetRecord) throws -> Void) {
        self.record = record
        self.onSave = onSave
        _draft = State(initialValue: record.correction)
        _weight = State(initialValue: LiftLoad.label(record.weightLb))
    }

    private var parsed: Double? { LiftLoad.parse(weight, for: record.exercise) }
    private var canSave: Bool {
        parsed != nil && (draft.completed + draft.failed + draft.spotted + draft.extra > 0)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Button { draft.changeCompleted(by: -1) } label: {
                            Image(systemName: "minus.circle.fill").font(.title2)
                                .frame(minWidth: 40, minHeight: 40).contentShape(Rectangle())
                        }
                        .accessibilityLabel("Remove one completed rep")
                        .accessibilityIdentifier("fix.minus")
                        .disabled(draft.completed == 0)
                        Spacer()
                        Text("\(draft.completed)").font(.title.bold().monospacedDigit())
                            .contentTransition(.numericText())
                            .accessibilityIdentifier("fix.count")
                        Spacer()
                        Button { draft.changeCompleted(by: 1) } label: {
                            Image(systemName: "plus.circle.fill").font(.title2)
                                .frame(minWidth: 40, minHeight: 40).contentShape(Rectangle())
                        }
                        .accessibilityLabel("Add one completed rep")
                        .accessibilityIdentifier("fix.plus")
                        .disabled(draft.completed >= 999)
                    }
                    .buttonStyle(.borderless)
                    if !record.isManualEntry, let last = draft.outcomes.indices.last {
                        outcomePicker(last, title: "Last detection")
                    }
                } header: {
                    Text("Completed reps")
                } footer: {
                    if !record.isManualEntry {
                        Text(draft.unmeasured == 0 ? "\(record.repMCVs.count) detected by watch" :
                             "\(record.repMCVs.count) detected · \(draft.unmeasured) added without speed")
                        if draft.unmeasured > 0 {
                            Text("Missing position unknown. First rep and final loss are left blank.")
                        }
                    }
                }

                if draft.outcomes.count > 1 {
                    Section {
                        #if os(watchOS)
                        NavigationLink("Earlier reps") {
                            List { earlierDetections }.navigationTitle("Detections")
                        }
                        #else
                        DisclosureGroup("Earlier detections") { earlierDetections }
                        #endif
                    }
                }

                Section {
                    Stepper("Failed · \(draft.unmeasuredFailed)", value: $draft.unmeasuredFailed, in: 0...99)
                    Stepper("Spotted · \(draft.unmeasuredSpotted)", value: $draft.unmeasuredSpotted, in: 0...99)
                } header: {
                    Text(record.isManualEntry ? "Other attempts" : "Attempts the watch missed")
                } footer: {
                    Text("Failed and spotted attempts stay in History and are excluded from your completed reps and PRs.")
                }
                Section {
                    TextField("Weight in lb", text: $weight)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                        .accessibilityLabel("Weight in pounds")
                    if parsed == nil {
                        Text("Enter \(LiftLoad.label(record.exercise.minWeightLb))–995 lb with up to one decimal place.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    Button("Reset to original") {
                        draft = record.originalCorrection
                        weight = LiftLoad.label(record.weightLb)
                    }
                } header: { Text("Weight · lb") }
                #if os(watchOS)
                Button("Save changes", action: save).disabled(!canSave)
                #endif
            }
            #if os(iOS)
            .navigationTitle("Fix set")
            .navigationSubtitle("\(record.exercise.name) · \(LiftLoad.label(record.weightLb)) lb")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark", role: .cancel) { dismiss() }.labelStyle(.iconOnly)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark", role: .confirm, action: save)
                        .labelStyle(.iconOnly)
                        .disabled(!canSave)
                        .accessibilityIdentifier("fix.save")
                }
            }
            .alert("Couldn’t save changes", isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })) {
                Button("OK") { issue = nil }
            } message: { Text(issue ?? "") }
        }
    }

    private var earlierDetections: some View {
        ForEach(draft.outcomes.indices.dropLast().reversed(), id: \.self) { i in
            outcomePicker(i, title: "#\(i + 1) · \(String(format: "%.2f", record.repMCVs[i])) m/s")
        }
    }

    private func outcomePicker(_ index: Int, title: String) -> some View {
        Picker(title, selection: $draft.outcomes[index]) {
            ForEach(RepOutcome.allCases, id: \.self) { tag in Text(tag.label).tag(tag) }
        }
        .accessibilityIdentifier("fix.detection.\(index)")
    }

    private func save() {
        guard let parsed else { return }
        var r = draft == record.correction ? record : record.correcting(draft)
        if parsed != r.weightLb {
            r.weightLb = parsed
            r.weightEditedAtSeconds = Date.now.timeIntervalSince1970
        }
        do {
            try onSave(r)
            dismiss()
        } catch { issue = error.localizedDescription }
    }
}

extension SetRecord {
    var completionSummary: String {
        if isManualEntry { return "\(reps) completed · manual" }
        return "\(reps) completed · \(cleanMCVs.count) measured"
    }

    var outcomeSummary: String {
        let c = correction
        var parts: [String] = []
        if c.failed > 0 { parts.append("\(c.failed) failed") }
        if c.spotted > 0 { parts.append("\(c.spotted) spotted") }
        if c.extra > 0 { parts.append("\(c.extra) extra") }
        if missedReps > 0 { parts.append("\(missedReps) unmeasured") }
        return parts.joined(separator: " · ")
    }

    var targetDescription: String? {
        let event = targetEvent
        guard event.enabled, let threshold = thresholdPercent else { return nil }
        let prefix = event.isEstimate ? "Estimated · " : ""
        if let rep = event.firstRep {
            let name = edits == nil ? "rep" : "detection"
            if measurement?.detections.indices.contains(rep - 1) == true,
               measurement?.detections[rep - 1].delivery == .endSet {
                return "Target reached at End Set · \(name) \(rep)"
            }
            return "\(prefix)Target reached on \(name) \(rep)"
        }
        return "\(prefix)\(Int(threshold))% target not reached"
    }
}
