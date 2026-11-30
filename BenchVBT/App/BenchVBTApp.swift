import HealthKit
import SwiftData
import SwiftUI
import WatchKit

/// Receives "start a workout" launches from the iPhone app (HKHealthStore.startWatchApp).
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in
            await WatchSync.shared.waitUntilActivated()
            await SetSession.shared.startFromPhone()
        }
    }

    /// watchOS relaunched the app (after a crash or being killed) with its workout still
    /// active. Without this the session is orphaned: never ended, never saved to Health.
    func handleActiveWorkoutRecovery() {
        Task { @MainActor in
            await SetSession.shared.workout.recover()
        }
    }
}

@main
struct BenchVBTApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate
    @State private var session = SetSession.shared
    private let container: ModelContainer

    init() {
        do {
            container = try ModelContainer(for: BenchSet.self)
        } catch {
            fatalError("SwiftData store failed to open: \(error)")
        }
        SetSession.shared.attach(container)
        WatchSync.shared.activate(container: container)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    @Environment(SetSession.self) private var session

    var body: some View {
        TabView {
            NavigationStack { SetupView() }
            NavigationStack { HistoryView() }
            NavigationStack { SettingsView() }
        }
        .tabViewStyle(.verticalPage)
        .fullScreenCover(isPresented: Binding(get: { session.phase != .idle }, set: { _ in })) {
            LiveView()
                .interactiveDismissDisabled()
        }
    }
}
