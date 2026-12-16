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

/// The support address accepts written feedback only. Keep export of the selected
/// set and its sensor data separate from the email draft.
enum SupportDraft {
    static let address = "support@repvel.app"

    static func url(notes: String, build: String) -> URL? {
        var mail = URLComponents()
        mail.scheme = "mailto"
        mail.path = address
        mail.queryItems = [URLQueryItem(name: "subject", value: "Repvel feedback (build \(build))"),
                           URLQueryItem(name: "body", value: notes)]
        mail.percentEncodedQuery = mail.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return mail.url
    }
}

struct SetIssueSheet: View {
    let set: SetRecord
    @Environment(PhoneSync.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var notes = ""
    @State private var requesting = false
    @State private var requestStatus: String?
    @State private var mailUnavailable = false
    @State private var trace: MotionTrace?

    private var message: String { notes.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What happened? What did you expect?", text: $notes, axis: .vertical)
                        .lineLimit(4...10)
                        .accessibilityIdentifier("report.notes")
                    Button("Draft email to support", systemImage: "envelope") {
                        guard let url = SupportDraft.url(notes: message, build: build) else {
                            mailUnavailable = true
                            return
                        }
                        openURL(url) { accepted in mailUnavailable = !accepted }
                    }
                    .disabled(message.isEmpty)
                    .accessibilityIdentifier("report.draft")
                    if mailUnavailable {
                        Text("Couldn’t open Mail. Copy your notes and email \(SupportDraft.address).")
                            .textSelection(.enabled)
                    }
                } header: {
                    Text("Report a problem")
                } footer: {
                    Text("Review the email before sending. Only your notes and the app build go to \(SupportDraft.address). Leave out health details and workout files.")
                }

                if !set.isManualEntry && !DemoData.isRequested {
                    Section {
                        if sync.traceIDs.contains(set.id), let file = trace, file.expiresAt > .now {
                            ShareLink(item: TraceExport(trace: file, set: set, notes: message.isEmpty ? file.notes : message),
                                      preview: SharePreview("Repvel trace", image: Image(systemName: "waveform.path.ecg"))) {
                                Label("Export private trace", systemImage: "square.and.arrow.up")
                            }
                            Text("Includes this set, timestamps, corrections, motion and \(message.isEmpty ? "saved trace notes" : "your notes above"). Save it to Files or AirDrop it to your Mac. Keep it out of support email.")
                        } else {
                            Button("Keep trace from Watch", systemImage: "applewatch") {
                                requesting = true
                                Task {
                                    let queued = await sync.requestTrace(set.id)
                                    requestStatus = queued ? "Waiting for the Watch file…" :
                                        "No trace received. Check the Watch connection and whether this set is still buffered."
                                    requesting = false
                                }
                            }
                            .disabled(requesting)
                            if let requestStatus { Text(requestStatus).foregroundStyle(.secondary) }
                            Text("Turn on Buffer last set on your Watch before lifting. Request the trace before your next set. This saves wrist motion on both devices for up to seven days.")
                        }
                    } header: {
                        Text("Private diagnostics")
                    }
                }
            }
            .task(id: sync.traceIDs.contains(set.id)) {
                trace = sync.traceIDs.contains(set.id) ? TraceStore.load(set.id) : nil
            }
            .navigationTitle("Set feedback")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
}
