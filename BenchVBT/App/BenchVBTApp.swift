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
    /// If the store didn't open no set can run, so just end it.
    func handleActiveWorkoutRecovery() {
        Task { @MainActor in
            let workout = SetSession.shared.workout
            await workout.recover()
            if !SetSession.shared.hasStore { await workout.end() }
        }
    }
}

@main
struct BenchVBTApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate
    @State private var session = SetSession.shared
    private let container: ModelContainer
    private let storeError: String?

    init() {
        (container, storeError) = DataStore.open(BenchSet.self)
        guard storeError == nil else { return }
        SetSession.shared.attach(container)
        WatchSync.shared.activate(container: container)
    }

    var body: some Scene {
        WindowGroup {
            if let storeError {
                StoreErrorView(detail: storeError)
            } else {
                RootView()
                    .environment(session)
            }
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
