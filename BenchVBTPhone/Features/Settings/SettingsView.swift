import SwiftData
import SwiftUI
import VBTCore

struct SettingsView: View {
    @Environment(PhoneSync.self) private var sync
    @Environment(\.modelContext) private var context
    @Query(sort: \BenchSet.date) private var sets: [BenchSet]
    @Query private var bodyWeights: [BodyWeightEntry]

    @AppStorage(PhoneSettingsKeys.threshold) private var threshold: Double = 20
    @AppStorage(PhoneSettingsKeys.mvt) private var mvt: Double = OneRepMax.benchMVT

    @State private var syncRequested = false
    @State private var confirmDelete = false
    @State private var sample = false
    @State private var welcome = false
    @State private var showPairing = false
    @State private var deleteIssue: String?

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    watchSection
                    Section("Practice and setup") {
                        Button("Explore sample workout", systemImage: "play.circle") { sample = true }
                        Button("Setup guide", systemImage: "applewatch") { welcome = true }
                    }
                    lockScreenSection
                    trainingSection
                    estimateSection
                    SettingsZonesSection().id("zones")
                    dataSection.id("data")
                    if !DemoData.isRequested {
                        Section {
                            ForEach(sync.traceIDs, id: \.self) { id in TraceLink(id: id) }
                        } header: { Text("Optional diagnostics") } footer: {
                            Text("Turn on Buffer last set in Repvel on your watch. After a set, choose Keep trace on iPhone before starting the next one. Up to five kept traces expire after seven days. Sharing is always your choice.")
                        }
                    }
                    aboutSection.id("about")
                }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
                .screenBackground()
                .navigationTitle("Settings")
                .onAppear { TrendsDebug.scroll(proxy) }
                .sheet(isPresented: $sample) { SampleWorkoutView() }
                .sheet(isPresented: $showPairing) {
                    NavigationStack {
                        ScrollView { WatchSetupStatus().padding() }.screenBackground().navigationTitle("Watch setup")
                            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showPairing = false } } }
                    }
                }
                .fullScreenCover(isPresented: $welcome) { WelcomeView() }
                .alert("Couldn’t delete data", isPresented: Binding(get: { deleteIssue != nil }, set: { if !$0 { deleteIssue = nil } })) {
                    Button("OK") { deleteIssue = nil }
                } message: { Text(deleteIssue ?? "") }
            }
        }
    }

    // MARK: - Apple Watch

    private var watchStatus: String {
        if !sync.isPaired { return "Pair your Apple Watch" }
        if !sync.isWatchAppInstalled { return "Install Repvel on watch" }
        return sync.isReachable ? "Connected" : "Paired · watch idle"
    }

    private var syncDetail: String {
        if let issue = sync.syncIssue { return issue }
        if !sync.ready { return "Track reps and speed on your wrist. Your saved sets sync here." }
        if let last = sync.lastReceived { return "Last synced \(last.formatted(.relative(presentation: .named)))" }
        return "Waiting for your first set."
    }

    private var watchSection: some View {
        Section {
            ReportCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 6) {
                        Image(systemName: "applewatch").foregroundStyle(Theme.mint)
                        ReportLabel("Apple Watch", color: Theme.mint)
                        Spacer(minLength: 0)
                        if sync.ready {
                            Image(systemName: sync.isReachable ? "checkmark.circle.fill" : "moon.fill")
                                .foregroundStyle(Theme.mint).accessibilityHidden(true)
                        }
                    }
                    Text(watchStatus).font(.system(.title2, design: .rounded, weight: .bold))
                    Text(syncDetail).font(.subheadline).foregroundStyle(Theme.mist)
                    Button {
                        guard sync.ready else { showPairing = true; return }
                        sync.retrySync()
                        sync.requestFullHistory()
                        withAnimation(.snappy) { syncRequested = true }
                        Task {
                            try? await Task.sleep(for: .seconds(2.5))
                            withAnimation(.snappy) { syncRequested = false }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: sync.ready ? (syncRequested ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath") : "arrow.right.circle")
                            Text(sync.ready ? (syncRequested ? "Requested" : "Sync now") : "Watch setup")
                                .lineLimit(1).minimumScaleFactor(0.65)
                        }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.mint)
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .frame(minHeight: 44)
                            .background(Theme.mint.opacity(0.14), in: Capsule())
                    }.buttonStyle(.plain).disabled(syncRequested)
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }

    // MARK: - Training

    private var goal: (name: String, color: Color) {
        switch threshold {
        case ..<16: ("Speed & power", VelocityZone.speed.color)
        case ..<26: ("Strength", Theme.accent)
        case ..<30: ("Strength & size", Theme.warning)
        default: ("Hypertrophy", VelocityZone.strength.color)
        }
    }

    private static let presets: [(name: String, value: Double)] = [("Power", 15), ("Strength", 20), ("Size", 35)]

    /// Whole percents without the stepped slider's tick marks.
    private var thresholdBinding: Binding<Double> {
        Binding(get: { threshold }, set: { new in
            let r = new.rounded()
            if r != threshold { withAnimation(.snappy) { threshold = r } }
        })
    }

    @AppStorage(LockScreenActivity.enabledKey) private var lockScreenEnabled = true

    private var lockScreenSection: some View {
        Section {
            Toggle("Show sets on Lock Screen", isOn: $lockScreenEnabled)
                .onChange(of: lockScreenEnabled) { _, on in if !on && !DemoData.isRequested { LockScreenActivity.shared.endNow() } }
        } header: {
            Text("Lock Screen (beta)")
        } footer: {
            Text("See live reps, end a set or time your rest. The card closes after 10 minutes of rest. Tap × to dismiss it sooner. Your watch keeps the workout running until you tap End Workout there.")
        }
    }

    private var trainingSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Velocity-loss target")
                        Pill(text: goal.name, color: goal.color)
                            .animation(.snappy, value: goal.name)
                    }
                    Spacer()
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text("\(Int(threshold))")
                            .font(.statNumber)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("%").font(.statUnit).foregroundStyle(.secondary)
                    }
                }
                Slider(value: thresholdBinding, in: 15...40) {
                    Text("Velocity-loss target")
                } minimumValueLabel: {
                    Text("15%").font(.caption).foregroundStyle(.secondary)
                } maximumValueLabel: {
                    Text("40%").font(.caption).foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    ForEach(Self.presets, id: \.name) { p in
                        let isOn = threshold == p.value
                        Button {
                            withAnimation(.snappy) { threshold = p.value }
                        } label: {
                            Text("\(p.name) \(Int(p.value))%")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .foregroundStyle(isOn ? Theme.accent : .primary)
                                .background(isOn ? Theme.accent.opacity(0.16) : Theme.cardInset, in: Capsule())
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            .padding(.vertical, 6)
            .sensoryFeedback(.selection, trigger: threshold)
            .onChange(of: threshold) { _, new in sync.pushThreshold(new) }
        } header: {
            Text("Training")
        } footer: {
            Text("On bench and squat (beta), the stronger buzz means this rep and the average of the last two reached your chosen drop from the fastest rep. A single slow reading may fall below the line without a buzz. Other lifts show speed only.")
        }
    }

    // MARK: - Strength estimate

    private var estimateSection: some View {
        Section {
            Stepper(value: $mvt, in: 0.10...0.30, step: 0.01) {
                HStack {
                    Text("Minimum velocity")
                    Spacer()
                    Text("\(Fmt.mcv(mvt)) m/s")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
            }
            .onChange(of: mvt) { _, new in
                let rounded = (new * 100).rounded() / 100
                if rounded != new { mvt = rounded }
            }
            if abs(mvt - OneRepMax.benchMVT) > 0.001 {
                Button("Reset to \(Fmt.mcv(OneRepMax.benchMVT)) m/s") {
                    withAnimation(.snappy) { mvt = OneRepMax.benchMVT }
                }
            }
        } header: {
            Text("Strength estimate")
        } footer: {
            Text("The bar speed of a true one-rep max — your slowest possible rep. About 0.17 m/s is typical for bench press. If you've tested a max with the watch on, set this to that rep's speed for a more accurate 1RM estimate on Trends.")
        }
    }

    // MARK: - Data

    private var velocitySetCount: Int { sets.filter { !$0.isManualEntry && !$0.repMCVs.isEmpty }.count }

    private var dataSection: some View {
        Section {
            LabeledContent {
                Text("\(sets.count)").monospacedDigit()
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sets stored")
                    if !sets.isEmpty {
                        Text("\(velocitySetCount) with velocity · \(sets.count - velocitySetCount) manual")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            ShareLink(item: SettingsCSVExport(records: sets.map(\.record)),
                      preview: SharePreview("Repvel sets.csv", image: Image(systemName: "tablecells"))) {
                Label("Export as CSV", systemImage: "square.and.arrow.up")
            }
            .disabled(sets.isEmpty)

            Button(role: .destructive) {
                confirmDelete = true
            } label: {
                Label("Delete all data", systemImage: "trash")
                    .foregroundStyle(hasData ? Theme.danger : Color.secondary)
            }
            .disabled(!hasData || DemoData.isRequested)
            .confirmationDialog("Delete all Repvel data?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete Everything", role: .destructive, action: deleteAll)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes all \(sets.count) sets from this iPhone and from Repvel on your Apple Watch, plus \(bodyWeights.count) body-weight entries and \(sync.traceIDs.count) kept traces with their notes. Apple Health keeps its own copies of workouts and weights. Export a CSV first if you want to keep your sets. This can’t be undone.")
            }
        } header: {
            Text("Data")
        } footer: {
            Text("Each CSV row includes the exercise, load, completed reps, corrections, original speeds, target and watch timing when available. Raw motion and notes stay separate.")
        }
    }

    private var hasData: Bool { !sets.isEmpty || !bodyWeights.isEmpty || !sync.traceIDs.isEmpty }

    private func deleteAll() {
        let ids = sets.map(\.uuid)
        do {
            for set in sets { context.delete(set) }
            for entry in bodyWeights { context.delete(entry) }
            try context.commitChanges()
            sync.sendDeletion(ids)
            // A file can arrive ahead of its set. Remove these unlinked traces too.
            for id in TraceStore.prune() { sync.removeTrace(id) }
        } catch { deleteIssue = error.localizedDescription }
    }

    // MARK: - About

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "—"
        let b = info?["CFBundleVersion"] as? String
        return b.map { "\(v) (\($0))" } ?? v
    }

    private var aboutSection: some View {
        Section("About") {
            HStack(spacing: 14) {
                Image(systemName: "gauge.with.dots.needle.67percent")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 44, height: 44)
                    .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Repvel").font(.headline)
                    Text("Velocity-based strength training").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 10) {
                aboutStep("applewatch", "Your watch's motion sensors measure how fast the bar moves on every rep.")
                aboutStep("gauge.with.needle", "The stronger buzz signals your chosen speed loss on bench and squat. It cannot predict a failed rep.")
                aboutStep("chart.line.uptrend.xyaxis", "Compare the same lift and weight over time in Trends.")
            }
            .padding(.vertical, 4)

            LabeledContent("Version", value: appVersion)
            NavigationLink {
                PrivacyView()
            } label: {
                Label("Privacy policy", systemImage: "hand.raised")
            }
            .accessibilityIdentifier("settings.privacy")
            NavigationLink {
                UpdateLogView()
            } label: {
                Label("Update log", systemImage: "list.bullet.clipboard")
            }
        }
    }

    private func aboutStep(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 22)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
