import CoreTransferable
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import VBTCore

struct TraceLink: View {
    let id: UUID
    @Query private var sets: [BenchSet]

    init(id: UUID) {
        self.id = id
        _sets = Query(filter: #Predicate<BenchSet> { $0.uuid == id })
    }

    var body: some View {
        NavigationLink {
            TraceReport(id: id)
        } label: {
            if let set = sets.first {
                Label("\(set.exercise.shortName) · \(set.loadLabel) · \(Fmt.shortDay(set.date))", systemImage: "waveform.path.ecg")
            } else {
                Label("Watch trace", systemImage: "waveform.path.ecg")
            }
        }
    }
}

private struct TraceReport: View {
    let id: UUID
    @Environment(PhoneSync.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @Query private var sets: [BenchSet]
    @State private var trace: MotionTrace?
    @State private var notes = ""
    @State private var error: String?
    @State private var confirm = false

    var body: some View {
        Form {
            if var file = trace, file.expiresAt > .now, sync.traceIDs.contains(id) {
                let set = sets.first(where: { $0.uuid == id })?.record ?? file.set
                Section {
                    LabeledContent(set.exercise.name, value: "\(Fmt.weight(set.weightLb)) lb")
                    Text(set.completionSummary)
                    if !set.outcomeSummary.isEmpty { Text(set.outcomeSummary) }
                    if let source = set.measurement?.sources { Text(source.joined(separator: " → ")) }
                    Text("Expires \(Fmt.day(file.expiresAt))").foregroundStyle(.secondary)
                }
                Section("Notes for this trace") {
                    TextField("Reps completed, when you felt a buzz, anything unusual…", text: $notes, axis: .vertical)
                        .lineLimit(3...8)
                    Button("Save notes") {
                        file.set = set
                        file.notes = notes
                        do { try TraceStore.save(file); self.trace = file }
                        catch { self.error = error.localizedDescription }
                    }.disabled(notes == file.notes)
                    if let error { Text(error).foregroundStyle(Theme.warning) }
                }
                Section {
                    ShareLink(item: TraceExport(trace: file, set: set, notes: notes),
                              preview: SharePreview("Repvel trace", image: Image(systemName: "waveform.path.ecg"))) {
                        Label("Share this trace", systemImage: "square.and.arrow.up")
                    }
                } footer: {
                    Text("The JSON file includes this set, timestamps, corrections, wrist motion and the notes above. Only share it with someone you trust.")
                }
                Button("Delete trace", role: .destructive) { confirm = true }
                    .confirmationDialog("Remove this trace from both devices?", isPresented: $confirm) {
                        Button("Delete trace", role: .destructive) { sync.removeTrace(id); dismiss() }
                    }
            } else {
                Text("This trace is unavailable or has expired.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Motion trace")
        .task { trace = TraceStore.load(id); notes = trace?.notes ?? "" }
    }
}

private struct TraceExport: Transferable {
    var trace: MotionTrace
    var set: SetRecord
    var notes: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { item in
            var report = item.trace
            guard report.expiresAt > .now, TraceStore.load(report.id) != nil else { throw TraceStore.StoreError.invalid }
            report.set = item.set
            report.notes = item.notes
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
            return try encoder.encode(report)
        }.suggestedFileName("Repvel-trace.json")
    }
}
