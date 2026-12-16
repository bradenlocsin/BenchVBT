import ActivityKit
import AppIntents
import Foundation

// Shared by the phone app and the lock-screen widget extension: what the Live Activity shows,
// and the buttons on it. Button intents run in the app's process (LiveActivityIntent), so the
// extension's copy only has to exist for the buttons to be drawn.

/// One gym session on the lock screen: the set in progress, or the rest after it.
struct WorkoutActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Phase: String, Codable, Hashable { case starting, running, resting }

        var phase: Phase
        /// The lift of the running set, or of the next one while resting.
        var liftName: String
        var liftShortName: String
        var weightLb: Double

        // Running set
        var repCount: Int = 0
        var lastMCV: Double?
        var dropPercent: Double?
        var thresholdPercent: Double = 20
        var hasTarget: Bool = false
        var targetHit: Bool = false
        /// Newest last, at most `maxBars`.
        var repMCVs: [Double] = []
        var isEnding: Bool = false
        var setID: UUID?
        var targetRep: Int?
        var setStart: Date?

        // Resting
        var restSince: Date?
        var restUntil: Date?
        var lastSetReps: Int?
        var lastSetBestMCV: Double?
        var lastSetDropPercent: Double?
        var lastSetWeightLb: Double?
        var lastSetID: UUID?

        static let maxBars = 12
    }

    /// When the session (first set) started.
    var sessionStart: Date
}

/// Formats for the lock screen (the app's `Fmt` lives in the app target).
enum ActivityFmt {
    static func weight(_ w: Double) -> String { w.rounded() == w ? String(Int(w)) : String(format: "%.1f", w) }
    static func mcv(_ v: Double?) -> String { v.map { String(format: "%.2f", $0) } ?? "—" }
    static func drop(_ p: Double?) -> String { p.map { String(format: "−%.0f%%", $0) } ?? "—" }
}

// MARK: - Buttons

struct EndSetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "End Set"
    static let isDiscoverable = false

    @Parameter(title: "Set identifier") var identifier: String?
    @Parameter(title: "Set start") var startedAt: Date?
    init() {}
    init(id: UUID?, start: Date?) { identifier = id?.uuidString; startedAt = start }

    func perform() async throws -> some IntentResult {
        #if !LOCK_SCREEN_EXTENSION
        await LockScreenActions.endSet(id: identifier.flatMap(UUID.init(uuidString:)), start: startedAt)
        #endif
        return .result()
    }
}

struct StartNextSetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Next Set"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        #if !LOCK_SCREEN_EXTENSION
        await LockScreenActions.startNextSet()
        #endif
        return .result()
    }
}

struct AdjustNextWeightIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Change Next Weight"
    static let isDiscoverable = false

    @Parameter(title: "Pounds") var deltaLb: Int

    init() { deltaLb = 5 }
    init(deltaLb: Int) { self.deltaLb = deltaLb }

    func perform() async throws -> some IntentResult {
        #if !LOCK_SCREEN_EXTENSION
        await LockScreenActions.adjustNextWeight(by: Double(deltaLb))
        #endif
        return .result()
    }
}

struct DismissActivityIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Dismiss Repvel card"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        #if !LOCK_SCREEN_EXTENSION
        await LockScreenActions.dismiss()
        #endif
        return .result()
    }
}
