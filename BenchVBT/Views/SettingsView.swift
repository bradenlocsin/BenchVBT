import SwiftUI
import VBTCore

struct SettingsView: View {
    @Environment(SetSession.self) private var session
    @AppStorage(SettingsKeys.threshold) private var threshold: Double = 20
    @AppStorage(SettingsKeys.debugDump) private var debugDump = false
    @State private var latestDump: URL?

    var body: some View {
        List {
            Section {
                Stepper(value: $threshold, in: ThresholdSync.range, step: 1) {
                    VStack(alignment: .leading) {
                        Text("\(Int(threshold))%").font(.title3.monospacedDigit())
                        Text("speed drop that buzzes").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                // Tell the phone, so its older value doesn't overwrite this on the next launch.
                .onChange(of: threshold) { _, new in WatchSync.shared.pushThreshold(new) }
            } header: {
                Text("Velocity-loss target")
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
        }
        .navigationTitle("Settings")
        .onAppear { latestDump = DebugRecorder.latestDump() }
        .onChange(of: session.lastDebugDump) { _, new in latestDump = new }
    }
}
