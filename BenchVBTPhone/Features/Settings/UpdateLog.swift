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
            .init(kind: .new, text: "Rep-by-rep bar speed on Apple Watch, with a RACK IT buzz when your set slows past your threshold."),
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

    func body(content: Content) -> some View {
        content
            .onAppear {
                let current = UpdateLog.currentVersion
                guard lastSeen != current else { return }
                // Also shown when the key is empty: today that's testers updating from 1.1,
                // which had no log.
                let isScreenshotRun = ProcessInfo.processInfo.arguments.contains("-tab")
                if !isScreenshotRun, let r = UpdateLog.current { release = r }
                lastSeen = current
            }
            .sheet(item: $release) { WhatsNewSheet(release: $0) }
    }
}
