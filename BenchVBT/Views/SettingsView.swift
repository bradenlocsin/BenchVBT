import SwiftUI
import VBTCore

struct SettingsView: View {
    @Environment(SetSession.self) private var session
    @AppStorage(SettingsKeys.threshold) private var threshold: Double = 20
    @AppStorage(SettingsKeys.debugDump) private var debugDump = false
    @State private var latestDump: URL?
    @AppStorage(SettingsKeys.traceBuffer) private var bufferTrace = false
    @State private var traceIDs: [UUID] = []

    var body: some View {
        List {
            Section {
                Stepper(value: $threshold, in: ThresholdSync.range, step: 1) {
                    Text("\(Int(threshold))%")
                        .font(.system(.title3, design: .rounded, weight: .semibold).monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.68).foregroundStyle(WatchPalette.mint)
                }
                // Tell the phone, so its older value doesn't overwrite this on the next launch.
                .onChange(of: threshold) { _, new in WatchSync.shared.pushThreshold(new) }
            } header: {
                Text("Speed loss target")
            } footer: {
                Text("Stronger buzz for bench and squat (beta). Other lifts show speed only.")
            }

            Section {
                Toggle("Buffer last set", isOn: $bufferTrace)
                    .onChange(of: bufferTrace) { _, on in if !on { session.discardBuffer() } }
                ForEach(traceIDs, id: \.self) { id in
                    if let trace = TraceStore.load(id) {
                        Text("\(trace.set.exercise.shortName) · \(trace.keptAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption2)
                        Button("Resend to iPhone") { WatchSync.shared.sendTrace(id) }
                        Button("Delete trace", role: .destructive) {
                            WatchSync.shared.deleteTrace(id)
                            traceIDs = TraceStore.prune()
                        }
                    }
                }
            } header: { Text("Optional diagnostics") } footer: {
                Text("Temporarily holds wrist motion until the next set. Keep trace saves it and queues it for your paired phone. Up to five kept traces expire after seven days.")
            }

            Section {
                Toggle("Record debug dump", isOn: $debugDump)
                if let latestDump {
                    Text(latestDump.lastPathComponent)
                        .font(.caption2.monospaced())
                    ShareLink(item: latestDump.appending(path: "reps.csv")) {
                        Label("Share reps.csv", systemImage: "square.and.arrow.up")
                    }
                }
            } header: {
                Text("Calibration")
            } footer: {
                Text("Saves raw vertical accel + rep boundaries for each set. Pull with ./pull-debug.sh on your Mac.")
            }
            NavigationLink("Privacy policy") { PrivacyView() }
        }
        .navigationTitle("Settings")
        .onAppear { latestDump = DebugRecorder.latestDump(); traceIDs = TraceStore.prune() }
        .onChange(of: session.lastDebugDump) { _, new in latestDump = new }
    }
}
