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
    var repCount: Int { timeline.reps.count }
    var lastMCV: Double? { timeline.tracker.mcvs.last }
    var bestMCV: Double? { timeline.tracker.bestMCV }
    var dropPercent: Double? { timeline.tracker.velocityLossPercent }
    var firstTargetRep: Int? { timeline.measurement.target.firstRep }
    var rackIt: Bool { firstTargetRep != nil }
    var sourceLabel: String { recordDebug ? (timeline.measurement.sources.last ?? "") : "" }
    var syncIssue: String?
    private(set) var pendingSave: SetRecord?
    private(set) var emptyDraft: SetRecord?
    private(set) var records: [PersonalBest] = []
    private(set) var availableTraceID: UUID?
    private var traceSegments: [String] = []
    private var bufferTrace = false
    private var saveIssue: String?
    @ObservationIgnored private var restExpiry: Task<Void, Never>?
    private var hapticTask: Task<Void, Never>?
    @ObservationIgnored private var recordTask: Task<Void, Never>?
    private(set) var statusMessage: String?
    private(set) var lastDebugDump: URL?
    /// The set just saved, so the setup screen can offer a correction.
    /// Nil once that set has been deleted (here or from the phone): touching a deleted
    /// SwiftData model crashes.
    var lastSaved: BenchSet? {
        guard let set = savedSet, !set.isDeleted, set.modelContext != nil else { return nil }
        return set
    }
    #if DEBUG && targetEnvironment(simulator)
    func previewSaved(_ record: SetRecord, in context: ModelContext) {
        let set = BenchSet(record: record)
        context.insert(set)
        savedSet = set
        lastSavedAt = .now
        availableTraceID = set.uuid
    }
    #endif

    private var savedSet: BenchSet?
    private(set) var lastSavedAt: Date?

    private var timeline = SetTimeline(exercise: .benchPress, threshold: 20, build: "", bootReference: .now)
    private static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"
    }

    private func resetTimeline() {
        timeline = SetTimeline(exercise: exercise, threshold: thresholdPercent, build: Self.build,
                               bootReference: setStart)
    }

    private var pipeline: RepPipeline?
    private var streamer: MotionStreamer?
    private var setID = UUID()
    private var streamToken = UUID()
    private var setStart = Date()
    // Use one clock across sensor switches. Device uptime stays on the watch.
    private var setStartUptime: TimeInterval = 0
    private var recordDebug = false
    /// When the workout last ended; cleared when a set starts. Mirrored to the phone.
    private var workoutEndedAt: Date?
    /// Debug-dump notes for the set in progress (see `DebugRecorder.Metadata.notes`).
    private var notes: [String] = []

    private func note(_ message: String) {
        notes.append(WorkoutManager.clock.string(from: .now) + " " + message)
    }

    /// Full debug dumps only. Acknowledgement measures the software round trip,
    /// not when iOS actually drew the count. Ignore late replies from earlier sets.
    func noteMirror(_ state: LiveSetState, _ result: String) {
        guard recordDebug, phase != .idle, state.setID == setID else { return }
        let ms = Int(Date.now.timeIntervalSince(state.sentAt) * 1000)
        note("mirror \(state.phase.rawValue) rep \(state.repCount) · \(result) · \(ms) ms")
    }

    /// Used to save the set when nobody tapped End Set (workout ended outside the app).
    private var container: ModelContainer?

    init() {
        workout.onEndedExternally = { [weak self] in self?.workoutEndedExternally() }
    }

    func attach(_ container: ModelContainer) {
        self.container = container
        TraceStore.prune()
        switch PendingSet.restore() {
        case .review(let snapshot):
            emptyDraft = snapshot
            saveIssue = "No reps detected. Review the set on your watch."
        case .retry(let snapshot):
            pendingSave = snapshot
            saveIssue = "Retry saving your last set."
        case nil: return
        }
        if let draft = pendingSave ?? emptyDraft, TombstoneStore.current.contains(draft.id) {
            clearDraft()
        }
    }

    /// False when the store couldn't be opened: there's nowhere to save a set.
    var hasStore: Bool { container != nil }

    func start(exercise: Exercise = .benchPress, weightLb: Double, thresholdPercent: Double, recordDebug: Bool,
               origin: String = "watch") async {
        guard phase == .idle, pendingSave == nil, emptyDraft == nil else { return }
        // The workout's recent history first: a workout that ended between sets explains a
        // set that starts at 100 Hz.
        notes = workout.log.suffix(6).map { "(workout) " + $0 }
        note("set started from \(origin)")
        restExpiry?.cancel()
        workoutEndedAt = nil
        phase = .starting
        savedSet = nil
        self.exercise = exercise
        self.weightLb = weightLb
        self.thresholdPercent = thresholdPercent
        self.recordDebug = recordDebug
        recordTask?.cancel()
        records = []
        saveIssue = nil
        statusMessage = nil
        discardBuffer()
        bufferTrace = UserDefaults.standard.bool(forKey: SettingsKeys.traceBuffer)
        // Before the first publish: the phone's End Set names the set by this start time,
        // so publishing the previous set's date would make an End Set tapped during
        // "Starting on watch" never match.
        setID = UUID()
        setStart = Date()
        setStartUptime = ProcessInfo.processInfo.systemUptime
        resetTimeline()
        let attempt = setID
        publishLive()

        var failure: String?
        do {
            try await workout.requestAuthorization()
            try await workout.startIfNeeded()
        } catch {
            failure = error.localizedDescription
        }
        // Batched motion needs a running workout. A start can fail while the last workout is still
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
            let why = !workout.isRunning ? "workout didn't start" + (failure.map { ": \($0)" } ?? "") : "batched motion unavailable"
            note("using 100 Hz: \(why)")
            statusMessage = workout.isRunning ? nil : "Workout unavailable · using backup sensor"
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
        guard hasStore, pendingSave == nil, emptyDraft == nil else { publishLive(); return }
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
            if phase == .running, let old = streamer {
                let kind = old.kind
                finishStream(.sensorSwitch)
                // A queued rep may have arrived during stop. Never relabel a detected lift.
                if repCount == 0 {
                    exercise = newExercise
                    resetTimeline()
                    traceSegments.removeAll()
                }
                startStreaming(kind == .batched ? BatchedMotionStreamer() : LegacyMotionStreamer())
            } else {
                exercise = newExercise
                resetTimeline()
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
                            repMCVs: timeline.tracker.mcvs, startedAt: phase == .idle ? nil : setStart, exercise: exercise,
                            workoutEndedAt: workoutEndedAt, firstTargetRep: firstTargetRep, setID: setID,
                            saveIssue: saveIssue, restStartedAt: phase == .idle && lastSaved?.uuid == setID ? lastSavedAt : nil)
    }

    /// Mirror the current state to the phone (best effort, only when it's reachable).
    func publishLive() {
        WatchSync.shared.sendLive(liveState)
    }

    private func startStreaming(_ streamer: MotionStreamer) {
        var config = exercise.detectorConfig
        config.nominalSampleRate = streamer.kind.nominalMotionRate
        timeline.beginStream(streamer.kind.rawValue)
        let generation = timeline.generation
        let meta = DebugRecorder.Metadata(
            setStart: setStart, weightLb: weightLb, exercise: exercise.rawValue, source: streamer.kind.rawValue,
            bootReference: Date(timeIntervalSince1970: timeline.measurement.bootReferenceSeconds),
            setID: setID, build: Self.build, segment: generation)
        let pipeline = RepPipeline(config: config, arcConfig: exercise.arcConfig, recordDebug: recordDebug || bufferTrace,
                                   metadata: meta, setStartUptime: setStartUptime)
        self.pipeline = pipeline
        self.streamer = streamer

        streamToken = UUID()
        let id = streamToken
        let kind = streamer.kind
        streamer.start(captureRaw: recordDebug,
            onMotion: { [weak self] frames in
                let reps = pipeline.ingest(frames)
                guard !reps.isEmpty else { return }
                Task { @MainActor [weak self] in self?.handle(reps, setID: id, generation: generation) }
            },
            onRaw: { frames in pipeline.ingestRaw(frames) },
            onFailure: { [weak self] error in
                Task { @MainActor [weak self] in self?.streamFailed(error, kind: kind, setID: id, generation: generation) }
            })
    }

    private func streamFailed(_ error: Error, kind: MotionSourceKind, setID id: UUID, generation: Int) {
        guard id == streamToken, generation == timeline.generation, phase == .running, streamer != nil else { return }
        note("\(kind.rawValue) stream failed: \(error.localizedDescription)")
        finishStream(.sensorSwitch)
        if kind == .batched {
            statusMessage = "Backup sensor · 100 Hz"
            startStreaming(LegacyMotionStreamer())
        } else {
            statusMessage = "Motion stopped. End this set to review it."
        }
        publishLive()
    }

    private func handle(_ reps: [RepResult], setID id: UUID, generation: Int) {
        guard id == streamToken, phase == .running, streamer != nil else { return }
        let updates = timeline.accept(reps, generation: generation, delivery: .live)
        guard !updates.isEmpty else { return }
        for event in updates { playHaptic(for: event) }
        publishLive()
    }

    private func finishStream(_ delivery: DetectionTiming.Delivery) {
        streamer?.stop()
        streamer = nil
        guard let finished = pipeline?.finish() else { return }
        pipeline = nil
        timeline.accept(finished.allReps, generation: timeline.generation, delivery: delivery)
        if var recorder = finished.recorder {
            recorder.metadata.notes = notes
            recorder.metadata.weightLb = weightLb
            if bufferTrace { traceSegments.append(recorder.motionCSV) }
            if recordDebug {
                do { lastDebugDump = try recorder.write() }
                catch { statusMessage = "Debug dump failed. \(error.localizedDescription)" }
            }
        }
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
        timeline.requestedHaptic(for: fb)
        device.play(.failure)
        hapticTask?.cancel()
        hapticTask = Task {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            device.play(.stop)
            if fb.firstRackIt {
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled else { return }
                device.play(.failure)
            }
        }
    }

    /// Stops sensors, saves the set (if any reps), writes the debug dump if enabled.
    func endSet(context: ModelContext, origin: String = "watch") {
        guard phase != .idle else { return }
        note("set ended from \(origin)")
        let wasRunning = phase == .running
        hapticTask?.cancel()
        finishStream(.endSet)
        phase = .idle
        if wasRunning {
            let snapshot = timeline.record(id: setID, date: setStart, weightLb: weightLb)
            if !traceSegments.isEmpty { availableTraceID = snapshot.id }
            if snapshot.reps == 0 {
                PendingSet.remember(snapshot)
                emptyDraft = snapshot
                saveIssue = "No reps detected. Review the set on your watch."
                WKInterfaceDevice.current().play(.notification)
            } else {
                save(snapshot, context: context)
                return // save publishes the final snapshot, including any write error.
            }
        }
        publishLive()
    }

    func save(_ snapshot: SetRecord, context: ModelContext) {
        // Keep a recoverable snapshot until SwiftData commits. Reusing the id makes a
        // retry after an interruption safe even if the first write actually succeeded.
        pendingSave = snapshot
        PendingSet.remember(snapshot)
        do {
            guard !TombstoneStore.current.contains(snapshot.id) else { clearDraft(); return }
            let id = snapshot.id
            let query = FetchDescriptor<BenchSet>(predicate: #Predicate { $0.uuid == id })
            let set: BenchSet
            if let existing = try context.fetch(query).first {
                set = existing
            } else {
                set = BenchSet(record: snapshot)
                context.insert(set)
                try context.commitChanges()
            }
            pendingSave = nil
            emptyDraft = nil
            PendingSet.clear()
            saveIssue = nil
            savedSet = set
            lastSavedAt = .now
            // The workout keeps the watch running while the phone may be suspended.
            // Refresh the same idle snapshot once so the phone can dismiss its card.
            restExpiry?.cancel()
            if workoutEndedAt == nil {
                restExpiry = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(LiveSetState.restTimeout)) } catch { return }
                    guard let self, self.phase == .idle, self.setID == id, self.workoutEndedAt == nil else { return }
                    self.publishLive()
                }
            }
            WKInterfaceDevice.current().play(.success)
            WatchSync.shared.send([set])
            updateRecords(for: set, context: context)
        } catch {
            saveIssue = "Set unsaved. Retry on your watch."
            WKInterfaceDevice.current().play(.failure)
        }
        publishLive()
    }

    func updateRecords(for set: BenchSet, context: ModelContext) {
        guard set.uuid == lastSaved?.uuid else { return }
        recordTask?.cancel()
        records = []
        let snapshot = set.record
        guard snapshot.reps > 0 else { return }
        let raw = set.exerciseRaw
        let mvt = UserDefaults.standard.object(forKey: SettingsKeys.benchMVT) as? Double
        recordTask = Task { [weak self] in
            let query = FetchDescriptor<BenchSet>(predicate: #Predicate { $0.exerciseRaw == raw })
            guard !Task.isCancelled, let history = try? context.fetch(query).map(\.record) else { return }
            let wins = await Task.detached(priority: .utility) {
                PersonalBest.earned(by: snapshot, history: history, benchMVT: mvt)
            }.value
            guard !Task.isCancelled, let self, self.lastSaved?.record == snapshot else { return }
            self.records = wins
        }
    }

    func clearDraft() {
        pendingSave = nil
        emptyDraft = nil
        saveIssue = nil
        PendingSet.clear()
        discardBuffer()
        publishLive()
    }

    func discardBuffer() {
        traceSegments.removeAll()
        availableTraceID = nil
        bufferTrace = false
    }

    func keepTrace(for set: BenchSet) throws {
        guard availableTraceID == set.uuid, !traceSegments.isEmpty else { throw TraceStore.StoreError.invalid }
        let trace = MotionTrace(set: set.record, keptAt: .now, segments: traceSegments, notes: "")
        try TraceStore.save(trace)
        WatchSync.shared.sendTrace(set.uuid)
        discardBuffer()
    }

    /// Stop offering actions on deleted sets.
    func setsDeleted(_ ids: [UUID]) {
        if let id = availableTraceID, ids.contains(id) { discardBuffer() }
        if let draft = pendingSave ?? emptyDraft, ids.contains(draft.id) { clearDraft() }
        guard let set = savedSet else { return }
        if set.isDeleted || set.modelContext == nil || ids.contains(set.uuid) { savedSet = nil }
    }

    func endWorkout() async {
        restExpiry?.cancel()
        await workout.end()
        workoutEndedAt = .now
        publishLive()
    }

    /// The workout was ended outside the app (Control Center, another workout app) or
    /// HealthKit failed it. Save the set in progress instead of leaving it running with
    /// its sensors cut off.
    private func workoutEndedExternally() {
        restExpiry?.cancel()
        workoutEndedAt = .now
        guard phase != .idle else { publishLive(); return }
        guard let context = container?.mainContext else { return }
        let before = lastSavedAt
        endSet(context: context, origin: "workout ending outside the app")
        if saveIssue == nil { statusMessage = lastSavedAt != before ? "Workout ended · set saved" : "Workout ended" }
    }
}
