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

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                    DashboardStartCard()
                    if let session = Analytics.days(sets).first {
                        DashboardHeroCard(session: session,
                                          estimate: Analytics.sessionEstimate(session, among: sets, benchMVT: benchMVT)?.estimate)
                        if let latest = session.sets.last(where: { !$0.repMCVs.isEmpty }) ?? latestVelocitySet {
                            NavigationLink(value: latest) {
                                DashboardLatestSetCard(set: latest, threshold: threshold)
                            }
                            .buttonStyle(DashboardCardButtonStyle())
                        }
                        DashboardWeekCard(sets: sets)
                        sessionSets(session)
                    } else {
                        emptyState
                    }
                    DashboardSyncStatus()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                }
                .padding(.horizontal, Theme.screenPadding)
                .padding(.bottom, 24)
            }
            .defaultScrollAnchor(ProcessInfo.processInfo.arguments.contains("-scrollBottom") ? .bottom : .top)
            .screenBackground()
            .navigationTitle("Today")
            .navigationSubtitle(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
            .navigationDestination(for: BenchSet.self) { SetDetailView(set: $0) }
            .refreshable {
                sync.requestFullHistory()
                try? await Task.sleep(for: .seconds(1))
            }
            .onAppear(perform: handleLaunchArgs)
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

    // MARK: Empty

    private var emptyState: some View {
        Card {
            VStack(spacing: 8) {
                EmptyStateView(title: "Your first set starts on the watch",
                               message: "Record a set with BenchVBT on Apple Watch and the bar speed of every rep lands here.")
                VStack(alignment: .leading, spacing: 14) {
                    step(1, "Open BenchVBT on Apple Watch", "applewatch")
                    step(2, "Set the weight, start the set and lift", "figure.strengthtraining.traditional")
                    step(3, "Save — reps sync to your iPhone", "iphone.radiowaves.left.and.right")
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
        }
        .padding(.top, 8)
    }

    private func step(_ n: Int, _ text: String, _ symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 36, height: 36)
                .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(text).font(.subheadline)
            Spacer(minLength: 0)
        }
        .accessibilityLabel("Step \(n): \(text)")
    }

    // MARK: Screenshot hooks

    /// `-openSet latest|manual` pushes a set detail on launch (for screenshots).
    private func handleLaunchArgs() {
        guard !handledLaunchArgs else { return }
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
