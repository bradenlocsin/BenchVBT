import SwiftData
import SwiftUI
import VBTCore

struct LiveView: View {
    @Environment(SetSession.self) private var session
    @Environment(\.modelContext) private var context

    var body: some View {
        WatchSetReadout(live: session.liveState, sourceLabel: session.sourceLabel, statusMessage: session.statusMessage) {
            session.endSet(context: context)
        }
    }
}

struct WatchSetReadout: View {
    let live: LiveSetState
    var sourceLabel = ""
    var statusMessage: String?
    var endSet: () -> Void

    private var exercise: Exercise { live.exercise ?? .benchPress }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("\(LiftLoad.label(live.weightLb)) lb · \(exercise.shortName)")
                    .accessibilityLabel("\(LiftLoad.label(live.weightLb)) pounds, \(exercise.name)")
                if !sourceLabel.isEmpty { Spacer(); Text(sourceLabel) }
            }
            .font(.system(.caption2, design: .rounded, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(WatchPalette.mint)

            // Mid-set problems (workout failed, fell back to 100 Hz, motion error) — without
            // this the lifter only finds out after the set.
            if let msg = statusMessage {
                Label(msg, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityLabel("Warning: \(msg)")
            }

            Text("\(live.repCount)")
                .font(.system(size: live.targetRep == nil ? 60 : 49, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
                .animation(.snappy, value: live.repCount)
                .accessibilityLabel("Reps")
                .accessibilityValue("\(live.repCount)")
                .accessibilityAddTraits(.updatesFrequently)

            if let mcv = live.lastMCV {
                Text(String(format: "%.2f m/s", mcv))
                    .font(.system(.title3, design: .rounded, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityLabel("Last rep speed")
                    .accessibilityValue(String(format: "%.2f meters per second", mcv))
            } else {
                Text(live.phase == .starting ? "Starting…" : exercise.setupCue)
                    .multilineTextAlignment(.center)
                    .font(.footnote)
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(.secondary)
            }

            if let drop = live.dropPercent {
                Text(String(format: "−%.0f%% vs best", drop))
                    .font(.footnote.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(WatchPalette.muted)
                    .accessibilityLabel("Speed drop from best rep")
                    .accessibilityValue(String(format: "%.0f percent", drop))
            }

            if let rep = live.targetRep {
                Text("Target · rep \(rep)")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(WatchPalette.amber)
                    .padding(.top, 2)
                    .accessibilityLabel("Speed target reached on rep \(rep)")
            }

            Spacer(minLength: 4)

            Button(action: endSet) {
                Text("End Set").frame(maxWidth: .infinity)
            }
            .buttonStyle(WatchSetButton())
            .disabled(live.phase != .running)
        }
        .padding(.horizontal, 4)
        // One screen, no scrolling mid-set: let text grow, but not past where it still fits.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .background {
            RadialGradient(colors: [(live.targetRep == nil ? WatchPalette.mint : WatchPalette.amber).opacity(0.115), .black],
                           center: .topTrailing, startRadius: 0, endRadius: 195).ignoresSafeArea()
        }
        .animation(.easeInOut(duration: 0.2), value: live.targetRep != nil)
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: live.targetRep != nil) { _, hit in
            if hit {
                AccessibilityNotification.Announcement("Target hit").post()
            }
        }
    }
}
