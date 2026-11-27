import Foundation
import Testing
@testable import VBTCore

/// Synthetic single-joint lift: the forearm swings about a hinge axis fixed in the watch
/// frame. Angle moves use the same cosine velocity profile as TraceBuilder.
struct ArcTraceBuilder {
    enum Piece {
        case hold(Double)
        /// Rotate by `degrees` (+ = toward the shoulder for a curl) over `duration` s.
        case swing(degrees: Double, duration: Double)
        /// Random wrist motion about other axes (walking, sitting down), `seconds` long.
        case fidget(Double)
    }
    var rate = 200.0
    var axis = Vec3(0.25, -0.9, 0.35).unit
    var limb = 0.32
    /// Forearm elevation at the start, degrees (−40 = arm extended down the preacher pad).
    var startElevation = -40.0
    var gyroNoise = 0.03
    var accelNoise = 0.15
    var seed: UInt64 = 3

    func build(_ pieces: [Piece]) -> [ArcSample] {
        var rng = SplitMix64(seed: seed)
        // Angle (rad) and off-axis rate per sample.
        var theta: [Double] = [], extra: [Vec3] = []
        var th = 0.0
        let dt = 1 / rate
        for p in pieces {
            switch p {
            case .hold(let d):
                for _ in 0..<Int(d * rate) { theta.append(th); extra.append(Vec3(0, 0, 0)) }
            case .swing(let deg, let dur):
                let total = deg * .pi / 180, n = Int(dur * rate)
                for k in 0..<n {
                    let tau = Double(k) * dt
                    th += total / 2 * (.pi / dur) * sin(.pi * tau / dur) * dt
                    theta.append(th); extra.append(Vec3(0, 0, 0))
                }
            case .fidget(let d):
                for k in 0..<Int(d * rate) {
                    let tt = Double(k) * dt
                    theta.append(th)
                    extra.append(Vec3(2.5 * sin(5 * tt), 2 * cos(3.3 * tt), 2.2 * sin(4.1 * tt + 1)))
                }
            }
        }
        let e0 = startElevation * .pi / 180
        let h = theta.map { limb * sin(e0 + $0) }
        var out: [ArcSample] = []
        for k in theta.indices {
            let w = k == 0 ? 0 : (theta[k] - theta[k - 1]) * rate
            let acc = (k == 0 || k == theta.count - 1) ? 0 : (h[k + 1] - 2 * h[k] + h[k - 1]) * rate * rate
            let n = Vec3(gyroNoise * rng.gaussian(), gyroNoise * rng.gaussian(), gyroNoise * rng.gaussian())
            let rr = Vec3(axis.x * w + extra[k].x + n.x, axis.y * w + extra[k].y + n.y, axis.z * w + extra[k].z + n.z)
            out.append(ArcSample(t: Double(k) * dt, rotationRate: rr, a: acc + accelNoise * rng.gaussian()))
        }
        return out
    }

    /// Curl up `deg` over `up` s, squeeze, lower over `down` s, rest.
    static func curl(_ deg: Double = 120, up: Double, down: Double = 1.2, top: Double = 0.2, bottom: Double = 0.3) -> [Piece] {
        [.swing(degrees: deg, duration: up), .hold(top), .swing(degrees: -deg, duration: down), .hold(bottom)]
    }
}

@Suite("Gyro (single-joint) reps")
struct ArcRepTests {
    private func run(_ b: ArcTraceBuilder, _ pieces: [ArcTraceBuilder.Piece], config: ArcDetectorConfig = ArcDetectorConfig()) -> (live: [RepResult], all: [RepResult]) {
        let d = ArcRepDetector(config: config)
        let live = d.process(b.build(pieces))
        _ = d.flush()
        return (live, d.reps)
    }

    private func truthMCV(_ deg: Double, _ up: Double, limb: Double = 0.32) -> Double { deg * .pi / 180 * limb / up }

    @Test func preacherCurlSetCountsAndSpeed() {
        let ups = [0.7, 0.75, 0.85, 0.95, 1.1, 1.4, 1.9]
        var pieces: [ArcTraceBuilder.Piece] = [.hold(1)]
        for u in ups { pieces += ArcTraceBuilder.curl(up: u) }
        pieces.append(.hold(1))
        let r = run(ArcTraceBuilder(), pieces)
        #expect(r.all.count == ups.count)
        #expect(r.live.count == ups.count)
        for (rep, u) in zip(r.all, ups) {
            let truth = truthMCV(120, u)
            #expect(abs(rep.meanConcentricVelocity - truth) / truth < 0.08, "rep \(rep.index): \(rep.meanConcentricVelocity) vs \(truth)")
            #expect(abs(rep.concentricDisplacement - 120 * .pi / 180 * 0.32) < 0.06)
        }
        // Velocity loss is visible: last rep much slower than the first.
        #expect(r.all.last!.meanConcentricVelocity < 0.5 * r.all.first!.meanConcentricVelocity)
    }

    @Test func continuousRepsWithNoPause() {
        var pieces: [ArcTraceBuilder.Piece] = [.hold(1)]
        for _ in 0..<6 { pieces += ArcTraceBuilder.curl(up: 0.8, down: 0.9, top: 0, bottom: 0) }
        pieces.append(.hold(1))
        #expect(run(ArcTraceBuilder(), pieces).all.count == 6)
    }

    @Test func unrackedAtTopLowersFirst() {
        // Bar taken from the rack at the top: lower, then curl; finishes at the top.
        var pieces: [ArcTraceBuilder.Piece] = [.hold(1), .swing(degrees: -110, duration: 1.2), .hold(0.4)]
        for _ in 0..<4 { pieces += [.swing(degrees: 110, duration: 0.9), .hold(0.3), .swing(degrees: -110, duration: 1.2), .hold(0.3)] }
        pieces += [.swing(degrees: 110, duration: 1.0), .hold(1)]
        var b = ArcTraceBuilder()
        b.startElevation = 70 // starts near the top
        #expect(run(b, pieces).all.count == 5)
    }

    @Test func ignoresWalkingAndSettling() {
        var pieces: [ArcTraceBuilder.Piece] = [.fidget(4), .hold(1)]
        for u in [0.8, 0.9, 1.0] { pieces += ArcTraceBuilder.curl(up: u) }
        pieces += [.hold(0.5), .fidget(3)]
        #expect(run(ArcTraceBuilder(), pieces).all.count == 3)
    }

    @Test func smallSwingsAreNotReps() {
        var pieces: [ArcTraceBuilder.Piece] = [.hold(1)]
        for _ in 0..<5 { pieces += [.swing(degrees: 30, duration: 0.5), .swing(degrees: -30, duration: 0.5)] }
        pieces.append(.hold(1))
        #expect(run(ArcTraceBuilder(), pieces).all.isEmpty)
    }

    @Test func pushdownWorksDownward() {
        // Triceps pushdown: hand starts high (forearm ~+40°), the working sweep moves it down.
        var b = ArcTraceBuilder()
        b.startElevation = 40
        var pieces: [ArcTraceBuilder.Piece] = [.hold(1)]
        for u in [0.7, 0.8, 0.9, 1.1] { pieces += [.swing(degrees: -100, duration: u), .hold(0.2), .swing(degrees: 100, duration: 1.1), .hold(0.3)] }
        var c = ArcDetectorConfig(); c.liftIsUp = false
        let reps = run(b, pieces, config: c).all
        #expect(reps.count == 4)
        if let first = reps.first { #expect(abs(first.meanConcentricVelocity - truthMCV(100, 0.7)) / truthMCV(100, 0.7) < 0.08) }
        // Read as a curl, the same trace counts the up-sweeps instead (slow 1.1 s returns).
        let asCurl = run(b, pieces).all
        #expect(asCurl.allSatisfy { abs($0.meanConcentricVelocity - truthMCV(100, 1.1)) / truthMCV(100, 1.1) < 0.1 })
    }

    @Test(arguments: [1 as UInt64, 2, 3, 4, 5, 6, 7, 8])
    func robustAcrossAxesAndNoise(seed: UInt64) {
        var rng = SplitMix64(seed: seed)
        var b = ArcTraceBuilder()
        b.seed = seed
        b.axis = Vec3(rng.gaussian(), rng.gaussian(), rng.gaussian()).unit
        b.gyroNoise = 0.06
        b.accelNoise = 0.3
        var pieces: [ArcTraceBuilder.Piece] = [.fidget(2), .hold(1)]
        let ups = (0..<8).map { 0.65 + Double($0) * 0.15 }
        for u in ups { pieces += ArcTraceBuilder.curl(Double.random(in: 100...135, using: &rng), up: u) }
        pieces.append(.hold(1))
        let reps = run(b, pieces).all
        #expect(reps.count == ups.count)
    }
}
