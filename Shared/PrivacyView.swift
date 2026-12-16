import SwiftUI

/// Available offline on both devices, including when the phone is out of range.
struct PrivacyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                topic("Your training log", "Repvel uses wrist motion to count reps and estimate speed. It saves sets, corrections and settings on your devices and syncs training data between your paired Watch and iPhone. Repvel has no account or advertising service and does not send your training log to the developer.")
                topic("Apple Health", "With permission, Repvel can read workout, heart rate and active energy data and save workouts and active energy in Health. On iPhone you can also log body weight and choose whether to read or save it in Health. Manage permissions in Health and in your device’s privacy settings.")
                topic("What you share", "A Live Activity can show set details on your Lock Screen. You choose whether to export a card, CSV or diagnostic file. Anyone you send a file to may keep a copy. Apple and the developer receive feedback you submit through TestFlight. Keep health details out of feedback.")
                topic("Optional recordings", "Buffer last set temporarily holds wrist motion. Keeping a trace sends it to your paired iPhone. Each device keeps up to five traces. They expire after seven days and are removed when Repvel next checks them. You can delete them sooner in Settings. Record debug dump separately keeps up to ten calibration folders on your Watch.")
                topic("Removing data", "Your log stays on your devices until you remove it. In Repvel on iPhone, Settings → Delete all data clears sets, body weight entries and kept traces. Watch deletions can take time to sync. This leaves Health records, debug dumps and copies you shared or exported. Manage Health records in Health. To remove local debug dumps, delete the Watch app and its data.")
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding()
        }
        .navigationTitle("Privacy policy")
    }

    private func topic(_ title: String, _ description: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(description).fixedSize(horizontal: false, vertical: true)
        }
    }
}
