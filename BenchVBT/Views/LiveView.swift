import SwiftData
import SwiftUI
import VBTCore

struct LiveView: View {
    @Environment(SetSession.self) private var session
    @Environment(\.modelContext) private var context

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("\(Int(session.weightLb)) lb · \(session.exercise.shortName)")
                    .accessibilityLabel("\(Int(session.weightLb)) pounds, \(session.exercise.name)")
                Spacer()
                Text(session.sourceLabel)
                    .accessibilityLabel("Sensor rate \(session.sourceLabel)")
            }
            .font(.caption2)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(.secondary)

            // Mid-set problems (workout failed, fell back to 100 Hz, motion error) — without
            // this the lifter only finds out after the set.
            if let msg = session.statusMessage {
                Label(msg, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityLabel("Warning: \(msg)")
            }

            Text("\(session.repCount)")
                .font(.system(size: 72, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
                .animation(.snappy, value: session.repCount)
                .accessibilityLabel("Reps")
                .accessibilityValue("\(session.repCount)")
                .accessibilityAddTraits(.updatesFrequently)

            if let mcv = session.lastMCV {
                Text(String(format: "%.2f m/s", mcv))
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityLabel("Last rep speed")
                    .accessibilityValue(String(format: "%.2f meters per second", mcv))
            } else {
                Text(session.phase == .starting ? "Starting…" : session.exercise.setupCue)
                    .multilineTextAlignment(.center)
                    .font(.footnote)
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(.secondary)
            }

            if let drop = session.dropPercent {
                Text(String(format: "−%.0f%% vs best", drop))
                    .font(.footnote.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(dropColor(drop))
                    .accessibilityLabel("Speed drop from best rep")
                    .accessibilityValue(String(format: "%.0f percent, target %.0f", drop, session.thresholdPercent))
            }

            if session.rackIt {
                Text("TARGET HIT")
                    .font(.headline.weight(.black))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(.white)
                    .padding(.top, 2)
                    .accessibilityLabel("Target hit. Your set has slowed to your velocity-loss target.")
            }

            Spacer(minLength: 4)

            Button {
                session.endSet(context: context)
            } label: {
                Text("End Set").frame(maxWidth: .infinity)
            }
            .tint(.red)
            .disabled(session.phase != .running)
        }
        .padding(.horizontal, 4)
        // One screen, no scrolling mid-set: let text grow, but not past where it still fits.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .background(session.rackIt ? Color.red.opacity(0.45) : Color.clear)
        .animation(.easeInOut(duration: 0.2), value: session.rackIt)
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: session.rackIt) { _, hit in
            if hit {
                AccessibilityNotification.Announcement("Target hit").post()
            }
        }
    }

    private func dropColor(_ drop: Double) -> Color {
        if drop >= session.thresholdPercent { return .red }
        if drop >= session.thresholdPercent * 0.6 { return .yellow }
        return .green
    }
}
