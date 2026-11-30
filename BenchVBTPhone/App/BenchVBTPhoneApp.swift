import SwiftData
import SwiftUI

@main
struct BenchVBTPhoneApp: App {
    private let container: ModelContainer
    private let storeError: String?

    init() {
        (container, storeError) = DataStore.open(BenchSet.self, BodyWeightEntry.self)
        guard storeError == nil else { return }
        DemoData.loadIfRequested(into: container.mainContext)
        PhoneSync.shared.activate(container: container)
    }

    var body: some Scene {
        WindowGroup {
            if let storeError {
                StoreErrorView(detail: storeError)
            } else {
                RootTabView()
                    .environment(PhoneSync.shared)
                    .tint(Theme.accent)
            }
        }
        .modelContainer(container)
    }
}

enum AppTab: String, Hashable {
    case today, history, trends, body, settings

    /// `-tab history` on the command line opens that tab (handy for screenshots).
    static var launchTab: AppTab {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-tab"), i + 1 < args.count else { return .today }
        return AppTab(rawValue: args[i + 1]) ?? .today
    }
}

struct RootTabView: View {
    @State private var tab = AppTab.launchTab

    var body: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: "gauge.with.dots.needle.67percent", value: AppTab.today) {
                DashboardView()
            }
            Tab("History", systemImage: "list.bullet.rectangle.portrait", value: AppTab.history) {
                HistoryView()
            }
            Tab("Trends", systemImage: "chart.xyaxis.line", value: AppTab.trends) {
                TrendsView()
            }
            Tab("Body", systemImage: "scalemass", value: AppTab.body) {
                BodyWeightView()
            }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                SettingsView()
            }
        }
        .whatsNewOnUpdate()
    }
}
