import Foundation
import Testing
@testable import VBTCore

private func detect(_ samples: [MotionSample], config: RepDetectorConfig = RepDetectorConfig()) -> [RepResult] {
    let d = RepDetector(config: config)
    var reps = d.process(samples)
    reps += d.flush()
    return reps
}

private func relErr(_ x: Double, _ truth: Double) -> Double { abs(x - truth) / truth }

@Suite("Vertical projection")
struct ProjectionTests {
    @Test func userAccelAlongGravityIsUpward() {
        // CoreMotion reports acceleration with inverted sign: pushing the device up gives a
        // user acceleration along gravity. Watch flat, gravity −z, ua −0.1 g → +0.98 m/s² up.
        let a = VerticalProjection.upwardAcceleration(userAcceleration: Vec3(0, 0, -0.1), gravity: Vec3(0, 0, -1))
        #expect(abs(a - 0.1 * standardGravity) < 1e-9)
    }

    @Test func tiltedWatchProjectsOnlyVerticalComponent() {
        // Gravity along −x (watch on its side); horizontal user accel along z must give 0.
        let g = Vec3(-1, 0, 0)
        #expect(abs(VerticalProjection.upwardAcceleration(userAcceleration: Vec3(0, 0, 0.5), gravity: g)) < 1e-9)
        let up = VerticalProjection.upwardAcceleration(userAcceleration: Vec3(-0.2, 0, 0.5), gravity: g)
        #expect(abs(up - 0.2 * standardGravity) < 1e-9)
    }

    @Test func rawAccelRemovesGravity() {
        let g = Vec3(0, -0.6, -0.8)
        let raw = Vec3(0, -0.6, -0.8) // at rest: raw == gravity
        #expect(abs(VerticalProjection.upwardAcceleration(rawAcceleration: raw, gravity: g)) < 1e-9)
    }
}

@Suite("Filters")
struct FilterTests {
    @Test func lowPassHasUnityDCGain() {
        var f = BiquadLowPass(cutoffHz: 5, sampleRateHz: 200)
        var y = 0.0
        for _ in 0..<2000 { y = f.process(1.0) }
        #expect(abs(y - 1) < 1e-6)
    }

    @Test func lowPassAttenuatesHighFrequency() {
        var f = BiquadLowPass(cutoffHz: 5, sampleRateHz: 200)
        var peak = 0.0
        for k in 0..<2000 {
            let y = f.process(sin(2 * .pi * 50 * Double(k) / 200))
            if k > 500 { peak = max(peak, abs(y)) }
        }
        #expect(peak < 0.02) // 50 Hz is −40 dB/decade past 5 Hz → ~1%
    }

    @Test func filtfiltHasNoPhaseLag() {
        // Peak of a smooth 1 Hz bump should not move.
        let n = 400
        let x = (0..<n).map { k in exp(-pow((Double(k) - 200) / 20, 2)) }
        let y = BiquadLowPass.filtfilt(x, cutoffHz: 5, sampleRateHz: 200)
        let peakIdx = y.indices.max { y[$0] < y[$1] }!
        #expect(abs(peakIdx - 200) <= 1)
    }
}

@Suite("Rep detection + MCV")
struct RepDetectorTests {
    @Test func benchRetainsSlowPressThroughLongQuietStretch() throws {
        let samples = TraceBuilder().build([.hold(1), .move(displacement: -0.4, duration: 0.9),
                                            .cruise(velocity: 0.08, ramp: 0.2, cruise: 4.8), .hold(1)])
        let detector = RepDetector(config: Exercise.benchPress.detectorConfig)
        let live = detector.process(samples)
        try #require(live.count == 1)
        #expect(live[0].concentricDuration > 4.8)
        #expect(abs(live[0].concentricDisplacement - 0.4) < 0.05, "Measured \(live[0])")
        #expect(detector.flush().isEmpty)
    }

    @Test func benchRejectsOppositeWristPoseButAllowsSameGripAfterPause() throws {
        let rep = TraceBuilder.rep(rom: 0.4, down: 0.8, up: 0.9, lockout: 1)
        var trace = TraceBuilder().build([.hold(1)] + rep + [.hold(6)] + rep + rep)
        for index in trace.indices {
            trace[index].gravity = (9...12).contains(trace[index].t) ? Vec3(1, 0, 0) : Vec3(-1, 0, 0)
        }
        let reps = detect(trace, config: Exercise.benchPress.detectorConfig)
        try #require(reps.count == 2)
        #expect(reps[1].bottomTime > 12)
    }

    @Test func singleCleanRep() throws {
        let trace = TraceBuilder().build([.hold(1.0)] + TraceBuilder.rep(rom: 0.40, down: 1.0, up: 0.8) + [.hold(0.5)])
        let reps = detect(trace)
        try #require(reps.count == 1)
        let r = reps[0]
        #expect(relErr(r.meanConcentricVelocity, 0.40 / 0.8) < 0.03)
        #expect(relErr(r.peakConcentricVelocity, .pi * 0.40 / (2 * 0.8)) < 0.03)
        #expect(relErr(r.concentricDisplacement, 0.40) < 0.05)
        #expect(abs(r.concentricDuration - 0.8) < 0.05)
        #expect(abs(r.repDuration - 1.8) < 0.08)
        #expect(r.eccentricStart != nil)
        // Bottom should be ~1.0 s (hold) + 1.0 s (descent).
        #expect(abs(r.bottomTime - 2.0) < 0.05)
    }

    @Test func emitsRepAtLockoutWithoutFlush() throws {
        // Live feedback: the rep must come out while streaming, before End Set.
        let trace = TraceBuilder().build([.hold(1.0)] + TraceBuilder.rep(rom: 0.4, down: 1.0, up: 0.8, lockout: 0.6))
        let d = RepDetector()
        var emittedAt: Double?
        for s in trace where emittedAt == nil {
            if !d.process(s).isEmpty { emittedAt = s.t }
        }
        let t = try #require(emittedAt)
        let lockout = 1.0 + 1.8
        #expect(t > lockout && t < lockout + 0.5)
    }

    @Test func fatiguingSetWithNoiseAndBias() throws {
        // 8 reps slowing from 0.7 s to 1.6 s concentric; realistic sensor noise + bias.
        let ups = [0.70, 0.75, 0.80, 0.90, 1.00, 1.15, 1.35, 1.60]
        var pieces: [TraceBuilder.Piece] = [.hold(1.5)]
        for u in ups { pieces += TraceBuilder.rep(rom: 0.42, down: 0.9, up: u, lockout: 0.5) }
        pieces.append(.hold(1.0))
        let trace = TraceBuilder(noiseSD: 0.08, bias: 0.15, seed: 7).build(pieces)

        let reps = detect(trace)
        try #require(reps.count == ups.count)
        for (r, u) in zip(reps, ups) {
            #expect(relErr(r.meanConcentricVelocity, 0.42 / u) < 0.05, "rep \(r.index): \(r.meanConcentricVelocity) vs \(0.42 / u)")
        }
        // Velocity loss of the last rep vs the first should be ~ 1 − 0.70/1.60 = 56%.
        var tracker = SetVelocityTracker(thresholdPercent: 20)
        let feedback = reps.map { tracker.add(mcv: $0.meanConcentricVelocity) }
        #expect(abs(feedback.last!.dropPercent - 56.25) < 3)
        // Rep 4 is the first single rep over 20% (0.70/0.90 → 22%), but the average of reps 3–4 is
        // only ~17% down, so the target is hit at rep 5 (30% down, reps 4–5 average ~26%).
        #expect(feedback.firstIndex { $0.rackIt } == 4)
    }

    @Test func touchAndGoWithMinimalLockout() throws {
        // 5 reps with only 0.1 s at the top — one segment containing several reps.
        var pieces: [TraceBuilder.Piece] = [.hold(1.0)]
        for _ in 0..<5 { pieces += TraceBuilder.rep(rom: 0.38, down: 0.8, up: 0.7, lockout: 0.1) }
        pieces.append(.hold(1.0))
        let reps = detect(TraceBuilder(noiseSD: 0.05, bias: 0.1, seed: 3).build(pieces))
        try #require(reps.count == 5)
        // Middle reps land within 1%; the first and last read 7–9% low (the first piece of the
        // segment holds the setup, the last ends with it). Was 6% before in-segment splitting.
        for r in reps { #expect(relErr(r.meanConcentricVelocity, 0.38 / 0.7) < 0.10) }
    }

    @Test func pausedRepsLinkEccentricAcrossPause() throws {
        // Competition pause: 1.0 s on the chest splits eccentric and concentric segments.
        var pieces: [TraceBuilder.Piece] = [.hold(1.0)]
        for _ in 0..<3 { pieces += TraceBuilder.rep(rom: 0.40, down: 1.0, up: 0.9, pause: 1.0, lockout: 0.6) }
        let reps = detect(TraceBuilder(noiseSD: 0.05, seed: 11).build(pieces))
        try #require(reps.count == 3)
        for r in reps {
            #expect(relErr(r.meanConcentricVelocity, 0.40 / 0.9) < 0.04)
            #expect(r.eccentricStart != nil)
            #expect(abs(r.repDuration - 2.9) < 0.15)
        }
    }

    @Test func grinderWithConstantVelocityIsNotSplit() throws {
        // Slow grind: 0.15 m/s cruise for 0.6 s with ~zero acceleration mid-rep.
        let pieces: [TraceBuilder.Piece] = [
            .hold(1.0),
            .move(displacement: -0.40, duration: 1.0),
            .cruise(velocity: 0.20, ramp: 0.6, cruise: 0.6),
            .hold(0.8),
        ]
        let trace = TraceBuilder(noiseSD: 0.03, seed: 5).build(pieces)
        let reps = detect(trace)
        try #require(reps.count == 1)
        // Up displacement = 2 * (0.20 * 0.6 / 2) + 0.20 * 0.6 = 0.24 m over 1.8 s.
        #expect(relErr(reps[0].meanConcentricVelocity, 0.24 / 1.8) < 0.08)
    }

    @Test func unrackAndRerackAreIgnored() {
        let pieces: [TraceBuilder.Piece] = [
            .hold(0.5),
            .move(displacement: 0.05, duration: 0.4),   // lift off hooks
            .move(displacement: -0.03, duration: 0.5),  // settle over chest
            .hold(1.5),
            .move(displacement: 0.03, duration: 0.5),   // walk back
            .move(displacement: -0.06, duration: 0.4),  // into hooks
            .hold(0.5),
        ]
        #expect(detect(TraceBuilder(noiseSD: 0.08, seed: 9).build(pieces)).isEmpty)
    }

    @Test func pureNoiseProducesNoReps() {
        let trace = TraceBuilder(noiseSD: 0.15, bias: 0.2, seed: 13).build([.hold(20)])
        #expect(detect(trace).isEmpty)
    }

    @Test func worksAt100HzFallbackRate() throws {
        var cfg = RepDetectorConfig()
        cfg.nominalSampleRate = 100
        var pieces: [TraceBuilder.Piece] = [.hold(1.0)]
        for u in [0.6, 0.8, 1.0] { pieces += TraceBuilder.rep(rom: 0.4, down: 0.9, up: u) }
        let reps = detect(TraceBuilder(rate: 100, noiseSD: 0.05, seed: 21).build(pieces), config: cfg)
        try #require(reps.count == 3)
        for (r, u) in zip(reps, [0.6, 0.8, 1.0]) { #expect(relErr(r.meanConcentricVelocity, 0.4 / u) < 0.05) }
    }

    @Test func eventsRecordBoundariesForDebugDump() {
        let d = RepDetector()
        d.process(TraceBuilder().build([.hold(1.0)] + TraceBuilder.rep(rom: 0.4, down: 1, up: 0.8)))
        d.flush()
        #expect(d.events.contains { if case .segmentStart = $0 { true } else { false } })
        #expect(d.events.contains { if case .rep = $0 { true } else { false } })
    }
}

@Suite("Velocity loss")
struct VelocityLossTests {
    @Test func percentDrop() {
        #expect(abs(VelocityLoss.percent(best: 0.5, current: 0.4) - 20) < 1e-9)
        #expect(VelocityLoss.percent(best: 0.5, current: 0.6) == 0)
        #expect(VelocityLoss.percent(best: 0, current: 0.6) == 0)
    }

    @Test func bestCanBeALaterRep() {
        // Rep 1 is often slower than rep 2 (grooving in) — best must update.
        var t = SetVelocityTracker(thresholdPercent: 20)
        _ = t.add(mcv: 0.50)
        let r2 = t.add(mcv: 0.55)
        #expect(r2.dropPercent == 0 && r2.bestMCV == 0.55)
        let r3 = t.add(mcv: 0.45)
        #expect(abs(r3.dropPercent - 18.18) < 0.01 && !r3.rackIt)
        // 0.44 is 20% down, but the last two average 0.445 (19%): not yet.
        let r4 = t.add(mcv: 0.44)
        #expect(!r4.rackIt)
        let r5 = t.add(mcv: 0.40)
        #expect(r5.rackIt && r5.firstRackIt)
        let r6 = t.add(mcv: 0.39)
        #expect(r6.rackIt && !r6.firstRackIt)
        #expect(abs(t.velocityLossPercent! - (1 - 0.39 / 0.55) * 100) < 1e-9)
    }

    @Test func oneMisreadRepDoesNotBuzz() {
        // Light bench from a real set: rep 3 misread at 1.07 among ~1.5 m/s reps.
        var t = SetVelocityTracker(thresholdPercent: 20)
        let fb = [1.45, 1.50, 1.07, 1.56, 1.69, 1.47, 1.57, 1.62].map { t.add(mcv: $0) }
        #expect(!fb.contains { $0.rackIt })
    }

    @Test func aSlowRepAfterASlowingRepBuzzesRightAway() {
        var t = SetVelocityTracker(thresholdPercent: 20)
        let fb = [0.70, 0.59, 0.30, 0.23].map { t.add(mcv: $0) }
        #expect(fb.firstIndex { $0.rackIt } == 2)
    }
}

@Suite("Robustness across noise seeds")
struct RobustnessTests {
    @Test(arguments: 1...25)
    func fatiguingSetIsStable(seed: Int) throws {
        var rng = SplitMix64(seed: UInt64(seed) &* 7919)
        let ups = (0..<8).map { 0.65 + Double($0) * 0.12 }
        // Ranges match real recordings: wrist ROM 0.41–0.47 m, descents 0.6–1.2 s.
        // (Gentler synthetic cosines — 0.30 m over 1.3 s — have mid-descent accelerations
        // so small they're indistinguishable from stillness, which real reps never showed.)
        let rom = Double.random(in: 0.38...0.50, using: &rng)
        let bias = Double.random(in: -0.15...0.15, using: &rng) // real watch: < 0.1 m/s² at rest
        var pieces: [TraceBuilder.Piece] = [.hold(1.5)]
        for u in ups { pieces += TraceBuilder.rep(rom: rom, down: Double.random(in: 0.6...1.2, using: &rng), up: u,
                                                  lockout: Double.random(in: 0.3...1.0, using: &rng)) }
        pieces.append(.hold(1.0))
        let trace = TraceBuilder(noiseSD: 0.10, bias: bias, seed: UInt64(seed)).build(pieces)
        let d = RepDetector()
        let reps = d.process(trace) + d.flush()
        try #require(reps.count == ups.count, "seed \(seed): \(reps.count) reps")
        for (r, u) in zip(reps, ups) {
            // 198/200 reps land within 7%; the worst (a 0.3 s lockout between reps) is 9%.
            #expect(relErr(r.meanConcentricVelocity, rom / u) < 0.10, "seed \(seed) rep \(r.index)")
        }
    }
}
