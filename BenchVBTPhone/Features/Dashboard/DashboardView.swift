import SwiftData
import SwiftUI
import VBTCore

/// Landing screen: the latest session at a glance.
struct DashboardView: View {
    @Query(sort: \BenchSet.date, order: .reverse) private var sets: [BenchSet]
    @Environment(PhoneSync.self) private var sync
    @AppStorage(PhoneSettingsKeys.threshold) private var threshold: Double = 20
    @AppStorage(PhoneSettingsKeys.mvt) private var benchMVT: Double = OneRepMax.benchMVT

    @State private var path: [BenchSet] = []
    @State private var handledLaunchArgs = false
    @State private var demoEnded = false
    @State private var sample = false
    @State private var smallScreen = false
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var compact: Bool { smallScreen && textSize <= .large }
    @Environment(\.scenePhase) private var scenePhase
    private var live: LiveSetState? { sync.live ?? (demoEnded ? nil : DashboardStartCard.demoLive) }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: compact ? 12 : Theme.sectionSpacing) {
                        if let live {
                            DashboardLiveCard(live: live)
                        } else {
                            if let issue = sync.saveIssue {
                                Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning).font(.subheadline)
                            }
                            if let error = sync.syncIssue {
                                Button { sync.retrySync() } label: {
                                    Label("\(error) · Retry Sync", systemImage: "arrow.clockwise")
                                }.font(.subheadline)
                            }
                            if let session = Analytics.days(sets).first, let latest = session.sets.last {
                                let today = Calendar.current.isDateInToday(session.day)
                                if !today { DashboardStartCard(history: sets) }
                                let prior = TrainingComparison.previous(exercise: latest.exercise, weight: latest.weightLb,
                                                                        before: latest.date, history: sets.filter {
                                                                            $0.exercise == latest.exercise && $0.weightLb == latest.weightLb
                                                                        }.map(\.record))
                                NavigationLink(value: latest) {
                                    SetReport(metrics: SetVelocityMetrics(set: latest, fallbackThreshold: threshold), previous: prior, compact: compact)
                                }
                                .buttonStyle(DashboardCardButtonStyle())
                                .accessibilityIdentifier("today.latest")
                                if today { DashboardStartCard(history: sets, compact: compact).id("nextSet") }
                                DashboardSessionCard(session: session, estimate: Analytics.sessionEstimate(
                                    session, among: sets, benchMVT: benchMVT))
                                DashboardWeekCard(sets: sets)
                                sessionSets(session)
                            } else {
                                DashboardStartCard(history: sets)
                                if !DemoData.isRequested {
                                    Button { sample = true } label: {
                                        ReportCard {
                                            HStack(spacing: 12) {
                                                VStack(alignment: .leading, spacing: 10) {
                                                    ReportLabel("Practice", color: Theme.mint)
                                                    Text("Explore sample workout").font(.headline)
                                                    Text("Try the rep counter and speed cue without saving a set.")
                                                        .font(.footnote).foregroundStyle(Theme.mist)
                                                }
                                                Spacer(minLength: 0)
                                                Image(systemName: "play.circle").font(.largeTitle).foregroundStyle(Theme.mint)
                                            }.multilineTextAlignment(.leading)
                                        }
                                    }.buttonStyle(DashboardCardButtonStyle())
                                }
                            }
                            if sync.ready && !DemoData.isRequested {
                                DashboardSyncStatus().frame(maxWidth: .infinity).padding(.top, 4)
                            }
                        }
                    }
                    .padding(.horizontal, Theme.screenPadding)
                    .padding(.bottom, 24)
                }
                .onGeometryChange(for: Bool.self) { $0.size.width < 390 || $0.size.height < 594 } action: { smallScreen = $0 }
                .defaultScrollAnchor(ProcessInfo.processInfo.arguments.contains("-scrollBottom") ? .bottom : .top)
                .screenBackground()
                .safeAreaInset(edge: .bottom) {
                    if live != nil {
                        VStack(spacing: 8) {
                            if let error = sync.endError { Text(error).font(.footnote).foregroundStyle(Theme.warning) }
                            Button {
                                if DemoData.isRequested { demoEnded = true }
                                else { sync.endSetOnWatch() }
                            } label: {
                                Label(sync.isEnding ? "Ending set…" : "End Set", systemImage: "stop.fill")
                            }
                            .buttonStyle(PrimaryAction()).disabled(sync.isEnding)
                            .accessibilityIdentifier("live.end")
                        }.padding(.horizontal).padding(.vertical, 10).background(.regularMaterial)
                    }
                }
                .onChange(of: scenePhase, initial: true) { _, phase in if phase == .active { sync.pingWatch() } }
                .sheet(isPresented: $sample) { SampleWorkoutView() }
                .navigationTitle(live == nil ? "Today" : "Live set")
                .navigationSubtitle(live == nil ? Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()) : "")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        BrandMark().frame(width: 26, height: 21)
                    }.sharedBackgroundVisibility(.hidden)
                    if live == nil, let latest = sets.first, Calendar.current.isDateInToday(latest.date) {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                withAnimation(reduceMotion ? nil : .snappy) { reader.scrollTo("nextSet", anchor: .top) }
                            } label: {
                                HStack(spacing: 4) {
                                    Text("Next set").font(.subheadline.weight(.semibold))
                                    Image(systemName: "arrow.down").font(.footnote.bold())
                                }
                            }.accessibilityIdentifier("today.next")
                        }
                    }
                }
                .navigationDestination(for: BenchSet.self) { SetDetailView(set: $0) }
                .refreshable {
                    sync.requestFullHistory()
                    try? await Task.sleep(for: .seconds(1))
                }
                .onAppear(perform: handleLaunchArgs)
            }
        }
    }

    private var latestVelocitySet: BenchSet? { sets.first { !$0.repMCVs.isEmpty } }

    // MARK: Session sets

    private func sessionSets(_ session: WorkoutDay) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: Calendar.current.isDateInToday(session.day) ? "Today's sets" : "Session sets")
            Card(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(session.sets.reversed().enumerated()), id: \.element.id) { i, set in
                        if i > 0 { Divider().padding(.leading, Theme.cardPadding) }
                        NavigationLink(value: set) {
                            HStack(spacing: 10) {
                                HistorySetRow(set: set, threshold: threshold)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, Theme.cardPadding)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: Screenshot hooks

    /// `-openSet latest|manual` pushes a set detail on launch (for screenshots).
    private func handleLaunchArgs() {
        guard DemoData.isRequested, !handledLaunchArgs else { return }
        handledLaunchArgs = true
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-openSet"), i + 1 < args.count else { return }
        let target: BenchSet? = args[i + 1] == "manual" ? sets.first(where: \.isManualEntry) : latestVelocitySet
        if let target { path = [target] }
    }
}

/// Subtle press feedback for tappable cards.
struct DashboardCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}
