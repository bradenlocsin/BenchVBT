import Foundation

/// One sample for single-joint lifts: gyroscope rotation rate (rad/s, device frame) plus the
/// upward acceleration the vertical detector already uses (m/s², gravity removed).
public struct ArcSample: Sendable, Equatable, Codable {
    public var t: Double
    public var rotationRate: Vec3
    public var a: Double
    public init(t: Double, rotationRate: Vec3, a: Double) { self.t = t; self.rotationRate = rotationRate; self.a = a }
}

/// Settings for lifts where the forearm (or the whole arm) swings around one joint:
/// preacher and EZ-bar curls, triceps pushdowns, lateral raises.
public struct ArcDetectorConfig: Sendable, Codable, Equatable {
    /// Joint to grip distance, m. Hand speed = angular speed × this. Elbow to the middle of
    /// the grip is ~0.30–0.35 m for most adults.
    public var limbLength: Double = 0.32
    /// The working phase moves the hand up (curls, raises). False for pushdowns.
    public var liftIsUp: Bool = true
    /// Zero-phase low-pass on the hinge angular speed.
    public var lowPassHz: Double = 6
    /// Sign runs smaller than this are noise, degrees.
    public var noiseAngleDegrees: Double = 8
    /// A lift must sweep at least / at most this angle, degrees. (Arm swing while walking is
    /// ~30–40°; a curl ~100–140°.)
    public var minAngleDegrees: Double = 50
    public var maxAngleDegrees: Double = 200
    public var minPhaseDuration: Double = 0.25
    public var maxPhaseDuration: Double = 6
    /// Share of the rotation (energy) that must be about the hinge axis. Walking, sitting
    /// down and re-racking twist the wrist about several axes.
    public var minAxisPurity: Double = 0.7
    /// The hand must rise (lift) or drop (return) at least this much, m. Twisting in place
    /// has no height change; a curl moves the hand ~0.4–0.6 m.
    public var minRise: Double = 0.08
    /// A real rotation of angle θ about the joint moves the hand along a chord of 2·L·sin(θ/2).
    /// Its height change must be at least / at most these fractions of that chord. Real curls
    /// rise 0.56–1.08 × the chord; arm shaking before a set read 0.31× (a big rotation with
    /// little height change) and 2.0× (more height change than the forearm can make: the
    /// whole arm moved, or the hinge axis wasn't learned yet).
    public var minRiseFraction: Double = 0.4
    public var maxRiseFraction: Double = 1.5
    /// Looser floor for the lowering, which only has to confirm the hand came back down (the
    /// lift already passed the full check). One-arm preacher curls integrate the lowering short:
    /// 0.29–0.51 × the chord while their lifts read 0.8–0.9×, so two reps went unpaired.
    public var minReturnRiseFraction: Double = 0.25
    /// The return phase must sweep at least this fraction of the lift.
    public var minReturnRatio: Double = 0.4
    /// A lift that stalls at the sticking point for up to this long (s) and then finishes is
    /// still one lift. The 8th rep of a preacher-curl set (2026-12-04) went up 63°, stalled 0.3 s,
    /// then finished another 84°.
    public var maxStallDuration: Double = 1.5
    /// A phase is over once the hinge speed stays below this (rad/s) for `quietDuration`.
    public var quietRate: Double = 0.35
    public var quietDuration: Double = 0.25
    /// Only fast rotation teaches the hinge axis (rad/s), with this memory (s).
    public var axisMinRate: Double = 1.0
    public var axisTimeConstant: Double = 6
    /// A lowering more than this far from its lift can't be paired with it, s.
    public var maxPairGap: Double = 3
    public var analyzeInterval: Double = 0.1
    /// Buffer cap, s: older motion with no rep in it is dropped.
    public var maxBufferDuration: Double = 30

    public init() {}
}

/// Streaming rep detector for single-joint lifts, built on the gyroscope instead of
/// integrating acceleration:
/// 1. The hinge axis (elbow) is the dominant rotation axis in the watch frame, learned from
///    fast rotation with a slowly forgetting covariance.
/// 2. Angular speed about that axis splits the motion into sweeps that start and stop at
///    true zero velocity — no drift to correct.
/// 3. Within each sweep, the accelerometer (integrated between those two zero-velocity
///    points) says whether the hand went up or down: lift or return.
/// 4. A rep = a lift paired with an adjacent return. Speed = angular speed × limb length.
public final class ArcRepDetector {
    public let config: ArcDetectorConfig
    public private(set) var reps: [RepResult] = []
    public private(set) var events: [DetectorEvent] = []
    /// Current hinge-axis estimate (device frame), for debugging.
    public private(set) var axis: Vec3?

    private var buffer: [ArcSample] = []
    private var cov = [Double](repeating: 0, count: 9)
    private var lastT: Double?
    private var nextAnalysis = -Double.infinity
    /// Phases ending at or before this time are used up.
    private var consumedUntil = -Double.infinity

    public init(config: ArcDetectorConfig = ArcDetectorConfig()) { self.config = config }

    @discardableResult
    public func process(_ s: ArcSample) -> [RepResult] {
        if let lt = lastT, s.t <= lt { return [] }
        let dt = lastT.map { min(s.t - $0, 0.1) } ?? 0.005
        lastT = s.t
        buffer.append(s)
        updateAxis(s.rotationRate, dt: dt)
        if let first = buffer.first, s.t - first.t > config.maxBufferDuration {
            buffer.removeFirst(buffer.count / 2)
        }
        guard s.t >= nextAnalysis else { return [] }
        nextAnalysis = s.t + config.analyzeInterval
        return analyze(final: false)
    }

    @discardableResult
    public func process(_ samples: [ArcSample]) -> [RepResult] { samples.flatMap { process($0) } }

    @discardableResult
    public func flush() -> [RepResult] { analyze(final: true) }

    // MARK: Axis

    private func updateAxis(_ w: Vec3, dt: Double) {
        guard w.norm >= config.axisMinRate else { return }
        let decay = exp(-dt / config.axisTimeConstant)
        let v = [w.x, w.y, w.z]
        for i in 0..<3 { for j in 0..<3 { cov[i * 3 + j] = cov[i * 3 + j] * decay + v[i] * v[j] * dt } }
        // Power iteration from the previous estimate keeps the sign stable.
        var x: [Double] = [1, 1, 1]
        if let a = axis { x = [a.x, a.y, a.z] }
        for _ in 0..<8 {
            var y: [Double] = [0, 0, 0]
            for i in 0..<3 { for j in 0..<3 { y[i] += cov[i * 3 + j] * x[j] } }
            let sq: Double = y[0] * y[0] + y[1] * y[1] + y[2] * y[2]
            let n = sq.squareRoot()
            guard n > 1e-12 else { return }
            x = y.map { $0 / n }
        }
        axis = Vec3(x[0], x[1], x[2])
    }

    // MARK: Analysis

    private struct Sweep {
        var start: Int, end: Int          // trimmed indices into the analysed window
        var sign: Int
        var angle: Double                 // rad, positive
        var duration: Double
        var peak: Double                  // rad/s
        var purity: Double
        var rise: Double                  // m, + = hand went up
        var closed: Bool
        var tStart: Double, tEnd: Double
    }

    private func analyze(final: Bool) -> [RepResult] {
        guard let axis, buffer.count >= 16 else { return [] }
        let win = buffer.filter { $0.t > consumedUntil }
        guard win.count >= 16, let t0 = win.first?.t, let t1 = win.last?.t, t1 > t0 else { return [] }
        let t = win.map(\.t)
        let fs = Double(win.count - 1) / (t1 - t0)
        let raw = win.map { $0.rotationRate.dot(axis) }
        let s = BiquadLowPass.filtfilt(raw, cutoffHz: config.lowPassHz, sampleRateHz: fs)
        let noise = config.noiseAngleDegrees * .pi / 180
        let phases = Self.splitAtPauses(SegmentAnalyzer.findPhases(v: s, t: t, noise: noise), s: s, t: t, config: config)
        guard !phases.isEmpty else { return [] }

        func makeSweep(_ a: Int, _ b: Int, sign: Int, closed: Bool) -> Sweep {
            let mag = s[a...b].map { abs($0) }
            let angle = Integrate.trapz(mag, t[a...b])
            var energyAxis = 0.0, energyAll = 0.0
            for i in a...b { energyAxis += raw[i] * raw[i]; energyAll += win[i].rotationRate.dot(win[i].rotationRate) }
            // Hand height change between the two zero-velocity points.
            var v = Integrate.cumulative(win[a...b].map(\.a)[...], t[a...b])
            Integrate.detrendToZeroEnds(&v, t[a...b])
            let rise = Integrate.trapz(v, t[a...b])
            return Sweep(start: a, end: b, sign: sign, angle: angle, duration: t[b] - t[a],
                         peak: mag.max() ?? 0, purity: energyAll > 0 ? energyAxis / energyAll : 0,
                         rise: rise, closed: closed, tStart: t[a], tEnd: t[b])
        }

        var sweeps: [Sweep] = []
        for (k, p) in phases.enumerated() where p.end - p.start >= 2 {
            let mag = s[p.start...p.end].map { abs($0) }
            let (lo, hi) = SegmentAnalyzer.trimNearZero(mag, fraction: 0.05, floor: 0.05)
            let a = p.start + lo, b = p.start + hi
            guard b - a >= 2 else { continue }
            // Over once a later sweep exists, or the hinge has been quiet long enough.
            var closed = final || k < phases.count - 1
            if !closed, let lastMoving = (p.start...p.end).last(where: { abs(s[$0]) >= config.quietRate }) {
                closed = t1 - t[lastMoving] >= config.quietDuration
            }
            sweeps.append(makeSweep(a, b, sign: p.sign, closed: closed))
        }

        func isLift(_ w: Sweep) -> Bool { config.liftIsUp ? w.rise > 0 : w.rise < 0 }
        func plausibleRise(_ w: Sweep, minFraction: Double? = nil) -> Bool {
            let chord = 2 * config.limbLength * sin(min(w.angle, .pi) / 2)
            return abs(w.rise) >= (minFraction ?? config.minRiseFraction) * chord && abs(w.rise) <= config.maxRiseFraction * chord
        }
        func valid(_ w: Sweep) -> Bool {
            let deg = w.angle * 180 / .pi
            return deg >= config.minAngleDegrees && deg <= config.maxAngleDegrees
                && abs(w.rise) >= config.minRise && plausibleRise(w)
                && w.duration >= config.minPhaseDuration && w.duration <= config.maxPhaseDuration
                && w.purity >= config.minAxisPurity
        }
        func returns(_ r: Sweep, for l: Sweep) -> Bool {
            r.sign != l.sign && !isLift(r) && abs(r.rise) >= config.minRise && plausibleRise(r, minFraction: config.minReturnRiseFraction) && r.angle >= config.minReturnRatio * l.angle && r.purity >= config.minAxisPurity
        }

        // A grinder stalls at the sticking point and then finishes: one lift, split by the pause
        // into two same-way sweeps. Join them when the second half isn't a lift on its own and
        // the joined sweep is one. (A setup move, a pause, then a full rep stays two sweeps.)
        var j = 0
        while j + 1 < sweeps.count {
            let a = sweeps[j], b = sweeps[j + 1]
            if a.sign == b.sign, b.tStart - a.tEnd <= config.maxStallDuration, !(isLift(b) && valid(b)) {
                let joined = makeSweep(a.start, b.end, sign: a.sign, closed: b.closed)
                if isLift(joined), valid(joined) { sweeps[j] = joined; sweeps.remove(at: j + 1); continue }
            }
            j += 1
        }

        var out: [RepResult] = []
        var i = 0
        var usedUntil = consumedUntil
        while i < sweeps.count {
            let l = sweeps[i]
            guard l.tStart > usedUntil, isLift(l), valid(l), l.closed else {
                if !l.closed { break }
                i += 1; continue
            }
            var pairedEnd: Double?
            if i > 0, sweeps[i - 1].tStart > usedUntil, returns(sweeps[i - 1], for: l),
               l.tStart - sweeps[i - 1].tEnd <= config.maxPairGap {
                pairedEnd = l.tEnd                     // lowering came first (unracked at the top)
            } else if i + 1 < sweeps.count {
                let r = sweeps[i + 1]
                if !r.closed { break }                 // wait for the return to finish
                if returns(r, for: l), r.tStart - l.tEnd <= config.maxPairGap { pairedEnd = r.tEnd }
            } else if !final {
                break                                  // return not started yet
            }
            guard let end = pairedEnd else { i += 1; continue }
            let rep = RepResult(index: reps.count + 1, eccentricStart: nil, bottomTime: l.tStart, topTime: l.tEnd,
                                meanConcentricVelocity: l.angle / l.duration * config.limbLength,
                                peakConcentricVelocity: l.peak * config.limbLength,
                                concentricDisplacement: l.angle * config.limbLength)
            reps.append(rep)
            events.append(.rep(rep))
            out.append(rep)
            usedUntil = end
            i += pairedEnd == l.tEnd ? 1 : 2
        }
        if usedUntil > consumedUntil {
            consumedUntil = usedUntil
            buffer.removeAll { $0.t < usedUntil }
        }
        return out
    }

    /// A sweep that stops (hinge quiet for `quietDuration`) and starts again the same way is
    /// two sweeps: e.g. setup motion, a pause, then the first rep.
    static func splitAtPauses(_ phases: [SegmentAnalyzer.Phase], s: [Double], t: [Double], config: ArcDetectorConfig) -> [SegmentAnalyzer.Phase] {
        let noise = config.noiseAngleDegrees * .pi / 180
        func angle(_ a: Int, _ b: Int) -> Double {
            guard b > a else { return 0 }
            var d = 0.0
            for k in (a + 1)...b { d += 0.5 * (s[k] + s[k - 1]) * (t[k] - t[k - 1]) }
            return d
        }
        var out: [SegmentAnalyzer.Phase] = []
        for p in phases {
            var pieceStart = p.start
            var quietStart: Int?
            for k in p.start...p.end {
                if abs(s[k]) < config.quietRate {
                    if quietStart == nil { quietStart = k }
                } else {
                    if let q = quietStart, t[k] - t[q] >= config.quietDuration, q > pieceStart {
                        let d = angle(pieceStart, q)
                        if abs(d) >= noise { out.append(.init(sign: p.sign, start: pieceStart, end: q, displacement: d)) }
                        pieceStart = k - 1
                    }
                    quietStart = nil
                }
            }
            let d = angle(pieceStart, p.end)
            if abs(d) >= noise { out.append(.init(sign: p.sign, start: pieceStart, end: p.end, displacement: d)) }
        }
        return out
    }

    /// Debug: the sweeps in a recording, as (signed angle °, start, end, rise m, purity).
    public static func sweepSummary(_ samples: [ArcSample], config: ArcDetectorConfig = ArcDetectorConfig()) -> [(Double, Double, Double, Double, Double)] {
        let d = ArcRepDetector(config: config)
        var summary: [(Double, Double, Double, Double, Double)] = []
        for s in samples { d.buffer.append(s); d.updateAxis(s.rotationRate, dt: 0.005) }
        guard let axis = d.axis, let t0 = samples.first?.t, let t1 = samples.last?.t, t1 > t0 else { return [] }
        let t = samples.map(\.t)
        let s = BiquadLowPass.filtfilt(samples.map { $0.rotationRate.dot(axis) }, cutoffHz: config.lowPassHz,
                                       sampleRateHz: Double(samples.count - 1) / (t1 - t0))
        for p in splitAtPauses(SegmentAnalyzer.findPhases(v: s, t: t, noise: config.noiseAngleDegrees * .pi / 180), s: s, t: t, config: config) {
            var v = Integrate.cumulative(samples[p.start...p.end].map(\.a)[...], t[p.start...p.end])
            Integrate.detrendToZeroEnds(&v, t[p.start...p.end])
            var ea = 0.0, e = 0.0
            for i in p.start...p.end { let r = samples[i].rotationRate; ea += pow(r.dot(axis), 2); e += r.dot(r) }
            summary.append((p.displacement * 180 / .pi, t[p.start], t[p.end], Integrate.trapz(v, t[p.start...p.end]), e > 0 ? ea / e : 0))
        }
        return summary
    }
}
