import Foundation

/// One vertical-acceleration sample. `t` in seconds (any monotonic clock), `a` = upward
/// acceleration in m/s² with gravity removed.
public struct MotionSample: Sendable, Equatable, Codable {
    public var t: Double
    public var a: Double
    /// Gravity direction in the device frame, when known. Used to reject "reps" during
    /// which the wrist rotates a lot (walking to the bench, lying down, re-racking).
    public var gravity: Vec3?
    public init(t: Double, a: Double, gravity: Vec3? = nil) { self.t = t; self.a = a; self.gravity = gravity }
}

public struct RepResult: Sendable, Equatable, Codable {
    /// 1-based rep number within the set.
    public var index: Int
    /// Start of the eccentric (lowering) phase, if one was seen.
    public var eccentricStart: Double?
    /// Bottom of the rep (velocity crosses from down to up).
    public var bottomTime: Double
    /// Top of the rep (velocity returns to zero at lockout).
    public var topTime: Double
    /// Mean concentric velocity, m/s.
    public var meanConcentricVelocity: Double
    /// Peak concentric velocity, m/s.
    public var peakConcentricVelocity: Double
    /// Concentric displacement (range of motion of the wrist), m.
    public var concentricDisplacement: Double

    public var concentricDuration: Double { topTime - bottomTime }
    /// Eccentric start → lockout (or just the concentric phase if no eccentric was seen).
    public var repDuration: Double { topTime - (eccentricStart ?? bottomTime) }
}

public struct RepDetectorConfig: Sendable, Codable, Equatable {
    /// Nominal sample rate, used only for the first sample's dt.
    public var nominalSampleRate: Double = 200
    /// Causal low-pass cutoff for stillness detection.
    public var lowPassCutoffHz: Double = 5
    /// Zero-phase low-pass cutoff for segment analysis (integration already smooths, so
    /// this can be wider; too low smears the abrupt stop at lockout and lowers MCV).
    public var analysisCutoffHz: Double = 15
    /// |filtered accel| below this counts as "quiet", m/s². (Holding a loaded bar at
    /// lockout shows ±0.2–0.4 m/s² of tremor on the wrist.)
    public var stillAccelThreshold: Double = 0.5
    /// Quiet this long (and not mid-press, see `midPressFraction`) → segment ends.
    public var minStillDuration: Double = 0.3
    /// A leaky velocity estimate must be under this to settle, m/s. Catches the middle of a
    /// smooth descent, where acceleration passes through zero but the bar moves at ~0.3–0.4.
    /// The leak (`velocityGateTimeConstant`) keeps setup drift from blocking lockout.
    /// Tuned on real recordings (settle reliably at ≥ 0.25) and slow synthetic descents
    /// (which read 0.27–0.30 mid-descent).
    public var stillVelocityGate: Double = 0.25
    public var velocityGateTimeConstant: Double = 1.5
    /// A slow press can look "still" (near-constant speed), and so can a pause on the chest.
    /// Don't end the segment until the bar has risen back this fraction of the way from
    /// its lowest point to where the segment started.
    public var midPressFraction: Double = 0.7
    /// The top of a press is refined to the start of the first quiet stretch this long…
    public var lockoutQuietDuration: Double = 0.15
    /// …where the bar has slowed below this fraction of the rep's peak velocity.
    public var lockoutVelocityFraction: Double = 0.25
    /// Below this depth (m) the segment doesn't count as "in a rep" for the check above.
    public var midPressMinDepth: Double = 0.06
    /// Quiet this long → segment ends regardless of the velocity estimate.
    /// (Accelerometer alone can't tell "still" from "constant velocity", so this is
    /// deliberately long to avoid splitting slow grinders.)
    public var longStillDuration: Double = 2.0
    /// Samples kept from before motion onset (stillness detection lags slightly).
    public var preRollDuration: Double = 0.3
    /// Time constant of the accelerometer-bias estimate, updated only while still.
    public var biasTimeConstant: Double = 0.5
    /// CoreMotion's user acceleration is already bias-compensated; real recordings show
    /// < 0.1 m/s² at rest. Cap our estimate so a bad reading can't poison a set.
    public var maxBias: Double = 0.2
    /// Only learn bias after being quiet this long.
    public var biasSettleDuration: Double = 0.3
    /// Velocity runs with less displacement than this are treated as noise, m.
    public var phaseNoiseDisplacement: Double = 0.02
    /// Minimum concentric range of motion for a rep, m (unrack/rerack are smaller).
    public var minConcentricDisplacement: Double = 0.12
    /// Minimum eccentric range for it to be linked to a rep, m.
    public var minEccentricDisplacement: Double = 0.08
    /// Phase boundaries are trimmed to where |v| exceeds max(floor, fraction × peak).
    public var boundaryVelocityFraction: Double = 0.02
    public var boundaryVelocityFloor: Double = 0.01
    public var minConcentricDuration: Double = 0.15
    /// A rep needs a lowering phase before the press (rejects unracking, which starts up).
    public var requireEccentric: Bool = true
    /// Allowed eccentric ÷ concentric distance ratio. Loose on purpose: a slow grinder
    /// followed by an immediate re-rack can integrate to a lopsided ratio (seen 0.22 on
    /// a real last rep); wrist rotation is what rejects setup/re-rack motion.
    public var eccentricRatioRange: ClosedRange<Double> = 0.15...5
    /// Reject "reps" during which the wrist rotates more than this (setup, re-rack).
    /// Real bench reps rotate the wrist ~20°; walking/lying down/re-racking 60–90°.
    public var maxWristRotationDegrees: Double = 40
    public var maxConcentricDuration: Double = 8
    /// A paused rep's eccentric (from the previous segment) is linked if within this window.
    public var maxPauseDuration: Double = 5
    /// Safety valve: force-analyze a segment that never settles.
    public var maxSegmentDuration: Double = 45
    /// The working direction is down (lat pulldown): the vertical signal is flipped so the
    /// pull reads as the "concentric up" phase and everything else stays the same.
    public var invertVertical: Bool = false
    /// The rep starts with the concentric (overhead press, deadlift, pulldown): the lifter is
    /// still at the bottom, lifts, then lowers. The required eccentric comes *after* the
    /// concentric, and a segment only ends once the bar is back down.
    public var concentricFirst: Bool = false

    public init() {}
}

/// Debug events for calibration dumps.
public enum DetectorEvent: Sendable, Equatable, Codable {
    case segmentStart(t: Double)
    case segmentEnd(t: Double)
    case rep(RepResult)
}

/// Streaming rep detector. Feed samples in time order; reps come out when the lifter
/// settles at lockout (or on `flush()` at end of set).
public final class RepDetector {
    public let config: RepDetectorConfig
    public private(set) var reps: [RepResult] = []
    public private(set) var events: [DetectorEvent] = []

    private enum State { case still, moving }
    private var state: State = .still
    private var lp: BiquadLowPass
    private var lpPrimed = false
    private var bias = 0.0
    private var segmentBias = 0.0
    private var preRoll: [(sample: MotionSample, bias: Double)] = []
    private var segment: [MotionSample] = []
    private var vGate = 0.0
    private var lastT: Double?
    private var quietSince: Double?
    private var nextShapeCheck = -Double.infinity
    /// Eccentric that ended a segment with no concentric (paused at the chest).
    private var pendingEccentric: (start: Double, end: Double, displacement: Double)?
    /// Concentric-first lifts: a concentric that ended a segment (long hold at lockout)
    /// waiting for its eccentric at the start of the next one.
    private var pendingConcentric: SegmentAnalyzer.Candidate?

    public init(config: RepDetectorConfig = RepDetectorConfig()) {
        self.config = config
        self.lp = BiquadLowPass(cutoffHz: config.lowPassCutoffHz, sampleRateHz: config.nominalSampleRate)
    }

    public var isMoving: Bool { state == .moving }

    /// Process one sample; returns any reps completed by it.
    @discardableResult
    public func process(_ input: MotionSample) -> [RepResult] {
        var s = input
        if config.invertVertical { s.a = -s.a }
        let dt: Double
        if let lt = lastT {
            guard s.t > lt else { return [] } // drop duplicates / out-of-order samples
            dt = min(s.t - lt, 0.1)
        } else {
            dt = 1 / config.nominalSampleRate
        }
        lastT = s.t

        let ac = s.a - (state == .moving ? segmentBias : bias)
        if !lpPrimed { lp.reset(to: ac); lpPrimed = true }
        let af = lp.process(ac)

        let quiet = abs(af) < config.stillAccelThreshold
        if quiet {
            if quietSince == nil { quietSince = s.t }
        } else {
            quietSince = nil
        }
        let quietDuration = quietSince.map { s.t - $0 } ?? 0

        switch state {
        case .still:
            if quiet {
                // Only let samples near the current bias update it: the first few samples
                // of a real movement are still "quiet" (filter lag) and must not leak in.
                if quietDuration >= config.biasSettleDuration, abs(s.a - bias) < config.stillAccelThreshold {
                    let alpha = min(1, dt / config.biasTimeConstant)
                    bias = min(config.maxBias, max(-config.maxBias, bias + alpha * (s.a - bias)))
                }
                preRoll.append((s, bias))
                if let first = preRoll.first, s.t - first.sample.t > config.preRollDuration {
                    preRoll.removeFirst(preRoll.count / 4 + 1)
                }
                return []
            }
            state = .moving
            // Bias as it was at the start of the pre-roll, before any movement leaked in.
            segmentBias = preRoll.first?.bias ?? bias
            segment = preRoll.map { MotionSample(t: $0.sample.t, a: $0.sample.a - segmentBias, gravity: $0.sample.gravity) }
            segment.append(MotionSample(t: s.t, a: s.a - segmentBias, gravity: s.gravity))
            preRoll.removeAll(keepingCapacity: true)
            vGate = 0
            for k in segment.indices.dropFirst() {
                vGate += 0.5 * (segment[k].a + segment[k - 1].a) * (segment[k].t - segment[k - 1].t)
            }
            events.append(.segmentStart(t: segment[0].t))
            return []

        case .moving:
            segment.append(MotionSample(t: s.t, a: ac, gravity: s.gravity))
            vGate = (vGate + ac * dt) * exp(-dt / config.velocityGateTimeConstant)
            var settled = quiet && quietDuration >= config.longStillDuration
            if !settled, quiet, quietDuration >= config.minStillDuration, abs(vGate) < config.stillVelocityGate,
               s.t >= nextShapeCheck {
                nextShapeCheck = s.t + 0.1
                settled = !SegmentAnalyzer.isMidPress(segment, config: config)
            }
            let overflow = s.t - segment[0].t > config.maxSegmentDuration
            guard settled || overflow else { return [] }
            return closeSegment()
        }
    }

    @discardableResult
    public func process(_ samples: [MotionSample]) -> [RepResult] {
        samples.flatMap { process($0) }
    }

    /// End of set: analyze whatever motion is still buffered.
    @discardableResult
    public func flush() -> [RepResult] {
        guard state == .moving else { return [] }
        return closeSegment()
    }

    private func closeSegment() -> [RepResult] {
        let samples = segment
        segment.removeAll(keepingCapacity: true)
        state = .still
        // Re-seed stillness bias tracking from where we are now.
        bias = segmentBias
        events.append(.segmentEnd(t: samples.last?.t ?? 0))

        let analysis = SegmentAnalyzer.analyze(samples, config: config)
        if config.concentricFirst { return emitConcentricFirst(analysis) }
        var out: [RepResult] = []
        for (k, cand) in analysis.reps.enumerated() {
            var ecc = cand.eccentricStart
            var eccDisp = cand.eccentricDisplacement
            if k == 0, ecc == nil, let pending = pendingEccentric,
               cand.bottomTime - pending.end <= config.maxPauseDuration {
                ecc = pending.start
                eccDisp = pending.displacement
            }
            if config.requireEccentric {
                guard let d = eccDisp, d > 0,
                      config.eccentricRatioRange.contains(d / cand.displacement) else { continue }
            }
            let rep = RepResult(
                index: reps.count + 1,
                eccentricStart: ecc,
                bottomTime: cand.bottomTime,
                topTime: cand.topTime,
                meanConcentricVelocity: cand.mcv,
                peakConcentricVelocity: cand.peak,
                concentricDisplacement: cand.displacement
            )
            reps.append(rep)
            events.append(.rep(rep))
            out.append(rep)
        }
        pendingEccentric = analysis.trailingEccentric
        return out
    }

    private func emitConcentricFirst(_ analysis: SegmentAnalyzer.Analysis) -> [RepResult] {
        var out: [RepResult] = []
        func ratioOK(_ ecc: Double, _ conc: Double) -> Bool {
            ecc > 0 && config.eccentricRatioRange.contains(ecc / conc)
        }
        if let pc = pendingConcentric, let le = analysis.leadingEccentric,
           le.start - pc.topTime <= config.maxPauseDuration, ratioOK(le.displacement, pc.displacement) {
            out.append(emit(pc))
        }
        pendingConcentric = nil
        for cand in analysis.reps {
            if config.requireEccentric {
                guard let d = cand.eccentricDisplacement, ratioOK(d, cand.displacement) else { continue }
            }
            out.append(emit(cand))
        }
        pendingConcentric = analysis.trailingConcentric
        return out
    }

    private func emit(_ cand: SegmentAnalyzer.Candidate) -> RepResult {
        let rep = RepResult(
            index: reps.count + 1,
            eccentricStart: config.concentricFirst ? nil : cand.eccentricStart,
            bottomTime: cand.bottomTime,
            topTime: cand.topTime,
            meanConcentricVelocity: cand.mcv,
            peakConcentricVelocity: cand.peak,
            concentricDisplacement: cand.displacement
        )
        reps.append(rep)
        events.append(.rep(rep))
        return rep
    }
}

/// Offline analysis of one bounded movement segment (velocity ≈ 0 at both ends).
public enum SegmentAnalyzer {
    public struct Candidate: Sendable, Equatable {
        public var eccentricStart: Double?
        /// Lowering distance (positive, m), when an eccentric was found in the segment.
        public var eccentricDisplacement: Double?
        public var bottomTime: Double
        public var topTime: Double
        public var mcv: Double
        public var peak: Double
        public var displacement: Double
    }

    public struct Analysis: Sendable {
        public var reps: [Candidate]
        /// A big downward phase at the end of the segment (paused rep: bar resting on chest).
        public var trailingEccentric: (start: Double, end: Double, displacement: Double)?
        /// Concentric-first: a valid concentric that is the segment's last phase (no
        /// eccentric yet), and a big downward phase that opens the segment.
        public var trailingConcentric: Candidate?
        public var leadingEccentric: (start: Double, end: Double, displacement: Double)?
        /// Drift-corrected segment velocity, for debugging.
        public var velocity: [Double]
    }

    struct Phase {
        var sign: Int
        var start: Int
        var end: Int
        var displacement: Double
    }

    public static func analyze(_ samples: [MotionSample], config: RepDetectorConfig) -> Analysis {
        let n = samples.count
        guard n >= 8, let t0 = samples.first?.t, let t1 = samples.last?.t, t1 > t0 else {
            return Analysis(reps: [], trailingEccentric: nil, trailingConcentric: nil, leadingEccentric: nil, velocity: [])
        }
        let fs = Double(n - 1) / (t1 - t0)
        let t = samples.map(\.t)
        let a = BiquadLowPass.filtfilt(samples.map(\.a), cutoffHz: config.analysisCutoffHz, sampleRateHz: fs)

        // Segment velocity with ZUPT at both ends (the lifter is still before and after).
        var v = Integrate.cumulative(a[...], t[...])
        Integrate.detrendToZeroEnds(&v, t[...])

        let phases = findPhases(v: v, t: t, noise: config.phaseNoiseDisplacement)

        var reps: [Candidate] = []
        var trailingConcentric: Candidate?
        for (i, p) in phases.enumerated() where p.sign > 0 {
            guard p.end - p.start >= 2 else { continue }

            // Pass 1: re-integrate the up phase with v = 0 at both ends, then trim the
            // near-zero tails (e.g. sitting at lockout before the segment closed) so the
            // boundaries land where the bar actually starts/stops moving.
            var vc = Integrate.cumulative(a[p.start...p.end], t[p.start...p.end])
            Integrate.detrendToZeroEnds(&vc, t[p.start...p.end])
            let (lo, hi) = trimNearZero(vc, fraction: config.boundaryVelocityFraction, floor: config.boundaryVelocityFloor)
            let bottom = p.start + lo
            var top = p.start + hi
            // Lockout = where the final deceleration ends: acceleration goes quiet while the
            // bar is nearly stopped. Small leftover drift can otherwise carry the "up" phase
            // through a short lockout pause into the next rep.
            if let peakIdx = vc.indices.max(by: { vc[$0] < vc[$1] }) {
                let peakV = vc[peakIdx]
                let need = max(2, Int(config.lockoutQuietDuration * fs))
                var run = 0
                var k = p.start + peakIdx
                while k <= top {
                    if abs(a[k]) < config.stillAccelThreshold { run += 1 } else { run = 0 }
                    if run >= need {
                        let start = k - run + 1
                        if vc[start - p.start] < config.lockoutVelocityFraction * peakV { top = max(bottom + 2, start); break }
                    }
                    k += 1
                }
            }
            let dur = t[top] - t[bottom]
            guard dur >= config.minConcentricDuration, dur <= config.maxConcentricDuration,
                  top - bottom >= 2 else { continue }

            // Pass 2: zero-velocity reset at the refined bottom and top. Kills drift
            // accumulated during the eccentric and over the concentric itself.
            vc = Integrate.cumulative(a[bottom...top], t[bottom...top])
            Integrate.detrendToZeroEnds(&vc, t[bottom...top])
            let disp = Integrate.trapz(vc, t[bottom...top])
            guard disp >= config.minConcentricDisplacement else { continue }

            var eccStart: Double?
            var eccDisp: Double?
            var repStartIndex = bottom
            var repEndIndex = top
            if config.concentricFirst {
                // The lowering that follows the lift.
                if i + 1 < phases.count, phases[i + 1].sign < 0,
                   phases[i + 1].displacement <= -config.minEccentricDisplacement {
                    let e = phases[i + 1]
                    eccStart = t[e.start]
                    eccDisp = -e.displacement
                    repEndIndex = e.end
                }
            } else if i > 0, phases[i - 1].sign < 0,
               phases[i - 1].displacement <= -config.minEccentricDisplacement {
                let e = phases[i - 1]
                let ve = v[e.start...e.end].map { -$0 }
                let (elo, _) = trimNearZero(ve, fraction: config.boundaryVelocityFraction, floor: config.boundaryVelocityFloor)
                eccStart = t[e.start + elo]
                eccDisp = -e.displacement
                repStartIndex = e.start + elo
            }

            // Wrist rotation over the whole rep, relative to lockout.
            if let ref = samples[top].gravity {
                let maxAngle = samples[repStartIndex...max(top, repEndIndex)].compactMap { $0.gravity?.angle(to: ref) }.max() ?? 0
                guard maxAngle <= config.maxWristRotationDegrees else { continue }
            }

            let cand = Candidate(
                eccentricStart: eccStart,
                eccentricDisplacement: eccDisp,
                bottomTime: t[bottom],
                topTime: t[top],
                mcv: disp / dur,
                peak: vc.max() ?? 0,
                displacement: disp
            )
            if config.concentricFirst, eccDisp == nil, i == phases.count - 1 {
                trailingConcentric = cand
            } else {
                reps.append(cand)
            }
        }

        var trailing: (Double, Double, Double)?
        if let last = phases.last, last.sign < 0,
           last.displacement <= -config.minEccentricDisplacement {
            trailing = (t[last.start], t[last.end], -last.displacement)
        }
        var leading: (Double, Double, Double)?
        if let first = phases.first, first.sign < 0,
           first.displacement <= -config.minEccentricDisplacement {
            leading = (t[first.start], t[first.end], -first.displacement)
        }
        return Analysis(reps: reps, trailingEccentric: trailing, trailingConcentric: trailingConcentric,
                        leadingEccentric: leading, velocity: v)
    }

    /// Debug: (sign, startTime, endTime, displacement) for each phase of a window.
    public static func phaseSummary(_ samples: [MotionSample], config: RepDetectorConfig) -> [(Int, Double, Double, Double)] {
        let n = samples.count
        guard n >= 8, let t0 = samples.first?.t, let t1 = samples.last?.t, t1 > t0 else { return [] }
        let t = samples.map(\.t)
        let a = BiquadLowPass.filtfilt(samples.map(\.a), cutoffHz: config.analysisCutoffHz, sampleRateHz: Double(n - 1) / (t1 - t0))
        var v = Integrate.cumulative(a[...], t[...])
        Integrate.detrendToZeroEnds(&v, t[...])
        return findPhases(v: v, t: t, noise: config.phaseNoiseDisplacement).map { ($0.sign, t[$0.start], t[$0.end], $0.displacement) }
    }

    /// True when the bar hasn't come back up near where the segment started: either
    /// partway through a (slow) press or paused on the chest. Lockout is the only place a
    /// segment should end.
    public static func isMidPress(_ samples: [MotionSample], config: RepDetectorConfig) -> Bool {
        let n = samples.count
        guard n >= 8, let t0 = samples.first?.t, let t1 = samples.last?.t, t1 > t0 else { return false }
        let fs = Double(n - 1) / (t1 - t0)
        let t = samples.map(\.t)
        let a = BiquadLowPass.filtfilt(samples.map(\.a), cutoffHz: config.analysisCutoffHz, sampleRateHz: fs)
        var v = Integrate.cumulative(a[...], t[...])
        Integrate.detrendToZeroEnds(&v, t[...])
        var pos = Integrate.cumulative(v[...], t[...])
        // Concentric-first lifts start at the bottom: "back where we started" means back down.
        if config.concentricFirst { pos = pos.map { -$0 } }
        guard let low = pos.min(), let end = pos.last else { return false }
        let depth = -low
        guard depth >= config.midPressMinDepth else { return false }
        return (end - low) < config.midPressFraction * depth
    }

    /// Indices of the first/last samples where v rises above the boundary threshold
    /// (keeping one sample of margin). v is assumed positive within the phase.
    static func trimNearZero<C: RandomAccessCollection>(_ v: C, fraction: Double, floor: Double) -> (Int, Int)
        where C.Element == Double, C.Index == Int {
        let n = v.count
        guard n > 2 else { return (0, max(0, n - 1)) }
        let base = v.startIndex
        let peak = v.max() ?? 0
        let thr = max(floor, fraction * peak)
        var lo = 0
        while lo < n - 1, v[base + lo] < thr { lo += 1 }
        var hi = n - 1
        while hi > lo, v[base + hi] < thr { hi -= 1 }
        return (max(0, lo - 1), min(n - 1, hi + 1))
    }

    /// Split velocity into sign runs, drop runs smaller than `noise` metres, merge
    /// neighbouring runs of the same sign.
    static func findPhases(v: [Double], t: [Double], noise: Double) -> [Phase] {
        guard !v.isEmpty else { return [] }
        var runs: [Phase] = []
        var start = 0
        var sign = v[0] > 0 ? 1 : -1
        func displacement(_ s: Int, _ e: Int) -> Double {
            guard e > s else { return 0 }
            var d = 0.0
            for k in (s + 1)...e { d += 0.5 * (v[k] + v[k - 1]) * (t[k] - t[k - 1]) }
            return d
        }
        for k in 1..<v.count {
            let sk = v[k] > 0 ? 1 : -1
            if sk != sign {
                runs.append(Phase(sign: sign, start: start, end: k - 1, displacement: displacement(start, k - 1)))
                start = k - 1 // share the crossing sample so phases are contiguous
                sign = sk
            }
        }
        runs.append(Phase(sign: sign, start: start, end: v.count - 1, displacement: displacement(start, v.count - 1)))

        let significant = runs.filter { abs($0.displacement) >= noise }
        var merged: [Phase] = []
        for r in significant {
            if var last = merged.last, last.sign == r.sign {
                last.end = r.end
                last.displacement = displacement(last.start, last.end)
                merged[merged.count - 1] = last
            } else {
                merged.append(r)
            }
        }
        return merged
    }
}
