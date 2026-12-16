import Foundation
import Testing
@testable import VBTCore

@Suite("Repvel workout integrity")
struct RepvelTests {
    let date = Date(timeIntervalSince1970: 1_800_000_000)

    func set(_ v: [Double], load: Double = 225, lift: Exercise = .benchPress, offset: Double = 0) -> SetRecord {
        SetRecord(date: date.addingTimeInterval(offset), weightLb: load, reps: v.count, repMCVs: v,
                  repPeakVelocities: v.map { $0 * 2 }, repDurations: v.map { $0 * 3 },
                  bestMCV: v.max(), thresholdPercent: 20, exercise: lift)
    }

    func detections(_ v: [Double]) -> [RepResult] {
        v.enumerated().map { i, speed in
            RepResult(index: i + 1, bottomTime: Double(i) * 2, topTime: Double(i) * 2 + 1,
                      meanConcentricVelocity: speed, peakConcentricVelocity: speed * 2,
                      concentricDisplacement: speed)
        }
    }

    @Test func partialBenchCanReplaceLegacySpotted() {
        var old = set([0.15], load: 240)
        old.reps = 0
        old.spottedReps = 1
        #expect(old.correction.outcomes == [.spotted])
        let failed = old.correcting(RepCorrection(outcomes: [.failed]))
        #expect(failed.reps == 0 && failed.spottedReps == 0 && failed.failedAttempts == 1)
        #expect(failed.volumeLb == 0 && failed.estimatedOneRepMax == 0)
        #expect(OneRepMax.epley(weightLb: failed.weightLb, totalReps: 0) == 0)
        #expect(failed.bestMCV == nil && failed.firstRepMCV == nil && failed.velocityLossPercent == nil)
        #expect(failed.repMCVs == [0.15])
        #expect(StrengthEstimator(exercise: .benchPress).estimate(for: failed, history: [failed]) == nil)
        #expect(PersonalBest.earned(by: failed, history: [set([0.1], offset: -1)]).isEmpty)
    }

    @Test func missedOHPRepOnlyChangesWhatWeKnow() {
        let s = set([0.29, 0.31, 0.28, 0.24, 0.21, 0.16, 0.12], lift: .overheadPress)
        var c = s.correction
        c.changeCompleted(by: 1)
        let r = s.correcting(c)
        #expect(r.reps == 8 && r.cleanMCVs.count == 7 && r.missedReps == 1)
        #expect(r.bestMCV == 0.31 && r.volumeLb == 1800)
        #expect(r.firstRepMCV == nil && r.velocityLossPercent == nil)
        #expect(!FailureVelocity.isGrinder(r))
        #expect(!r.targetEvent.enabled && r.targetEvent.firstRep == nil)
        #expect(StrengthEstimator(exercise: .overheadPress).estimate(for: r, history: [r])?.repsInReserve == nil)
        let restored = r.correcting(r.originalCorrection)
        #expect(restored.reps == 7 && restored.firstRepMCV == 0.29)
        #expect(set(Array(repeating: 0.2, count: 8), lift: .overheadPress).correction.completed == 8)
    }

    @Test func correctionsKeepRawArraysAndMapIndices() {
        let s = set([0.4, 1.5, 0.3, 0.18, 0.11])
        let r = s.correcting(RepCorrection(outcomes: [.completed, .extra, .completed, .spotted, .failed]))
        #expect(r.reps == 2 && r.bestMCV == 0.4 && r.spottedReps == 1)
        #expect(r.cleanPeaks == [0.8, 0.6] && r.spottedMCVs == [0.18])
        #expect(r.cleanDurations == [s.repDurations[0], s.repDurations[2]])
        #expect(r.repMCVs == s.repMCVs && r.repDurations == s.repDurations)
        #expect(abs((r.velocityLossPercent ?? 0) - 25) < 1e-8)
        #expect(r.correcting(r.originalCorrection).cleanMCVs == s.repMCVs)
    }

    @Test func stepperUndoAndUnmeasuredFailure() {
        var c = RepCorrection(outcomes: [.completed, .completed, .completed])
        c.changeCompleted(by: -1)
        c.changeCompleted(by: -1)
        #expect(c.completed == 1 && c.extra == 2)
        c.changeCompleted(by: 1)
        #expect(c.outcomes == [.completed, .completed, .extra])
        c.changeCompleted(by: 1)
        c.changeCompleted(by: 1)
        c.changeCompleted(by: -1)
        #expect(c.completed == 3 && c.unmeasured == 0)
        let empty = set([]).correcting(RepCorrection(outcomes: [], unmeasuredFailed: 1))
        #expect(empty.failedAttempts == 1 && empty.reps == 0)
    }

    @Test func manualResetAndIndependentEdits() {
        let s = SetRecord(date: date, weightLb: 225, reps: 5, isManualEntry: true)
        let r = s.correcting(RepCorrection(outcomes: [], unmeasured: 8))
        #expect(r.correcting(r.originalCorrection).reps == 5)
        var remote = s
        remote.weightLb = 227.5
        remote.weightEditedAtSeconds = date.timeIntervalSince1970
        remote.exercise = .squat
        remote.exerciseEditedAt = date
        let merged = r.merging(remote)
        #expect(merged.reps == 8 && merged.exercise == .squat && merged.weightLb == 227.5)
    }

    @Test func staleAndSameSecondEditsCannotUndoCorrection() throws {
        let s = set([0.3, 0.2])
        let early = s.correcting(RepCorrection(outcomes: [.completed, .spotted]), at: date.addingTimeInterval(0.1))
        let late = early.correcting(RepCorrection(outcomes: [.completed, .failed]), at: date.addingTimeInterval(0.6))
        let wire = try #require(SyncProtocol.encode(late))
        let decoded = try #require(SyncProtocol.decode(SetRecord.self, from: wire))
        #expect(decoded.merging(s).merging(early).failedAttempts == 1)
        #expect(early.merging(decoded).failedAttempts == 1)
        #expect(decoded.repMCVs == s.repMCVs)
    }

    @Test func snapshotFallbackAfterThreeIncludingQueuedDelivery() throws {
        var t = SetTimeline(exercise: .benchPress, threshold: 20, build: "9", bootReference: date)
        t.beginStream("200 Hz")
        let first = detections([0.5, 0.46, 0.41])
        t.accept(Array(first.prefix(2)), generation: 1, delivery: .live)
        t.accept(first, generation: 1, delivery: .sensorSwitch)
        t.beginStream("100 Hz")
        #expect(t.accept(first, generation: 1, delivery: .live).isEmpty)
        let second = detections([0.31, 0.28])
        let feedback = t.accept(second, generation: 2, delivery: .live)
        t.requestedHaptic(for: try #require(feedback.first), at: date.addingTimeInterval(10.75))
        #expect(t.accept(second, generation: 2, delivery: .endSet).isEmpty)
        let record = t.record(id: UUID(), date: date, weightLb: 225)
        #expect(record.repMCVs == [0.5, 0.46, 0.41, 0.31, 0.28] && record.reps == 5)
        #expect(t.reps.map(\.index) == [1, 2, 3, 4, 5])
        #expect(record.targetEvent.firstRep == 4 && record.targetEvent.hapticRep == 4)
        #expect(record.measurement?.sources == ["200 Hz", "100 Hz"])
        let corrected = record.correcting(RepCorrection(outcomes: [.completed, .completed, .completed, .extra, .failed]))
        #expect(corrected.targetEvent == record.targetEvent)
        #expect(corrected.merging(set([])).id == record.id)
        let wire = try #require(SyncProtocol.encode(corrected))
        #expect(SyncProtocol.decode(SetRecord.self, from: wire)?.measurement == record.measurement)
        let csv = SetCSV.row(corrected).split(separator: ",", omittingEmptySubsequences: false)
        let byName = Dictionary(uniqueKeysWithValues: zip(SetCSV.columns, csv))
        #expect(byName["first_target_rep"] == "4" && byName["detected_reps"] == "5")
        #expect(byName["failed_attempts"] == "1" && byName["extra_detections"] == "1")
    }

    @Test func endOnlyCrossingHasNoHaptic() {
        var t = SetTimeline(exercise: .benchPress, threshold: 20, build: "9", bootReference: date)
        t.beginStream("200 Hz")
        let events = t.accept(detections([0.5, 0.42, 0.25]), generation: 1, delivery: .endSet)
        for e in events { t.requestedHaptic(for: e) }
        #expect(t.measurement.target.firstRep == 3 && t.measurement.target.hapticRep == nil)
        #expect(t.measurement.detections.last?.delivery == .endSet)
    }

    @Test func thresholdsHoldAcrossRecoveryAndIgnoreOneSlowFinish() {
        let demo = set([0.41, 0.43, 0.39, 0.36, 0.33])
        #expect(demo.targetEvent.isEstimate && demo.targetEvent.firstRep == nil)
        #expect(set([0.5, 0.36, 0.35, 0.49]).targetEvent.firstRep == 3)
        #expect(!set([0.5, 0.36, 0.35], lift: .overheadPress).targetEvent.enabled)
        #expect(set([0.5, 0.36, 0.35], lift: .squat).targetEvent.firstRep == 3)
    }

    @Test func exactTargetAndLegacyWatch() {
        let speeds = [0.5, 0.4, 0.4, 0.48]
        #expect(set(speeds).targetEvent.firstRep == 3)
        #expect(set([0.5, 0.4, 0.400001]).targetEvent.firstRep == nil)
        var legacy = LiveSetState(phase: .running, weightLb: 135, repCount: 4, repMCVs: speeds)
        #expect(legacy.targetRep == nil)
        legacy.rackIt = true
        #expect(legacy.targetRep == 3)
        legacy.firstTargetRep = 2
        #expect(legacy.targetRep == 2)
        legacy.exercise = .overheadPress
        #expect(legacy.targetRep == nil)
    }

    @Test func restCardUsesEndOnlyRepsInEitherDeliveryOrder() throws {
        let saved = set([0.42])
        let running = LiveSetState(phase: .running, weightLb: saved.weightLb, startedAt: date, setID: saved.id)
        var idle = LiveSetState(phase: .idle, weightLb: saved.weightLb, repCount: 1, lastMCV: 0.42,
                                bestMCV: 0.42, repMCVs: [0.42], setID: saved.id)
        for state in [LiveStateFilter.finished(running, idle: idle), LiveStateFilter.finished(running, saved: saved)] {
            let finished = try #require(state)
            #expect(finished.repCount == 1 && finished.bestMCV == 0.42 && finished.phase == .idle)
            #expect(finished.setID == saved.id && finished.startedAt == date)
        }
        idle.saveIssue = "Unsaved"
        #expect(LiveStateFilter.finished(running, idle: idle) == nil)
        idle.saveIssue = nil
        idle.setID = UUID()
        #expect(LiveStateFilter.finished(running, idle: idle) == nil)
        #expect(LiveStateFilter.finished(running, saved: set([0.15])) == nil)
        #expect(LiveStateFilter.finished(running, saved: saved.correcting(RepCorrection(outcomes: [.failed])))?.repCount == 0)
    }

    @Test func startAndMirrorRejectOutOfOrderEvents() throws {
        let first = date.addingTimeInterval(0.1)
        let second = date.addingTimeInterval(0.7)
        #expect(!StartRequest.shouldApply(requestedAt: first, now: second, lastApplied: second))
        #expect(StartRequest.shouldApply(requestedAt: second, now: second, lastApplied: first))
        let a = LiveSetState(phase: .running, weightLb: 225, sentAt: first)
        let b = LiveSetState(phase: .idle, weightLb: 225, sentAt: second)
        let data = try #require(SyncProtocol.encode([a, b]))
        let decoded = try #require(SyncProtocol.decode([LiveSetState].self, from: data))
        #expect(!LiveStateFilter.accept(decoded[0], now: second, lastSentAt: second))
        #expect(LiveStateFilter.accept(decoded[1], now: second, lastSentAt: first))
    }

    @Test func offlineResendKeepsMeasurementsAndBatches() throws {
        var live = SetTimeline(exercise: .benchPress, threshold: 20, build: "9", bootReference: date)
        live.beginStream("200 Hz")
        live.accept(detections([0.36, 0.27, 0.18]), generation: 1, delivery: .live)
        var records: [SetRecord] = []
        for _ in 0..<120 {
            let measured = live.record(id: UUID(), date: date, weightLb: 240)
            var old = measured
            old.measurement = nil
            let current = measured.correcting(RepCorrection(outcomes: [.completed, .completed, .failed]))
            let result = current.merging(old)
            #expect(result.measurement == measured.measurement && result.failedAttempts == 1)
            #expect(result.repMCVs == measured.repMCVs)
            records.append(result)
        }
        let batches = SyncProtocol.batches(records)
        #expect(batches.count > 1 && batches.flatMap { $0 } == records)
        for batch in batches {
            let wire = try #require(SyncProtocol.encode(batch))
            #expect(wire.count <= 48_000)
        }
    }

    @Test func comparesPreviousMatchingTrainingDay() {
        let today = set([0.43])
        let prev = set([0.39], offset: -86_400)
        let history = [today, set([0.5], offset: -172_800), prev, set([0.6], load: 135, offset: -86_400),
                       set([0.6], lift: .squat, offset: -86_400), set([0.33], offset: -86_399)]
        #expect(TrainingComparison.previous(exercise: .benchPress, weight: 225, before: date, history: history) == prev)
    }

    @Test func recordsRequireValidBaselineAndRespectLiftAndTime() {
        let old = set([0.3, 0.2], offset: -86_400)
        let now = set([0.34, 0.28, 0.18])
        let future = set([0.9, 0.8, 0.7, 0.6], offset: 1)
        let other = set([1, 1, 1, 1], lift: .squat, offset: -1)
        let wins = PersonalBest.earned(by: now, history: [other, future, old, now])
        #expect(wins.contains(.mostReps(3)) && wins.contains(.firstRepSpeed(0.34)))
        #expect(!wins.contains(.heaviest(225)))
        #expect(PersonalBest.earned(by: old, history: [old]).isEmpty)
        #expect(PersonalBest.earned(by: set([0.3, 0.2]), history: [old]).isEmpty)
        #expect(PersonalBest.earned(by: set([0.21], load: 240), history: [old]).contains(.heaviest(240)))
        let max1 = SetRecord(date: date, weightLb: 200, reps: 1, isManualEntry: true, lastRepWasMax: true)
        let max2 = SetRecord(date: date.addingTimeInterval(60), weightLb: 240, reps: 1, isManualEntry: true, lastRepWasMax: true)
        #expect(PersonalBest.earned(by: max2, history: [max1]).contains(.estimatedMax(240)))
    }

    @Test func keptTracePreservesBothSourcesAndCorrectedRecord() throws {
        var t = SetTimeline(exercise: .overheadPress, threshold: 20, build: "9", bootReference: date)
        t.beginStream("200 Hz")
        t.accept(detections([0.4, 0.38]), generation: 1, delivery: .live)
        t.beginStream("100 Hz")
        t.accept(detections([0.32]), generation: 2, delivery: .endSet)
        let set = t.record(id: UUID(), date: date, weightLb: 95)
            .correcting(RepCorrection(outcomes: [.completed, .completed, .completed], unmeasured: 1), at: date)
        let header = "t,ua_x,ua_y,ua_z,g_x,g_y,g_z,a_up_mps2,rr_x,rr_y,rr_z\n"
        let parts = [header + "10,0,0,0,0,0,-1,0,0,0,0\n", header + "12,0,0,0,0,0,-1,0,0,0,0\n"]
        let trace = MotionTrace(set: set, keptAt: date, segments: parts, notes: "4 completed")
        let wire = try #require(SyncProtocol.encode(trace))
        let read = try #require(SyncProtocol.decode(MotionTrace.self, from: wire))
        #expect(read.id == set.id && read.set.reps == 4 && read.set.repMCVs.count == 3)
        #expect(read.source(at: 0) == "200 Hz" && read.source(at: 1) == "100 Hz" && read.source(at: 2) == nil)
        #expect(read.segments.map { DebugTrace.samples(csv: $0).count } == [1, 1])
        #expect(read.segments.map { DebugTrace.arcSamples(csv: $0).count } == [1, 1])
        #expect(read.expiresAt == date.addingTimeInterval(604_800) && read.notes == "4 completed")
    }

    @Test func directLoadEntryValidatesRangeAndPrecision() {
        #expect(LiftLoad.parse(" 227.5 ", for: .benchPress) == 227.5)
        #expect(LiftLoad.parse("7,5", for: .curlOneArm, locale: Locale(identifier: "de_DE")) == 7.5)
        for bad in ["", "44", "0", "995.1", "-80", "4e2", "nan", "200.31", "100 lbs"] {
            #expect(LiftLoad.parse(bad, for: .benchPress) == nil)
        }
    }
}
