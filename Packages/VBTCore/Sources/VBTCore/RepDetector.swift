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
    /// …and the bar rises less than this after it, m (a grinder slows and goes quiet long
    /// before lockout).
    public var lockoutMaxRemainingRise: Double = 0.03
    /// A quiet stretch that starts with the bar stopped (|v| below this, m/s) is a held
    /// lockout, and the rise after it may also include leftover integration drift…
    public var lockoutStoppedVelocity: Double = 0.03
    /// …of up to this much per second of hold, m/s. (Without it, a 2 s hold overhead read as
    /// 3–4 cm of "rise" and the top landed at the end of the hold, halving MCV.)
    public var lockoutHoldDriftRate: Double = 0.04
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
    /// Reject post-set movement with a very different wrist pose from the first lockout.
    public var maxLockoutChangeDegrees: Double?
    /// Retry a missed first press from a quiet start after moving into position.
    public var retryAfterSetup: Bool?
    public var maxConcentricDuration: Double = 8
    /// A paused rep's eccentric (from the previous segment) is linked if within this window.
    public var maxPauseDuration: Double = 5
    /// Safety valve: force-analyze a segment that never settles.
    public var maxSegmentDuration: Double = 45
    /// Back-to-back reps never let the wrist go still, so one segment can span a whole set:
    /// its reps only come out at the end, and velocity drift over 20+ s shrinks later reps
    /// below `minConcentricDisplacement`. So the segment is also split at each rep's
    /// turnaround (lockout for bench and squat, the bottom for concentric-first lifts), found
    /// with a leaky velocity estimate that restarts at every split. A split only sticks when
    /// the piece before it holds a rep, so motion that isn't a rep never cuts one in half.
    public var splitWithinSegments: Bool = true
    /// The closing phase of a rep (concentric, or the lowering for concentric-first lifts)
    /// must cover this fraction of the minimum rep range before a split is tried.
    public var splitClosingFraction: Double = 0.6
    /// …and the bar must move back this far in the opposite direction, m.
    public var splitReverseDisplacement: Double = 0.03
    /// Hysteresis of the split detector's direction, m/s.
    public var splitVelocityHysteresis: Double = 0.05
    /// Leak of the split detector's velocity (bounds drift between splits), s.
    public var splitVelocityTimeConstant: Double = 2.0
    /// Time constant of the split detector's bias estimate (a running mean of acceleration;
    /// over whole reps the true mean is zero), s.
    public var splitBiasTimeConstant: Double = 3.0
    /// Where to split is taken from a second, less leaky copy of the estimate: the fast leak
    /// that makes turnarounds easy to spot also pulls its zero crossing early after a long
    /// press (by about distance ÷ time constant in m/s). Time constant, s…
    public var splitPlacementTimeConstant: Double = 8.0
    /// …and how long to wait for it to cross zero after the trigger, s.
    public var splitPlacementWait: Double = 0.4
    /// Eccentric-first lifts: each piece is analyzed this far past its split, s (see `trySplit`).
    public var splitOverlap: Double = 0.25
    /// …for as long as the speed since the split stays under this, m/s.
    public var splitOverlapRestSpeed: Double = 0.08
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
    private var firstLockout: Vec3?
    private var nextShapeCheck = -Double.infinity
    /// Eccentric that ended a segment with no concentric (paused at the chest).
    private var pendingEccentric: (start: Double, end: Double, displacement: Double)?
    /// Concentric-first lifts: a concentric that ended a segment (long hold at lockout)
    /// waiting for its eccentric at the start of the next one.
    private var pendingConcentric: SegmentAnalyzer.Candidate?
    /// Split detector (see `splitWithinSegments`): velocity and position since the last split.
    private var split = SplitTracker()
    /// Turnarounds in the current segment where a split was tried but found no rep (e.g. the
    /// piece was all setup). A later split may start from one of them instead: with setup
    /// motion in front, a long piece's drift can merge the first rep into the setup.
    private var failedSplits: [Int] = []

    private struct SplitTracker {
        /// Slow average of acceleration: leftover bias, which would otherwise build up in `v`.
        var aMean = 0.0
        var v = 0.0
        var p = 0.0
        /// Sign of `v` on the previous sample, and where it last crossed zero.
        var rawSign = 0
        var zeroIndex = 0
        var zeroPos = 0.0
        /// Current direction (after hysteresis) and where it began.
        var sign = 0
        var startIndex = 0
        var startPos = 0.0
        /// The phase before the current one: direction, distance (m) and first sample.
        var previous: (sign: Int, displacement: Double, start: Int)?
        var tried = false
        /// Less leaky copy of `v`, for placing the split (see `splitPlacementTimeConstant`).
        var slowV = 0.0
        var slowSign = 0
        var slowZeroIndex = 0
        /// A split that is due: the fast estimate's crossing, and when to stop waiting.
        var pending: (index: Int, deadline: Double)?
    }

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
            split = SplitTracker()
            failedSplits.removeAll()
            for k in segment.indices.dropFirst() {
                let step = segment[k].t - segment[k - 1].t
                vGate += 0.5 * (segment[k].a + segment[k - 1].a) * step
                trackSplit(a: segment[k].a, dt: step, index: k)
            }
            events.append(.segmentStart(t: segment[0].t))
            return []

        case .moving:
            segment.append(MotionSample(t: s.t, a: ac, gravity: s.gravity))
            vGate = (vGate + ac * dt) * exp(-dt / config.velocityGateTimeConstant)
            if config.splitWithinSegments, let k = trackSplit(a: af, dt: dt, index: segment.count - 1) {
                let reps = trySplit(at: k)
                if !reps.isEmpty { return reps }
            }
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

    /// Updates the split detector with one sample; returns the segment index to split at when
    /// a rep's closing phase has just reversed.
    @discardableResult
    private func trackSplit(a: Double, dt: Double, index: Int) -> Int? {
        split.aMean += (a - split.aMean) * min(1, dt / config.splitBiasTimeConstant)
        split.v = (split.v + (a - split.aMean) * dt) * exp(-dt / config.splitVelocityTimeConstant)
        split.slowV = (split.slowV + (a - split.aMean) * dt) * exp(-dt / config.splitPlacementTimeConstant)
        let slowRaw = split.slowV > 0 ? 1 : -1
        if slowRaw != split.slowSign {
            split.slowSign = slowRaw
            split.slowZeroIndex = index
        }
        if split.pending != nil { return placeSplit(index: index, closing: config.concentricFirst ? -1 : 1) }
        split.p += split.v * dt
        let raw = split.v > 0 ? 1 : -1
        if raw != split.rawSign {
            split.rawSign = raw
            split.zeroIndex = index
            split.zeroPos = split.p
        }
        if abs(split.v) > config.splitVelocityHysteresis, raw != split.sign {
            if split.sign != 0 { split.previous = (split.sign, split.zeroPos - split.startPos, split.startIndex) }
            split.sign = raw
            split.startIndex = split.zeroIndex
            split.startPos = split.zeroPos
            split.tried = false
        }
        // The rep's last phase: up for eccentric-first lifts, down for concentric-first.
        let closing = config.concentricFirst ? -1 : 1
        let minClosing = config.splitClosingFraction
            * (config.concentricFirst ? config.minEccentricDisplacement : config.minConcentricDisplacement)
        guard !split.tried, split.sign == -closing, let prev = split.previous, prev.sign == closing,
              abs(prev.displacement) >= minClosing,
              abs(split.p - split.startPos) >= config.splitReverseDisplacement,
              split.startIndex > 0 else { return nil }
        split.tried = true
        split.pending = (index: split.startIndex, deadline: segment[index].t + config.splitPlacementWait)
        return placeSplit(index: index, closing: closing)
    }

    /// Once a split is due, cut where the slow estimate crosses into the reverse direction
    /// (or at the fast estimate's crossing if it hasn't within `splitPlacementWait`).
    private func placeSplit(index: Int, closing: Int) -> Int? {
        guard let pending = split.pending else { return nil }
        // Concentric-first lifts split at the bottom, where the next press or pull starts with a
        // hard push. The slow estimate crosses there ~0.15–0.2 s late, when the bar is already
        // moving at 0.2–0.3 m/s; the piece's drift correction assumes it ends at rest, so that
        // speed was spread over the rep and later reps read slow and short (a friend's 180 lb
        // press: ROM 0.67 → 0.23 m and one rep lost). The fast estimate crosses at the bottom.
        if config.concentricFirst {
            split.pending = nil
            return pending.index
        }
        let crossed = split.slowSign == -closing && split.slowZeroIndex >= pending.index - Int(0.3 * config.nominalSampleRate)
        if crossed || segment[index].t >= pending.deadline {
            split.pending = nil
            return crossed ? split.slowZeroIndex : pending.index
        }
        return nil
    }

    /// Analyzes the segment up to the turnaround at `k` (velocity ≈ 0 there) and emits its reps.
    /// Keeps the split only if that piece holds a rep; otherwise the samples stay for the next
    /// attempt and `k` is remembered as a possible later start.
    private func trySplit(at k: Int) -> [RepResult] {
        let saved = (reps, events, pendingEccentric, pendingConcentric, firstLockout)
        let splitTime = segment[k].t
        // A split can land just short of a held lockout. Extend the piece into the hold (while
        // the bar stays at rest after the split) so the lockout is inside it; reps that start
        // after the split belong to the next piece. Not into the next rep's motion: a piece
        // must end at rest for its drift correction. (Concentric-first lifts split after the
        // lowering, which doesn't set the rep's speed.)
        var end = k
        if !config.concentricFirst {
            let limit = min(segment.count - 1, k + Int(config.splitOverlap * config.nominalSampleRate))
            var v = 0.0
            var j = k
            while j < limit {
                v += 0.5 * (segment[j + 1].a + segment[j].a) * (segment[j + 1].t - segment[j].t)
                guard abs(v) <= config.splitOverlapRestSpeed else { break }
                j += 1
            }
            end = j
        }
        func analyze(from start: Int) -> SegmentAnalyzer.Analysis {
            var a = SegmentAnalyzer.analyze(Array(segment[start...end]), config: config)
            a.reps.removeAll { $0.bottomTime >= splitTime }
            if let c = a.trailingConcentric, c.bottomTime >= splitTime { a.trailingConcentric = nil }
            a.trailingEccentric = nil // the next piece starts with it
            return a
        }
        // Earlier pieces before a failed split held no rep, so starting there loses nothing.
        // Keep the start that finds the most reps (the earliest on a tie).
        var best: (start: Int, count: Int)?
        var starts = [0] + failedSplits.suffix(3)
        if config.retryAfterSetup == true, reps.isEmpty, let start = firstPressStart(before: k) {
            starts.append(start)
        }
        for start in starts {
            let n = emit(analyze(from: start)).count
            (reps, events, pendingEccentric, pendingConcentric, firstLockout) = saved
            if n > (best?.count ?? 0) { best = (start, n) }
        }
        guard let best else {
            failedSplits.append(k)
            return []
        }
        let out = emit(analyze(from: best.start))
        // Reps were appended to `events` before the split marker; put the marker first.
        events.insert(contentsOf: [.segmentEnd(t: splitTime), .segmentStart(t: splitTime)],
                      at: events.count - out.count)
        segment.removeFirst(k)
        failedSplits.removeAll()
        split.zeroIndex = max(0, split.zeroIndex - k)
        split.slowZeroIndex = max(0, split.slowZeroIndex - k)
        split.startIndex = max(0, split.startIndex - k)
        split.p -= split.startPos
        split.zeroPos -= split.startPos
        split.startPos = 0
        split.previous = nil
        vGate = split.v
        return out
    }

    /// Setup can merge with the first press, so the combined phase fails the rotation
    /// check. Retry only after a real change in pose followed by a quiet stretch and
    /// upward acceleration. The retry still needs a complete press and return.
    private func firstPressStart(before k: Int) -> Int? {
        guard let pose = segment[k].gravity,
              let setup = segment[..<k].lastIndex(where: {
                  ($0.gravity?.angle(to: pose) ?? 0) > config.maxWristRotationDegrees
              }), segment[k].t - segment[setup].t > config.minStillDuration else { return nil }
        let filtered = BiquadLowPass.filtfilt(segment[setup...k].map(\.a),
                                             cutoffHz: config.lowPassCutoffHz, sampleRateHz: config.nominalSampleRate)
        var quietStart = setup
        var start: Int?
        for (offset, a) in filtered.enumerated() where abs(a) >= config.stillAccelThreshold {
            let i = setup + offset
            if a > 0, segment[i].t - segment[quietStart].t >= config.minStillDuration {
                start = quietStart + (i - quietStart) / 2
            }
            quietStart = i + 1
        }
        return start
    }

    private func closeSegment() -> [RepResult] {
        let samples = segment
        segment.removeAll(keepingCapacity: true)
        state = .still
        // Re-seed stillness bias tracking from where we are now.
        bias = segmentBias
        events.append(.segmentEnd(t: samples.last?.t ?? 0))
        return emit(SegmentAnalyzer.analyze(samples, config: config))
    }

    private func emit(_ analysis: SegmentAnalyzer.Analysis) -> [RepResult] {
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
            if let limit = config.maxLockoutChangeDegrees, let pose = cand.lockoutGravity {
                if let firstLockout, pose.angle(to: firstLockout) > limit { continue }
                if firstLockout == nil { firstLockout = pose }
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
        var lockoutGravity: Vec3?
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
            // On very slow presses a fixed 1 cm/s trim consumes a large share of the
            // motion. The second zero-velocity reset then subtracts it across the whole
            // rep. Cap the trim at 5% of peak on these long low-speed phases.
            let floor = t[p.end] - t[p.start] > 3
                ? min(config.boundaryVelocityFloor, (vc.max() ?? 0) * 0.05)
                : config.boundaryVelocityFloor
            let (lo, hi) = trimNearZero(vc, fraction: config.boundaryVelocityFraction, floor: floor)
            let bottom = p.start + lo
            var top = p.start + hi
            // Lockout = where the final deceleration ends: acceleration goes quiet while the
            // bar is nearly stopped. Small leftover drift can otherwise carry the "up" phase
            // through a short lockout pause into the next rep.
            if let peakIdx = vc.indices.max(by: { vc[$0] < vc[$1] }) {
                let peakV = vc[peakIdx]
                // Position along the phase, to check the bar has really stopped rising: a grinder
                // goes quiet (near-constant slow speed) well before lockout.
                let rise = Integrate.cumulative(vc[...], Array(t[p.start...p.end])[...])
                let need = max(2, Int(config.lockoutQuietDuration * fs))
                var run = 0
                var k = p.start + peakIdx
                while k <= top {
                    if abs(a[k]) < config.stillAccelThreshold { run += 1 } else { run = 0 }
                    if run >= need {
                        let start = k - run + 1
                        let vStart = vc[start - p.start]
                        let remaining = rise[top - p.start] - rise[start - p.start]
                        var allowed = config.lockoutMaxRemainingRise
                        if abs(vStart) < config.lockoutStoppedVelocity {
                            allowed += config.lockoutHoldDriftRate * (t[top] - t[start])
                        }
                        if vStart < config.lockoutVelocityFraction * peakV, remaining < allowed {
                            top = max(bottom + 2, start); break
                        }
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
                displacement: disp,
                lockoutGravity: samples[top].gravity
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
