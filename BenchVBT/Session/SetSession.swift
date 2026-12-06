import Foundation
import Observation
import SwiftData
import VBTCore
import WatchKit

/// State for the set in progress: wires sensors → detector → live UI, haptics and saving.
@MainActor
@Observable
final class SetSession {
    enum Phase { case idle, starting, running }

    /// One per app: the phone can start/end sets via WatchSync and the app delegate.
    static let shared = SetSession()

    let workout = WorkoutManager()

    private(set) var phase: Phase = .idle
    private(set) var weightLb: Double = 225
    private(set) var exercise: Exercise = .benchPress
    private(set) var thresholdPercent: Double = 20
    private(set) var repCount = 0
    private(set) var lastMCV: Double?
    private(set) var bestMCV: Double?
    private(set) var dropPercent: Double?
    private(set) var rackIt = false
    private(set) var sourceLabel = ""
    private(set) var statusMessage: String?
    private(set) var lastDebugDump: URL?
    /// The set just saved, so the setup screen can offer "last rep spotted" while re-racking.
    /// Nil once that set has been deleted (here or from the phone): touching a deleted
    /// SwiftData model crashes.
    var lastSaved: BenchSet? {
        guard let set = savedSet, !set.isDeleted, set.modelContext != nil else { return nil }
        return set
    }
    private var savedSet: BenchSet?
    private(set) var lastSavedAt: Date?

    private var repMCVs: [Double] = []
    private var tracker = SetVelocityTracker(thresholdPercent: 20)
    private var pipeline: RepPipeline?
    private var streamer: MotionStreamer?
    private var setID = UUID()
    private var setStart = Date()
    private var recordDebug = false
    /// When the workout last ended; cleared when a set starts. Mirrored to the phone.
    private var workoutEndedAt: Date?
    /// Debug-dump notes for the set in progress (see `DebugRecorder.Metadata.notes`).
    private var notes: [String] = []

    private func note(_ message: String) {
        notes.append(WorkoutManager.clock.string(from: .now) + " " + message)
    }
    /// Reps from the current pipeline already counted on screen; End Set adds the rest from
    /// the pipeline's authoritative list (callbacks still in flight, frames flushed at stop).
    private var handledFromPipeline = 0
    /// Used to save the set when nobody tapped End Set (workout ended outside the app).
    private var container: ModelContainer?

    init() {
        workout.onEndedExternally = { [weak self] in self?.workoutEndedExternally() }
    }

    func attach(_ container: ModelContainer) {
        self.container = container
    }

    /// False when the store couldn't be opened: there's nowhere to save a set.
    var hasStore: Bool { container != nil }

    func start(exercise: Exercise = .benchPress, weightLb: Double, thresholdPercent: Double, recordDebug: Bool,
               origin: String = "watch") async {
        guard phase == .idle else { return }
        // The workout's recent history first: a workout that ended between sets explains a
        // set that starts at 100 Hz.
        notes = workout.log.suffix(6).map { "(workout) " + $0 }
        note("set started from \(origin)")
        workoutEndedAt = nil
        phase = .starting
        savedSet = nil
        self.exercise = exercise
        self.weightLb = weightLb
        self.thresholdPercent = thresholdPercent
        self.recordDebug = recordDebug
        repCount = 0; lastMCV = nil; bestMCV = nil; dropPercent = nil; rackIt = false
        repMCVs = []
        statusMessage = nil
        tracker = SetVelocityTracker(thresholdPercent: thresholdPercent)
        // Before the first publish: the phone's End Set names the set by this start time,
        // so publishing the previous set's date would make an End Set tapped during
        // "Starting on watch" never match.
        setID = UUID()
        setStart = Date()
        let attempt = setID
        publishLive()

        var failure: String?
        do {
            try await workout.requestAuthorization()
            try await workout.startIfNeeded()
        } catch {
            failure = error.localizedDescription
        }
        // 800 Hz needs a running workout. A start can fail while the last workout is still
        // shutting down (2026-12-04: a phone-started set, then one from the watch, ran at
        // 100 Hz), so try once more before settling for 100 Hz.
        if !workout.isRunning, phase == .starting, setID == attempt {
            note("workout not running (\(failure ?? "no error")), retrying")
            try? await Task.sleep(for: .seconds(1.5))
            if phase == .starting, setID == attempt {
                do {
                    try await workout.startIfNeeded()
                    failure = nil
                } catch {
                    failure = error.localizedDescription
                }
            }
        }
        // End Set (from the phone) can land while HealthKit is still starting. `endSet` has
        // already stopped it (no sensors yet, no reps so nothing saved, phase idle, ended
        // state published); don't bring it back as a ghost set nobody can see ending.
        guard phase == .starting, setID == attempt else { return }

        let useBatched = workout.isRunning && BatchedMotionStreamer.isAvailable
        if !useBatched {
            let why = !workout.isRunning ? "workout didn't start" + (failure.map { ": \($0)" } ?? "") : "800 Hz not supported"
            note("using 100 Hz: \(why)")
            statusMessage = workout.isRunning ? "100 Hz: 800 Hz not supported" : "Workout didn't start, using 100 Hz"
        }
        startStreaming(useBatched ? BatchedMotionStreamer() : LegacyMotionStreamer())
        phase = .running
        WKInterfaceDevice.current().play(.start)
        publishLive()
    }

    /// Start time of the set in progress (nil when idle). The phone uses it to name the set
    /// it wants to end.
    var currentSetStart: Date? { phase == .idle ? nil : setStart }

    /// Started from the iPhone: use the weight/threshold the phone sent (applied to the
    /// watch's settings by WatchSync). On a cold launch the phone's values can arrive a moment
    /// after the launch itself, so wait briefly for them; anything later is picked up by
    /// `adoptPhoneStart`.
    func startFromPhone() async {
        guard hasStore else { return }
        guard phase == .idle else { publishLive(); return }
        await WatchSync.shared.waitForFreshStartRequest(timeout: .seconds(3))
        guard phase == .idle else { publishLive(); return }
        let d = UserDefaults.standard
        let exercise = Exercise(stored: d.string(forKey: SettingsKeys.exercise))
        let weight = d.object(forKey: SettingsKeys.weight(for: exercise)) as? Double ?? exercise.defaultWeightLb
        let threshold = d.object(forKey: SettingsKeys.threshold) as? Double ?? 20
        await start(exercise: exercise, weightLb: weight, thresholdPercent: threshold, recordDebug: d.bool(forKey: SettingsKeys.debugDump),
                    origin: "iPhone")
    }

    /// The phone's start values arrived after the set had already started (late delivery, or
    /// the phone resending because the live mirror showed the wrong weight). The weight is
    /// just a label, so always take it; switch the lift only before the first rep.
    func adoptPhoneStart(exercise newExercise: Exercise, weightLb newWeight: Double) {
        guard phase != .idle else { return }
        weightLb = newWeight
        if newExercise != exercise, repCount == 0 {
            exercise = newExercise
            // Still `.starting`: `start()` builds the detector from `exercise` when it finishes.
            if phase == .running, let old = streamer {
                let kind = old.kind
                old.stop()
                setID = UUID() // drop callbacks from the old detector
                startStreaming(kind == .batched ? BatchedMotionStreamer() : LegacyMotionStreamer())
            }
        }
        publishLive()
    }

    var liveState: LiveSetState {
        let p: LiveSetState.Phase = switch phase {
        case .idle: .idle
        case .starting: .starting
        case .running: .running
        }
        return LiveSetState(phase: p, weightLb: weightLb, repCount: repCount, lastMCV: lastMCV, bestMCV: bestMCV,
                            dropPercent: dropPercent, thresholdPercent: thresholdPercent, rackIt: rackIt,
                            repMCVs: repMCVs, startedAt: phase == .idle ? nil : setStart, exercise: exercise,
                            workoutEndedAt: workoutEndedAt)
    }

    /// Mirror the current state to the phone (best effort, only when it's reachable).
    func publishLive() {
        WatchSync.shared.sendLive(liveState)
    }

    private func startStreaming(_ streamer: MotionStreamer) {
        var config = exercise.detectorConfig
        config.nominalSampleRate = streamer.kind.nominalMotionRate
        let meta = DebugRecorder.Metadata(
            setStart: setStart, weightLb: weightLb, exercise: exercise.rawValue, source: streamer.kind.rawValue,
            bootReference: Date().addingTimeInterval(-ProcessInfo.processInfo.systemUptime))
        let pipeline = RepPipeline(config: config, arcConfig: exercise.arcConfig, recordDebug: recordDebug, metadata: meta)
        self.pipeline = pipeline
        self.streamer = streamer
        sourceLabel = streamer.kind.rawValue
        handledFromPipeline = 0

        let id = setID
        let kind = streamer.kind
        streamer.start(
            onMotion: { [weak self] frames in
                let reps = pipeline.ingest(frames)
                guard !reps.isEmpty else { return }
                Task { @MainActor [weak self] in self?.handle(reps, setID: id, haptics: true) }
            },
            onRaw: { frames in pipeline.ingestRaw(frames) },
            onFailure: { [weak self] error in
                Task { @MainActor [weak self] in self?.streamFailed(error, kind: kind, setID: id) }
            })
    }

    private func streamFailed(_ error: Error, kind: MotionSourceKind, setID id: UUID) {
        guard id == setID, phase == .running else { return }
        note("\(kind.rawValue) stream failed: \(error.localizedDescription)")
        streamer?.stop()
        if kind == .batched {
            // Fall back to 100 Hz. Reps already detected stay counted in the UI, but the new
            // pipeline starts fresh, so saved per-rep data covers the fallback stream only.
            statusMessage = "800 Hz unavailable — using 100 Hz"
            startStreaming(LegacyMotionStreamer())
        } else {
            statusMessage = "Motion error: \(error.localizedDescription)"
        }
    }

    private func handle(_ reps: [RepResult], setID id: UUID, haptics: Bool) {
        guard id == setID else { return }
        handledFromPipeline += reps.count
        for rep in reps {
            let fb = tracker.add(mcv: rep.meanConcentricVelocity)
            repCount = fb.repCount
            lastMCV = fb.mcv
            bestMCV = fb.bestMCV
            dropPercent = fb.dropPercent
            var fb2 = fb
            if !exercise.hasVelocityTargetBuzz { fb2.rackIt = false; fb2.firstRackIt = false }
            rackIt = rackIt || fb2.rackIt
            repMCVs.append(rep.meanConcentricVelocity)
            if haptics { playHaptic(for: fb2) }
        }
        publishLive()
    }

    private func playHaptic(for fb: RepFeedback) {
        let device = WKInterfaceDevice.current()
        guard fb.rackIt else {
            // `.click` is too faint to notice under a loaded bar (first gym test);
            // `.directionUp` is a clear rising double tap.
            device.play(.directionUp)
            return
        }
        // Velocity-loss target hit: strongest patterns, doubled so it's unmistakable mid-set.
        device.play(.failure)
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            device.play(.stop)
            if fb.firstRackIt {
                try? await Task.sleep(for: .milliseconds(450))
                device.play(.failure)
            }
        }
    }

    /// Stops sensors, saves the set (if any reps), writes the debug dump if enabled.
    func endSet(context: ModelContext, origin: String = "watch") {
        guard phase != .idle else { return }
        note("set ended from \(origin)")
        streamer?.stop()
        streamer = nil
        let finished = pipeline?.finish()
        pipeline = nil
        // Count the reps the screen hasn't shown yet (flushed by End Set, or still queued for
        // the main actor) before dropping callbacks for this set, so the watch screen and the
        // phone's live card match what gets saved.
        if let finished, finished.allReps.count > handledFromPipeline {
            handle(Array(finished.allReps.dropFirst(handledFromPipeline)), setID: setID, haptics: false)
        }
        setID = UUID() // ignore any rep callbacks still in flight
        let reps = finished?.allReps ?? []
        if !reps.isEmpty {
            var t = SetVelocityTracker(thresholdPercent: thresholdPercent)
            reps.forEach { _ = t.add(mcv: $0.meanConcentricVelocity) }
            let set = BenchSet(
                date: setStart, weightLb: weightLb, reps: reps.count,
                repMCVs: reps.map(\.meanConcentricVelocity),
                repPeakVelocities: reps.map(\.peakConcentricVelocity),
                repDurations: reps.map(\.repDuration),
                bestMCV: t.bestMCV, velocityLossPercent: t.velocityLossPercent,
                thresholdPercent: thresholdPercent, exercise: exercise)
            context.insert(set)
            try? context.save()
            WatchSync.shared.send([set])
            savedSet = set
            lastSavedAt = .now
        }
        if var recorder = finished?.recorder {
            recorder.metadata.notes = notes
            do { lastDebugDump = try recorder.write() } catch { statusMessage = "Debug dump failed: \(error.localizedDescription)" }
        }
        phase = .idle
        WKInterfaceDevice.current().play(.success)
        publishLive()
    }

    /// Marks (or clears) the last `count` reps of the just-saved set as spotted.
    func markLastSetSpotted(_ count: Int, context: ModelContext) {
        guard let set = lastSaved else { savedSet = nil; return }
        set.setSpotted(count)
        try? context.save()
        WatchSync.shared.send([set])
        WKInterfaceDevice.current().play(.click)
    }

    /// Sets were deleted (on the watch or from the phone): forget the one the spotted button
    /// points at if it's among them.
    func setsDeleted(_ ids: [UUID]) {
        guard let set = savedSet else { return }
        if set.isDeleted || set.modelContext == nil || ids.contains(set.uuid) { savedSet = nil }
    }

    func endWorkout() async {
        await workout.end()
        workoutEndedAt = .now
        publishLive()
    }

    /// The workout was ended outside the app (Control Center, another workout app) or
    /// HealthKit failed it. Save the set in progress instead of leaving it running with
    /// its sensors cut off.
    private func workoutEndedExternally() {
        workoutEndedAt = .now
        guard phase != .idle else { publishLive(); return }
        guard let context = container?.mainContext else { return }
        let before = lastSavedAt
        endSet(context: context, origin: "workout ending outside the app")
        statusMessage = lastSavedAt != before ? "Workout ended — set saved" : "Workout ended"
    }
}
