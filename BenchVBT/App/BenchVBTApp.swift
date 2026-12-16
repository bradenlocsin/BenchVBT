import HealthKit
import SwiftData
import SwiftUI
import VBTCore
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
        #if DEBUG && targetEnvironment(simulator)
        if let scene = WatchExample.scene {
            container = try! ModelContainer(for: BenchSet.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            storeError = nil
            if scene == "saved" { SetSession.shared.previewSaved(WatchExample.record, in: container.mainContext) }
            return
        }
        #endif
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
                Group {
                    #if DEBUG && targetEnvironment(simulator)
                    if let scene = WatchExample.scene {
                        WatchExample(scene: scene).allowsHitTesting(false)
                    } else {
                        RootView()
                    }
                    #else
                    RootView()
                    #endif
                }.environment(session)
            }
        }
        .modelContainer(container)
    }
}

#if DEBUG && targetEnvironment(simulator)
/// Layout checks on small watches. No sensors, HealthKit, sync or disk-backed history.
struct WatchExample: View {
    static var scene: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-watchExample"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static let speeds = [0.45, 0.42, 0.40, 0.36, 0.28]
    static let record = SetRecord(date: .now, weightLb: 225, reps: 5, repMCVs: speeds, bestMCV: 0.45, thresholdPercent: 20)
    let scene: String

    var body: some View {
        switch scene {
        case "saved", "setup": RootView()
        case "fix": CorrectionSheet(record: Self.record, onSave: { _ in })
        case "settings": NavigationStack { SettingsView() }
        default:
            let lift: Exercise = scene == "ohp" ? .overheadPress : .benchPress
            let speeds = scene == "ready" ? [] : Self.speeds
            let hit = TargetEvent.replay(speeds, threshold: 20, exercise: lift).firstRep
            let live = LiveSetState(phase: .running, weightLb: lift.defaultWeightLb, repCount: speeds.count,
                                    lastMCV: speeds.last, bestMCV: speeds.max(), dropPercent: speeds.last.map { VelocityLoss.percent(best: 0.45, current: $0) },
                                    rackIt: hit != nil, repMCVs: speeds, exercise: lift, firstTargetRep: hit)
            WatchSetReadout(live: live, statusMessage: scene == "backup" ? "Backup sensor · 100 Hz" : nil, endSet: {})
        }
    }
}
#endif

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
