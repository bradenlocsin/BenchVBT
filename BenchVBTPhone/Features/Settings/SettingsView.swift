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

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    watchSection
                    lockScreenSection
                    trainingSection
                    estimateSection
                    SettingsZonesSection().id("zones")
                    dataSection.id("data")
                    aboutSection.id("about")
                }
                .formStyle(.grouped)
                .navigationTitle("Settings")
                .onAppear { TrendsDebug.scroll(proxy) }
            }
        }
    }

    // MARK: - Apple Watch

    private var watchStatus: (title: String, color: Color) {
        if !sync.isPaired { return ("No Apple Watch paired", .secondary) }
        if !sync.isWatchAppInstalled { return ("BenchVBT not installed on watch", Theme.warning) }
        if sync.isReachable { return ("Connected", Theme.accent) }
        return ("Paired", Theme.accentSecondary)
    }

    private var watchSection: some View {
        Section {
            HStack(spacing: 14) {
                Image(systemName: "applewatch")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(watchStatus.color.gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(watchStatus.title).font(.headline)
                    Group {
                        if let last = sync.lastReceived {
                            Text("Last synced \(last.formatted(.relative(presentation: .named)))")
                        } else {
                            Text("No sets received yet")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)

            // Wraps onto extra lines at large text sizes instead of truncating each chip to "P…".
            FlowLayout(spacing: 6, lineSpacing: 6) {
                statusChip("Paired", on: sync.isPaired)
                statusChip("App installed", on: sync.isWatchAppInstalled)
                statusChip("Reachable", on: sync.isReachable)
            }
            .listRowSeparator(.hidden, edges: .top)

            Button {
                sync.requestFullHistory()
                withAnimation(.snappy) { syncRequested = true }
                Task {
                    try? await Task.sleep(for: .seconds(2.5))
                    withAnimation(.snappy) { syncRequested = false }
                }
            } label: {
                HStack {
                    Label(syncRequested ? "Requested" : "Sync now",
                          systemImage: syncRequested ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath")
                        .contentTransition(.symbolEffect(.replace))
                    Spacer()
                }
            }
            .disabled(!sync.isPaired || syncRequested)
            .sensoryFeedback(.success, trigger: syncRequested) { _, new in new }
        } header: {
            Text("Apple Watch")
        } footer: {
            Text(sync.isPaired
                 ? "Sets sync automatically after you save them on the watch. Sync now asks the watch to resend its full history."
                 : "Pair an Apple Watch and install BenchVBT on it to record bar speed and sync your sets here.")
        }
    }

    private func statusChip(_ title: String, on: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: on ? "checkmark.circle.fill" : "xmark.circle")
            Text(title)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .foregroundStyle(on ? Theme.accent : .secondary)
        .background((on ? Theme.accent : Color.secondary).opacity(0.12), in: Capsule())
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityValue(on ? "Yes" : "No")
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
                .onChange(of: lockScreenEnabled) { _, on in if !on { LockScreenActivity.shared.endNow() } }
        } header: {
            Text("Lock Screen (beta)")
        } footer: {
            Text("Starting a set puts it on your Lock Screen and Dynamic Island: live reps and speed with an End Set button, then a rest timer with ±5 lb and Start for the next set. It goes away after 45 minutes of rest, or tap ✕.")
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
            Text("Your watch buzzes when bar speed drops this far below your fastest rep. It's a fatigue target, not a failure warning: at **20%** you usually still have several reps left, which is the point, since strength gains come without grinding. **15%** keeps every rep fast for speed and power; **30–40%** takes sets closer to failure for size. The buzz is on for bench and squat; other lifts show speed only for now.")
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
                      preview: SharePreview("BenchVBT sets.csv", image: Image(systemName: "tablecells"))) {
                Label("Export as CSV", systemImage: "square.and.arrow.up")
            }
            .disabled(sets.isEmpty)

            Button(role: .destructive) {
                confirmDelete = true
            } label: {
                Label("Delete all data", systemImage: "trash")
                    .foregroundStyle(hasData ? Theme.danger : Color.secondary)
            }
            .disabled(!hasData)
            .confirmationDialog("Delete all BenchVBT data?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete Everything", role: .destructive, action: deleteAll)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes all \(sets.count) sets from this iPhone and from BenchVBT on your Apple Watch, plus all \(bodyWeights.count) body-weight entries. Workouts and weights already saved to Apple Health stay there. It can't be undone — export a CSV first if you want a copy of your sets.")
            }
        } header: {
            Text("Data")
        } footer: {
            Text("The CSV has one row per set: date, lift, weight, reps, best and first-rep MCV, velocity loss, every rep's MCV and whether the last rep was all you had.")
        }
    }

    private var hasData: Bool { !sets.isEmpty || !bodyWeights.isEmpty }

    private func deleteAll() {
        let ids = sets.map(\.uuid)
        withAnimation {
            context.deleteSets(withIDs: ids)
            for entry in bodyWeights { context.delete(entry) }
        }
        try? context.save()
        sync.sendDeletion(ids)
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
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("BenchVBT").font(.headline)
                    Text("Velocity-based strength training").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 10) {
                aboutStep("applewatch", "Your watch's motion sensors measure how fast the bar moves on every rep.")
                aboutStep("gauge.with.needle", "As a set gets harder the bar slows. When speed drops past your threshold, that's your fatigue target: stop there, or keep going if you're chasing size.")
                aboutStep("chart.line.uptrend.xyaxis", "Moving the same weight faster over time means you're getting stronger — Trends shows you exactly that.")
            }
            .padding(.vertical, 4)

            LabeledContent("Version", value: appVersion)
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
