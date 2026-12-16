import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers
import VBTCore

struct ShareSetSheet: View {
    let record: SetRecord
    let records: [PersonalBest]
    var sample = false
    @Environment(\.dismiss) private var dismiss
    @State private var report: UIImage?
    @State private var image: UIImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var png: Data?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if let report, let image, let png {
                    StoryPreview(report: report)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(summary)
                        .accessibilityIdentifier("share.preview")
                    Text(reduceMotion ? "Story image · 1080 × 1920 PNG" : "Drag to tilt · Shares as a still Story image")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    ShareLink(item: CardPNG(data: png), preview: SharePreview("Repvel · \(record.exercise.name)", image: Image(uiImage: image))) {
                        Label("Share image", systemImage: "square.and.arrow.up")
                    }.buttonStyle(PrimaryAction()).accessibilityIdentifier("share.export")
                } else if failed {
                    ContentUnavailableView("Couldn’t create the image", systemImage: "photo")
                    Button("Try again") { render() }
                } else { ProgressView("Preparing card…") }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 22).padding(.vertical, 12)
            .screenBackground().navigationTitle(sample ? "Sample card" : "Share set")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .task(id: record) { render() }
        }
    }

    private var summary: String {
        var text = "\(record.exercise.name), \(Fmt.weight(record.weightLb)) pounds for \(record.reps) reps."
        if let best = record.cleanMCVs.max() { text += " Best speed \(Fmt.mcv(best)) meters per second." }
        if let loss = record.velocityLossPercent { text += " Final speed loss \(Fmt.percent(loss))." }
        if !record.outcomeSummary.isEmpty { text += " \(record.outcomeSummary)." }
        for best in records { text += " \(best.title), \(best.value)." }
        return text
    }

    private func render() {
        let card = StoryCard(record: record, records: records, sample: sample)
        report = card.renderFace()
        image = report.flatMap(StoryStage.export)
        png = image?.pngData()
        failed = png == nil
        #if DEBUG && targetEnvironment(simulator)
        if DemoData.isRequested, ProcessInfo.processInfo.arguments.contains("-shareSet"), let png {
            try? png.write(to: URL.documentsDirectory.appending(path: "Repvel-sample.png"), options: .atomic)
        }
        #endif
    }
}

private struct StoryPreview: View {
    let report: UIImage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState(resetTransaction: Transaction(animation: .spring(duration: 0.42, bounce: 0.24)))
    private var tilt: CGSize = .zero

    var body: some View {
        GeometryReader { proxy in
            StoryStage(report: report, tilt: reduceMotion ? .zero : tilt)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.14), radius: 10, y: 5)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .updating($tilt) { value, state, _ in
                        state = StoryLayout.tilt(value.translation, width: proxy.size.width)
                    }, including: reduceMotion ? .none : .all)
        }
        .aspectRatio(StoryLayout.canvas, contentMode: .fit)
    }
}

private struct CardPNG: Transferable {
    let data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { $0.data }.suggestedFileName("Repvel-set.png")
    }
}

struct RecordCelebration: Identifiable {
    let record: SetRecord
    let records: [PersonalBest]
    var id: UUID { record.id }
}

struct CelebrationOverlay: ViewModifier {
    @Environment(PhoneSync.self) private var sync
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var sharing: RecordCelebration?
    @State private var demo: RecordCelebration?
    private var current: RecordCelebration? { sync.celebration ?? demo }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let item = current, sync.live == nil {
                    celebration(item)
                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                        .id(item.id)
                        .padding(.horizontal, 12)
                        .task(id: item.id) {
                            AccessibilityNotification.Announcement("Personal best. " + item.records.map { $0.title + " " + $0.value }.joined(separator: ", ")).post()
                            guard !voiceOver else { return }
                            do { try await Task.sleep(for: .seconds(8)) } catch { return }
                            if current?.id == item.id { close() }
                        }
                }
            }
            .animation(reduceMotion ? nil : .snappy, value: current?.id)
            .sensoryFeedback(trigger: current?.id) { _, new in new == nil ? nil : .success }
            .sheet(item: $sharing) { item in
                ShareSetSheet(record: item.record, records: item.records, sample: DemoData.isRequested)
            }
            .onAppear {
                #if DEBUG
                if DemoData.isRequested && ProcessInfo.processInfo.arguments.contains("-celebrate") {
                    let history = DemoData.makeRecords()
                    if let set = history.max(by: { $0.date < $1.date }) {
                        let wins = PersonalBest.earned(by: set, history: history)
                        if !wins.isEmpty { demo = RecordCelebration(record: set, records: wins) }
                    }
                }
                #endif
            }
    }

    private func close() { sync.celebration = nil; demo = nil }

    private func celebration(_ item: RecordCelebration) -> some View {
        ReportCard(padding: 15) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "trophy.fill").foregroundStyle(Theme.amber)
                        .font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        ReportLabel("Personal best", color: Theme.amber)
                        Text("\(item.record.exercise.shortName) · \(Fmt.weight(item.record.weightLb)) lb × \(item.record.reps)")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                    }
                    Spacer(minLength: 0)
                    Button("Share set", systemImage: "square.and.arrow.up") { sharing = item; close() }
                        .labelStyle(.iconOnly).frame(width: 44, height: 44).tint(Theme.mint).contentShape(Rectangle())
                        .accessibilityIdentifier("record.share")
                    Button("Dismiss", systemImage: "xmark") { close() }.labelStyle(.iconOnly)
                        .frame(width: 44, height: 44).foregroundStyle(Theme.mist).contentShape(Rectangle())
                        .accessibilityIdentifier("record.close")
                }
                ForEach(item.records, id: \.self) { record in
                    AdaptiveStack(verticalSpacing: 2) {
                        Text(record.title).foregroundStyle(Theme.mist)
                        Spacer(minLength: 0)
                        Text(record.value).monospacedDigit().bold()
                    }.font(.subheadline)
                }
            }
        }
        .overlay { RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).strokeBorder(Theme.amber.opacity(0.34), lineWidth: 1) }
        .shadow(color: .black.opacity(0.16), radius: 14, y: 5)
        .accessibilityIdentifier("record.banner")
    }
}
