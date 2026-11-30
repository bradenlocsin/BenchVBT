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
                Spacer()
                Text(session.sourceLabel)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)

            Text("\(session.repCount)")
                .font(.system(size: 72, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.snappy, value: session.repCount)

            if let mcv = session.lastMCV {
                Text(String(format: "%.2f m/s", mcv))
                    .font(.title3.weight(.semibold).monospacedDigit())
            } else {
                Text(session.phase == .starting ? "Starting…" : session.exercise.setupCue)
                    .multilineTextAlignment(.center)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if let drop = session.dropPercent {
                Text(String(format: "−%.0f%% vs best", drop))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(dropColor(drop))
            }

            if session.rackIt {
                Text("TARGET HIT")
                    .font(.headline.weight(.black))
                    .foregroundStyle(.white)
                    .padding(.top, 2)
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
        .background(session.rackIt ? Color.red.opacity(0.45) : Color.clear)
        .animation(.easeInOut(duration: 0.2), value: session.rackIt)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func dropColor(_ drop: Double) -> Color {
        if drop >= session.thresholdPercent { return .red }
        if drop >= session.thresholdPercent * 0.6 { return .yellow }
        return .green
    }
}
