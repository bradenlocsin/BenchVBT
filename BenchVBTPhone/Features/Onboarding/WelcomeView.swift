import HealthKit
import SwiftUI
import VBTCore

struct PrimaryAction: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 24)
            .padding(.vertical, 14).padding(.horizontal, 12)
            .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            .opacity(configuration.isPressed ? 0.68 : 1)
            .contentShape(Rectangle())
    }
}

struct WelcomeView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(PhoneSync.self) private var sync
    @State private var page = 0
    @State private var sample = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let titles = ["Welcome to Repvel", "Connect your watch", "Try your first set"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 6) {
                        ForEach(0..<3) { i in
                            Capsule().fill(i <= page ? Theme.accent : Color.secondary.opacity(0.2)).frame(height: 4)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Step \(page + 1) of 3")
                    Text(titles[page])
                        .tracking(-0.8)
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    if page == 0 {
                        Text("Feel when your bench slows down. See how the same weight moves next time.")
                            .font(.title3).foregroundStyle(Theme.muted)
                        ReportCard {
                            VStack(alignment: .leading, spacing: 10) {
                                AdaptiveStack(verticalSpacing: 4) {
                                    ReportLabel("Bench press", color: Theme.mint)
                                    Spacer(minLength: 0)
                                    ReportLabel("Sample")
                                }
                                SetHeadline(weight: 225, reps: 5, size: 42)
                                SetRepChart(mcvs: DemoData.sampleSpeeds, rackLine: 0.344, labelsAllBars: true,
                                            height: 128, targetRep: DemoData.live(speeds: DemoData.sampleSpeeds).firstTargetRep)
                                Label("Stronger buzz on rep 5", systemImage: "waveform")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.amber)
                            }
                        }
                    } else if page == 1 {
                        WatchSetupStatus()
                    } else {
                        Card {
                            VStack(alignment: .leading, spacing: 18) {
                                instruction("dumbbell.fill", "Choose your lift and weight", "Tap Start Set on your watch or start from Today on your iPhone.")
                                instruction("applewatch", "Feel each rep", "A short tap means Repvel counted a rep. For bench, hold still at lockout before you lower the bar.")
                                instruction("waveform", "Know the stronger buzz", "On bench and squat (beta), both this rep and the last two’s average must reach your chosen speed loss. Other lifts show speed only.")
                                instruction("checkmark.circle", "End the set", "Check the count, then use Fix last set if needed. End Workout on your watch when you finish training.")
                            }
                        }
                    }
                }
                .frame(maxWidth: 540, alignment: .leading)
                .padding(.horizontal, 22).padding(.vertical, 10)
            }
            .screenBackground()
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 6) {
                    Button {
                        if page == 2 { dismiss() }
                        else { withAnimation(reduceMotion ? nil : .snappy) { page += 1 } }
                    } label: {
                        Label(page == 2 ? "Go to Today" : "Continue", systemImage: "arrow.right")
                    }.buttonStyle(PrimaryAction()).accessibilityIdentifier("welcome.continue")
                    Button("Explore sample workout") { sample = true }
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                        .accessibilityIdentifier("welcome.sample")
                }.padding(.horizontal, 22).padding(.top, 8).background(Theme.canvas)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if page > 0 { Button("Back", systemImage: "chevron.left") { page -= 1 } }
                    else { BrandMark().frame(width: 27, height: 22) }
                }.sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .topBarTrailing) { Button("Skip") { dismiss() } }
            }
            .sheet(isPresented: $sample) { SampleWorkoutView() }
        }
    }

    private func instruction(_ icon: String, _ title: String, _ caption: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.accent).frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(caption).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

struct WatchSetupStatus: View {
    @Environment(PhoneSync.self) private var sync
    @Environment(\.scenePhase) private var phase
    @State private var access = HealthService.shared.workoutAccess
    @State private var error: String?
    private var health: HealthService { .shared }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                status(sync.isPaired, sync.isPaired ? "Watch paired" : "Pair an Apple Watch")
                if !sync.isPaired {
                    Text("Open the Watch app on this iPhone, tap Start Pairing and follow the prompts.")
                        .foregroundStyle(.secondary)
                }
                status(sync.isWatchAppInstalled, sync.isWatchAppInstalled ? "Repvel installed" : "Install Repvel on your watch")
                if !sync.isWatchAppInstalled {
                    Text("In the Watch app, open My Watch, scroll to Available Apps and tap Install next to Repvel.")
                        .foregroundStyle(.secondary)
                }
                Divider()
                status(access == .sharingAuthorized, "Workout access on iPhone")
                if !health.isAvailable {
                    Text("Apple Health is unavailable here.").foregroundStyle(.secondary)
                } else if access == .sharingDenied {
                    Text("In Health, open your profile, then Apps, Repvel and Workouts.").foregroundStyle(.secondary)
                } else if access == .notDetermined {
                    Button("Allow workout access") {
                        Task {
                            do { try await health.requestWorkoutAccess(); access = health.workoutAccess }
                            catch { self.error = error.localizedDescription }
                        }
                    }.disabled(!sync.ready)
                }
                Text("Your watch requests Health and motion access separately when you start. Body weight is optional.")
                    .font(.footnote).foregroundStyle(.secondary)
                if let error { Text(error).font(.footnote).foregroundStyle(Theme.warning) }
                Button("Check again", systemImage: "arrow.clockwise") { refresh() }
            }
        }
        .onChange(of: phase, initial: true) { _, current in if current == .active { refresh() } }
    }

    private func refresh() { sync.refreshIfActive(); access = health.workoutAccess }
    private func status(_ ready: Bool, _ title: String) -> some View {
        Label(title, systemImage: ready ? "checkmark.circle.fill" : "circle")
            .font(.headline).foregroundStyle(ready ? Theme.accent : .primary)
            .accessibilityValue(ready ? "Ready" : "Needs setup")
    }
}

struct SampleWorkoutView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var count = 0
    @State private var exercise = Exercise.benchPress
    @State private var share = false
    private var speeds: [Double] { Array(DemoData.sampleSpeeds.prefix(count)) }
    private var live: LiveSetState { DemoData.live(speeds: speeds, exercise: exercise) }
    private var record: SetRecord {
        SetRecord(date: .now, weightLb: exercise.defaultWeightLb, reps: count, repMCVs: speeds,
                  bestMCV: live.bestMCV, velocityLossPercent: live.dropPercent,
                  thresholdPercent: exercise.hasVelocityTargetBuzz ? 20 : nil, exercise: exercise,
                  measurement: SetMeasurement(build: "sample", exercise: exercise, sources: ["Sample"],
                                              target: TargetEvent(enabled: exercise.hasVelocityTargetBuzz, firstRep: live.firstTargetRep),
                                              detections: [], bootReferenceSeconds: 0))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("Lift", selection: $exercise) {
                        Text("Bench").tag(Exercise.benchPress)
                        Text("Overhead press").tag(Exercise.overheadPress)
                    }.pickerStyle(.segmented)
                    ReportCard {
                        VStack(alignment: .leading, spacing: 14) {
                            ReportLabel(exercise.name, color: Theme.mint)
                            SetHeadline(weight: live.weightLb, reps: count, size: 44)
                            if count == 0 {
                                Label(exercise.setupCue, systemImage: "applewatch")
                                    .frame(maxWidth: .infinity, minHeight: 135)
                            } else {
                                SetRepChart(mcvs: speeds,
                                            rackLine: exercise.hasVelocityTargetBuzz ? live.bestMCV.map { $0 * 0.8 } : nil,
                                            labelsAllBars: true, height: 135, targetRep: live.firstTargetRep)
                            }
                            if let rep = live.firstTargetRep {
                                Label("Target reached on rep \(rep)", systemImage: "waveform")
                                    .foregroundStyle(Theme.warning).font(.headline)
                                Text("On your watch, this is when you’d get the stronger buzz.")
                            } else {
                                Text(exercise.hasVelocityTargetBuzz ? "Each rep gives a tap. Try reaching 20% speed loss." :
                                        "Each rep gives a tap. Overhead press tracks speed only.")
                            }
                            Button(count == DemoData.sampleSpeeds.count ? "Replay" : "Simulate a rep") {
                                count = count == DemoData.sampleSpeeds.count ? 0 : count + 1
                            }.buttonStyle(PrimaryAction()).accessibilityIdentifier("sample.rep")
                            if count == DemoData.sampleSpeeds.count {
                                Button("Preview sample card", systemImage: "square.and.arrow.up") { share = true }
                                    .tint(Theme.mint).font(.subheadline.bold()).frame(minHeight: 44)
                            }
                        }
                    }
                    Text("Practice only. Nothing is saved to your history or Apple Health, and your watch stays idle.")
                        .font(.footnote).foregroundStyle(.secondary)
                }.padding()
            }
            .screenBackground()
            .navigationTitle("Sample workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onChange(of: exercise) { count = 0 }
            .sensoryFeedback(live.rackIt ? .warning : .selection, trigger: count)
            .sheet(isPresented: $share) { ShareSetSheet(record: record, records: [], sample: true) }
        }
    }
}
