import Foundation
import Testing
@testable import VBTCore

/// Real recordings from the watch (debug dumps), with the lifter's own rep counts.
/// Each includes the walk-up, lying down, unrack, re-rack and sitting up.
@Suite("Real recordings")
struct RealDataTests {
    private func load(_ name: String) throws -> [MotionSample] {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "csv", subdirectory: "Fixtures"))
        return try DebugTrace.samples(contentsOf: url)
    }

    private func run(_ samples: [MotionSample], _ exercise: Exercise = .benchPress) -> (all: [RepResult], live: [RepResult]) {
        let d = RepDetector(config: exercise.detectorConfig)
        let live = d.process(samples)
        d.flush()
        return (d.reps, live)
    }

    /// Longest wait from a rep's lockout (or bottom, for concentric-first lifts) to the
    /// detector reporting it, s. Reps reported only at End Set count as infinite.
    private func worstDelay(_ samples: [MotionSample], _ exercise: Exercise) -> Double {
        let d = RepDetector(config: exercise.detectorConfig)
        var worst = 0.0
        for s in samples {
            for r in d.process(s) { worst = max(worst, s.t - r.topTime) }
        }
        return d.flush().isEmpty ? worst : .infinity
    }

    @Test func setRelativeTimestampsPreserveBenchMeasurements() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for name in ["real-45x5", "real-95x5", "real-135x5-paused-slow", "real-135x9", "real-225x10-continuous"] {
            let samples = try load(name)
            let origin = try #require(samples.first).t - 0.25
            let original = run(samples)
            let shifted = run(samples.map { MotionSample(t: $0.t - origin, a: $0.a, gravity: $0.gravity) })
            try #require(shifted.all.count == original.all.count)
            #expect(shifted.live.count == original.live.count)
            var timeline = SetTimeline(exercise: .benchPress, threshold: 20, build: "test", bootReference: start)
            timeline.beginStream("200 Hz")
            timeline.accept(shifted.all, generation: timeline.generation, delivery: .endSet)
            let measurement = timeline.measurement
            for (index, rep) in original.all.enumerated() {
                #expect(abs(shifted.all[index].meanConcentricVelocity - rep.meanConcentricVelocity) < 1e-6)
                let wallTime = measurement.bootReferenceSeconds + measurement.detections[index].top
                #expect(abs(wallTime - (start.timeIntervalSince1970 - origin + rep.topTime)) < 1e-6)
            }
        }
    }

    @Test func emptyBar45x5() throws {
        let (reps, live) = run(try load("real-45x5"))
        #expect(reps.count == 5)
        #expect(live.count == 5, "every rep should be reported at lockout, not at End Set")
        for r in reps {
            #expect((0.35...0.55).contains(r.concentricDisplacement), "ROM \(r.concentricDisplacement)")
            #expect((0.4...1.2).contains(r.meanConcentricVelocity), "MCV \(r.meanConcentricVelocity)")
        }
    }

    @Test func set95x5StartedFromPhone() throws {
        let (reps, live) = run(try load("real-95x5"))
        #expect(reps.count == 5)
        #expect(live.count >= 4)
        for r in reps { #expect((0.38...0.52).contains(r.concentricDisplacement), "ROM \(r.concentricDisplacement)") }
    }

    @Test func set135x5FastPausedSlowThenRerack() throws {
        // 2 fast, 1 paused (~1 s on the chest), 2 slow — the last one a grinder racked at once.
        let (reps, _) = run(try load("real-135x5-paused-slow"))
        try #require(reps.count == 5)
        let mcv = reps.map(\.meanConcentricVelocity)
        #expect(mcv[3] < mcv[0] * 0.6 && mcv[4] < mcv[0] * 0.6, "slow reps should read slow: \(mcv)")
        #expect(reps[2].repDuration > 1.5, "paused rep includes its pause: \(reps[2].repDuration)")
    }

    @Test func set135x9WithSlowReps() throws {
        // 5 normal reps, 3 deliberately slow, 1 fast.
        let (reps, live) = run(try load("real-135x9"))
        try #require(reps.count == 9)
        #expect(live.count >= 8, "only the last rep (immediately re-racked) may wait for End Set")
        let mcv = reps.map(\.meanConcentricVelocity)
        let normal = mcv[0..<4], slow = mcv[5..<8]
        #expect(slow.max()! < normal.min()! * 0.6, "slow reps should read much slower: \(mcv)")
        #expect(mcv[8] > slow.max()! * 1.5, "final fast rep should read fast again: \(mcv)")
        // One deliberately slow rep (2.3 s) reads 0.30 m: the in-segment split lands a little
        // before its lockout. The others read 0.38–0.47 m.
        for r in reps { #expect((0.28...0.55).contains(r.concentricDisplacement), "ROM \(r.concentricDisplacement)") }
        // Velocity loss over the set crosses a 20% threshold.
        var tracker = SetVelocityTracker(thresholdPercent: 20)
        #expect(mcv.map { tracker.add(mcv: $0) }.contains { $0.rackIt })
    }

    // Sets where the wrist never went still between reps, so one motion segment spanned the
    // whole set. Before reps were split out within a segment, every rep waited for the end of
    // the set (the phone's live count sat at 0) and drift shrank later reps until they were
    // dropped (3 of 8 counted on the press, 2 of 8 on the pulldown).

    @Test func continuous225x10ReportsEachRepLive() throws {
        let samples = try load("real-225x10-continuous")
        let (reps, live) = run(samples)
        #expect(reps.count == 10)
        #expect(live.count == 10)
        #expect(worstDelay(samples, .benchPress) < 3, "old detector: 27 s")
        // Drift used to stretch ROM from 0.26 to 0.45 m across the set; the first 8 reps
        // (before the grinders) should now agree with each other.
        let rom = reps.prefix(8).map(\.concentricDisplacement)
        #expect(rom.max()! - rom.min()! < 0.2, "ROM \(rom)")
    }

    @Test func overheadPressBackToBack() throws {
        let samples = try load("real-ohp-140x8")
        let (reps, live) = run(samples, .overheadPress)
        #expect(reps.count == 8, "old detector: 3")
        #expect(live.count == 8)
        #expect(worstDelay(samples, .overheadPress) < 3.5)
        for r in reps { #expect((0.15...0.7).contains(r.concentricDisplacement), "ROM \(r.concentricDisplacement)") }
        // Cutting at the bottom instead of ~0.2 s into the next press keeps later reps full
        // length (0.20–0.36 m when the cut was late).
        for r in reps.dropFirst() { #expect(r.concentricDisplacement >= 0.35, "rep \(r.index) ROM \(r.concentricDisplacement)") }
    }

    // A friend's near-max 180 lb press: 5 reps, slow grinders at the end, then a failed 6th.
    // The late cut made each rep read shorter than the last (0.67 → 0.23 m) and lost rep 5.
    @Test func overheadPressGrindersKeepTheirLength() throws {
        let samples = try load("real-ohp-180x5-grind")
        let (reps, live) = run(samples, .overheadPress)
        #expect(reps.count == 5, "late cut: 4")
        #expect(live.count == 5)
        for r in reps.prefix(4) { #expect(r.concentricDisplacement >= 0.35, "rep \(r.index) ROM \(r.concentricDisplacement)") }
    }

    // 200 lb press, 7 reps then a failed 8th (not a rep). Rep 5 was held at lockout ~1.2 s;
    // leftover drift over the hold read as 3–4 cm of rise, so the top landed at the end of the
    // hold (3.03 s concentric, MCV 0.13 instead of ~0.24).
    @Test func overheadPressHeldLockoutEndsAtTheStop() throws {
        let (reps, live) = run(try load("real-ohp-200x7-hold"), .overheadPress)
        try #require(reps.count == 7, "the failed 8th must not count")
        #expect(live.count == 7)
        let r5 = reps[4]
        #expect(r5.topTime - r5.bottomTime < 2.0, "rep 5 concentric \(r5.topTime - r5.bottomTime)")
        #expect(r5.meanConcentricVelocity > 0.2, "rep 5 MCV \(r5.meanConcentricVelocity)")
    }

    @Test func latPulldownBackToBack() throws {
        let samples = try load("real-pulldown-200x8")
        let (reps, live) = run(samples, .latPulldown)
        #expect(reps.count == 8, "old detector: 2")
        #expect(live.count == 8)
        #expect(worstDelay(samples, .latPulldown) < 3.5)
    }

    // Day 2: settling under the thigh pad before rep 1 read as a short 0.15 m pull and was
    // counted (9 vs 8). Real pulls on this set are 0.36–0.71 m.
    @Test func latPulldownSettleIsNotARep() throws {
        let (reps, live) = run(try load("real-pulldown-200x8-settle"), .latPulldown)
        #expect(reps.count == 8, "0.15 m minimum: 9")
        #expect(live.count == 8)
        for r in reps { #expect(r.concentricDisplacement >= 0.3, "rep \(r.index) ROM \(r.concentricDisplacement)") }
    }

    // One-arm preacher curls: the lowering integrates short (0.29–0.51× the chord) while the
    // lifts read 0.8–0.9×, so reps 3 and 6 found no return to pair with (6 vs 8).
    @Test func oneArmCurlCountsEveryRep() throws {
        let url = try #require(Bundle.module.url(forResource: "real-curl-one-arm-8", withExtension: "csv", subdirectory: "Fixtures"))
        let arc = DebugTrace.arcSamples(csv: try String(contentsOf: url, encoding: .utf8))
        let d = ArcRepDetector(config: try #require(Exercise.curl.arcConfig))
        let live = d.process(arc)
        d.flush()
        #expect(d.reps.count == 8, "full rise check on the lowering: 6")
        #expect(live.count == 8)
    }

    // The same set logged as a one-arm curl uses the same detector.
    @Test func oneArmCurlLiftCountsTheOneArmSet() throws {
        let url = try #require(Bundle.module.url(forResource: "real-curl-one-arm-8", withExtension: "csv", subdirectory: "Fixtures"))
        let arc = DebugTrace.arcSamples(csv: try String(contentsOf: url, encoding: .utf8))
        let d = ArcRepDetector(config: try #require(Exercise.curlOneArm.arcConfig))
        _ = d.process(arc)
        d.flush()
        #expect(d.reps.count == 8)
    }

    // Preacher curls, last rep a grinder: it went up 63°, stalled 0.3 s at the sticking point,
    // then finished another 84°. The pause split it into two sweeps and neither paired (7 vs 8).
    @Test func curlGrinderWithStallIsOneRep() throws {
        let url = try #require(Bundle.module.url(forResource: "real-curl-grind-8", withExtension: "csv", subdirectory: "Fixtures"))
        let arc = DebugTrace.arcSamples(csv: try String(contentsOf: url, encoding: .utf8))
        let d = ArcRepDetector(config: try #require(Exercise.curl.arcConfig))
        let live = d.process(arc)
        d.flush()
        #expect(d.reps.count == 8, "stalled lift split in two: 7")
        #expect(live.count == 8)
        let last = try #require(d.reps.last)
        #expect(last.concentricDisplacement > 0.7)       // the whole 150°+ lift, not one half
        #expect(last.meanConcentricVelocity < d.reps[0].meanConcentricVelocity)
    }

    // Warm-up preacher curls: the arm shook for ~8 s before getting set on the pad, and that
    // read as 2 extra reps (10 vs 8). Those "reps" rose 0.31× and 2.0× the height a forearm
    // turning that far can make; real curls rise 0.56–1.08×.
    @Test func curlWarmupShakingIsNotCounted() throws {
        let url = try #require(Bundle.module.url(forResource: "real-curl-warmup-8", withExtension: "csv", subdirectory: "Fixtures"))
        let arc = DebugTrace.arcSamples(csv: try String(contentsOf: url, encoding: .utf8))
        let d = ArcRepDetector(config: try #require(Exercise.curl.arcConfig))
        let live = d.process(arc)
        d.flush()
        #expect(d.reps.count == 8, "before the rise check: 10")
        #expect(live.count == 8)
        #expect(d.reps.first.map { $0.bottomTime > 8 } == true, "first rep starts after the shaking")
    }
}
