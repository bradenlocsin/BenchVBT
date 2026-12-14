import SwiftData
import SwiftUI

/// Opens the on-device SwiftData store without crashing when it can't be opened.
///
/// Why: both apps used to `fatalError` here. If a future update ever ships a model change that
/// SwiftData can't migrate automatically, that would crash on every launch with no way out
/// short of deleting the app (and the user's history with it). Instead the app opens with an
/// empty in-memory store, shows `StoreErrorView`, and leaves the file on disk untouched so a
/// fixed update can still open it. Sync stays off in that state so nothing empty is sent out.
enum DataStore {
    static func open(_ types: any PersistentModel.Type...) -> (container: ModelContainer, error: String?) {
        let schema = Schema(types)
        do {
            return (try ModelContainer(for: schema), nil)
        } catch {
            let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            // An in-memory store with a valid schema can't fail to open.
            let fallback = try! ModelContainer(for: schema, configurations: memory)
            return (fallback, String(describing: error))
        }
    }
}

/// Shown instead of the app when the store couldn't be opened (see `DataStore`).
struct StoreErrorView: View {
    let detail: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Label("Couldn't open your data", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                    .foregroundStyle(.orange)
                Text("Your sets are still saved on this device and nothing was deleted. Please update Repvel and try again. Keep the app installed to preserve your local history.")
                    .font(.footnote)
                Text(detail)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    #if os(iOS)
                    .textSelection(.enabled)
                    #endif
            }
            .padding()
        }
    }
}
