import SwiftData
import SwiftUI

/// One shipped version of the app and what changed in it. Newest first in `UpdateLog.releases`.
struct AppRelease: Identifiable {
    enum Kind {
        case new, improved, fixed, known

        var label: String {
            switch self {
            case .new: "New"
            case .improved: "Improved"
            case .fixed: "Fixed"
            case .known: "Known issue"
            }
        }

        var symbol: String {
            switch self {
            case .new: "sparkles"
            case .improved: "arrow.up.circle"
            case .fixed: "wrench.and.screwdriver"
            case .known: "exclamationmark.triangle"
            }
        }

        var tint: Color {
            switch self {
            case .new: Theme.accent
            case .improved: Theme.accentSecondary
            case .fixed: Theme.positive
            case .known: Theme.warning
            }
        }
    }

    struct Change: Identifiable {
        let id = UUID()
        let kind: Kind
        let text: String
    }

    let version: String
    let changes: [Change]

    var id: String { version }
}

enum UpdateLog {
    /// Add a new entry at the top for every version bump (MARKETING_VERSION in project.yml).
    static let releases: [AppRelease] = [
        AppRelease(version: "1.7.1", changes: [
            .init(kind: .new, text: "Drag your share card to tilt it. Let go to bring it back to center."),
            .init(kind: .improved, text: "Story images now center the set report with room for captions and controls."),
            .init(kind: .improved, text: "Look for the three rising bars on your iPhone and Apple Watch.")
        ]),
        AppRelease(version: "1.7", changes: [
            .init(kind: .new, text: "Welcome to Repvel. Your sets, settings and watch pairing carry over."),
            .init(kind: .new, text: "Fix a missed rep, failed attempt, extra detection or spotted rep on either device. Your measured speeds are preserved."),
            .init(kind: .improved, text: "Compare the first rep with your previous day at the same weight. Tap a weight to enter it directly."),
            .init(kind: .new, text: "Celebrate personal records, share a set card or explore a sample workout from Settings."),
            .init(kind: .fixed, text: "History remembers when you reached your speed-loss target. Sensor fallback keeps earlier reps and an interrupted save can be retried.")
        ]),
        AppRelease(version: "1.6", changes: [
            .init(kind: .new, text: "Curls can be logged as one arm or both arms. Pick it with the new switch under the lift on your watch or the Today screen. One-arm curls get their own 1RM, PRs and trends, so they don't drag down your two-arm numbers, and each remembers its own weight. Enter the weight one arm moved."),
            .init(kind: .new, text: "Logged a curl set the wrong way? Open it in History and flip \"One arm at a time\"."),
            .init(kind: .fixed, text: "Overhead press reps where you held the lockout no longer read slower than they were."),
        ]),
        AppRelease(version: "1.5.1", changes: [
            .init(kind: .fixed, text: "Ending the workout on your watch now closes the Lock Screen and Dynamic Island card. The rest clock also stops at 45 minutes instead of counting forever."),
            .init(kind: .fixed, text: "If a workout failed to start, later sets could get stuck tracking at the lower 100 Hz rate until you ended the workout. The watch now clears it and tries again."),
            .init(kind: .improved, text: "When a set does fall back to 100 Hz, the watch says why."),
        ]),
        AppRelease(version: "1.5", changes: [
            .init(kind: .new, text: "Your set on the Lock Screen and Dynamic Island (beta): live reps and speed with an End Set button, then a rest timer with ±5 lb and Start for your next set. Turn it off in Settings."),
            .init(kind: .new, text: "T-Bar Row is now a lift you can track (beta)."),
            .init(kind: .fixed, text: "A curl that stalls partway up and then finishes now counts as one rep instead of being missed."),
            .init(kind: .fixed, text: "Settling under the lat pulldown pad no longer counts as an extra rep."),
            .init(kind: .fixed, text: "One-arm preacher curls no longer miss reps."),
            .init(kind: .known, text: "The Lock Screen card can only appear while the iPhone app is open. If you start from your watch with the app closed, open it once and the card stays up for the rest of the workout."),
        ]),
        AppRelease(version: "1.4", changes: [
            .init(kind: .new, text: "Log a tested max from History ▸ +. Your 1RM estimate leans on it most right after the test, and less as weeks pass."),
            .init(kind: .improved, text: "Projected 1RM now expects slower gains the stronger you already are for your body weight, and a little slower for upper-body lifts."),
            .init(kind: .improved, text: "After a month or more away from a lift, its projection starts fresh instead of following your old trend."),
        ]),
        AppRelease(version: "1.3", changes: [
            .init(kind: .new, text: "Estimated 1RM now shows a likely range, based on your reps, how slow your last reps got, and your load–velocity profile when it can be trusted."),
            .init(kind: .new, text: "Projected 1RM 4 and 12 weeks out on Trends, once you have 4+ weeks and 6+ sessions of a lift. A projection, not a promise."),
            .init(kind: .new, text: "A \"Last rep was all I had\" switch on each set teaches the estimate how slow your own last rep gets."),
            .init(kind: .fixed, text: "Curl, pulldown and row no longer show inflated 1RMs."),
            .init(kind: .fixed, text: "Shaking out your arm before curls no longer counts as reps."),
            .init(kind: .improved, text: "Overhead press and pulldown speeds are steadier from rep to rep, and slow grinding reps are no longer dropped."),
            .init(kind: .fixed, text: "Deleted sets no longer come back after syncing."),
            .init(kind: .fixed, text: "Changing the velocity-loss target on your watch now sticks, and syncs to your iPhone."),
            .init(kind: .fixed, text: "If your workout is ended from Control Center mid-set, the set is now saved."),
            .init(kind: .improved, text: "Sensor problems now show on the watch during the set, not after."),
            .init(kind: .improved, text: "The watch setup screen scrolls on smaller watches."),
            .init(kind: .fixed, text: "Ending a set from your iPhone while the watch is still starting it now works."),
            .init(kind: .fixed, text: "\"Last rep was all I had\" now stays set after your watch syncs."),
            .init(kind: .improved, text: "The watch's tracker now follows the bench weight you use most, not only 225."),
            .init(kind: .new, text: "CSV export now includes which lift each set was."),
            .init(kind: .improved, text: "Delete all data now removes body-weight entries too, and says exactly what it deletes."),
            .init(kind: .improved, text: "Every iPhone screen stays readable at the largest text sizes, and VoiceOver reads more of both apps."),
            .init(kind: .improved, text: "If the app ever can't open your saved data, it now says so instead of crashing, and leaves your data untouched."),
        ]),
        AppRelease(version: "1.2", changes: [
            .init(kind: .new, text: "Row (barbell or dumbbell) is now a lift you can track."),
            .init(kind: .new, text: "This update log."),
            .init(kind: .fixed, text: "The weight you pick on your iPhone now carries over to your watch when you start a set from the phone."),
            .init(kind: .fixed, text: "End Set on your iPhone now ends the set on your watch, and tells you if the watch hasn't responded."),
            .init(kind: .improved, text: "Reps now show up on your iPhone as you do them, not only after the set."),
            .init(kind: .fixed, text: "Overhead press and lat pulldown no longer undercount when you do reps back to back without pausing."),
            .init(kind: .improved, text: "Bar speed stays more consistent across long sets with no pauses between reps."),
            .init(kind: .improved, text: "RACK IT is now TARGET HIT. The buzz marks your velocity-loss target, which usually leaves a few reps in the tank, not your last rep."),
            .init(kind: .fixed, text: "One badly measured rep no longer sets off the target buzz. It now needs your last two reps to have slowed down."),
            .init(kind: .improved, text: "The target buzz is on for bench and squat. Other lifts show speed only until their readings are steady enough."),
            .init(kind: .known, text: "Curls can count an extra rep if you shake your arm out before starting."),
        ]),
        AppRelease(version: "1.1", changes: [
            .init(kind: .new, text: "iPhone companion app: history, trends, body weight and CSV export."),
            .init(kind: .new, text: "Start a set and follow it live from your iPhone."),
        ]),
        AppRelease(version: "1.0", changes: [
            .init(kind: .new, text: "Rep-by-rep bar speed on Apple Watch, with a speed-loss buzz when your set slows past your threshold."),
        ]),
    ]

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    static var current: AppRelease? { releases.first { $0.version == currentVersion } }

    static let lastSeenKey = "updateLog.lastSeenVersion"
}

// MARK: - Views

struct UpdateLogView: View {
    var body: some View {
        List {
            ForEach(UpdateLog.releases) { release in
                Section {
                    ForEach(release.changes) { UpdateLogRow(change: $0) }
                } header: {
                    HStack {
                        Text("Version \(release.version)")
                        if release.version == UpdateLog.currentVersion {
                            Text("CURRENT")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Theme.accent.opacity(0.2), in: Capsule())
                                .foregroundStyle(Theme.accent)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Update log")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct UpdateLogRow: View {
    let change: AppRelease.Change

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: change.kind.symbol)
                .foregroundStyle(change.kind.tint)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(change.kind.label.uppercased())
                    .font(.eyebrow)
                    .foregroundStyle(change.kind.tint)
                Text(change.text)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// Shown once after the app updates to a version that has an update-log entry.
struct WhatsNewSheet: View {
    let release: AppRelease
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(release.changes) { UpdateLogRow(change: $0) }
                } footer: {
                    Text("You can find every version's changes in Settings › Update log.")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("What's new in \(release.version)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

extension View {
    /// Presents `WhatsNewSheet` once per version that has an update-log entry.
    func whatsNewOnUpdate() -> some View { modifier(WhatsNewModifier()) }
}

private struct WhatsNewModifier: ViewModifier {
    @AppStorage(UpdateLog.lastSeenKey) private var lastSeen = ""
    @State private var release: AppRelease?
    @State private var welcome = false
    @Environment(\.modelContext) private var context

    func body(content: Content) -> some View {
        content
            .onAppear {
                let current = UpdateLog.currentVersion
                #if DEBUG
                let args = ProcessInfo.processInfo.arguments
                if args.contains("-tab") || (DemoData.isRequested &&
                    !args.contains("-firstLaunch") && !args.contains("-upgrade") && !args.contains("-repeatLaunch")) { return }
                #endif
                guard lastSeen != current else { return }
                let hasHistory = ((try? context.fetchCount(FetchDescriptor<BenchSet>())) ?? 0) > 0
                if lastSeen.isEmpty && !hasHistory {
                    welcome = true
                } else {
                    release = UpdateLog.current
                    lastSeen = current
                }
            }
            .fullScreenCover(isPresented: $welcome, onDismiss: { lastSeen = UpdateLog.currentVersion }) {
                WelcomeView()
            }
            .sheet(item: $release) { WhatsNewSheet(release: $0) }
    }
}
